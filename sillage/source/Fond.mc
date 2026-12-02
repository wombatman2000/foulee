// Sillage — chemins, routes et cours d'eau autour du parcours (fichier fond.txt préparé par la page d'envoi)
import Toybox.Lang;
import Toybox.Math;
import Toybox.Application;
import Toybox.Communications;
import Toybox.StringUtil;
import Toybox.Timer;
import Toybox.System;
import Toybox.WatchUi;

const FOND_MAX_POINTS = 4500;
const FOND_BLOC = 300;
const FOND_OCTETS_PAR_TIC = 2500;

class Fond {
    // Points en mètres dans le repère du parcours
    var fx = [];
    var fy = [];
    // Pour chaque ligne : premier point, nombre de points, type (0 eau, 1 route, 2 chemin), boîte englobante
    var ldeb = [];
    var lnb = [];
    var ltype = [];
    var lbox = [];   // minx, maxx, miny, maxy à la suite
    var pret = false;
    var etat = "";

    hidden var _suivi;
    hidden var _parcours = null;
    hidden var _cleSession = "";
    hidden var _requete = false;
    hidden var _timer = null;
    hidden var _octets = null;
    hidden var _pos = 0;
    hidden var _debutRequete = 0;
    hidden var _essais = 0;
    hidden var _aRefaire = false;   // un nouveau parcours est arrivé pendant un téléchargement
    hidden var _rejet = false;      // fichier préparé pour un autre parcours

    // Lecture
    hidden var _type = -1;      // type de la ligne en cours (-1 : en-tête ou ligne ignorée)
    hidden var _debutLigne = true;
    hidden var _num = 0;
    hidden var _neg = false;
    hidden var _chiffre = false;
    hidden var _attendX = true;
    hidden var _x = 0;
    hidden var _origine = [];
    hidden var _dx = 0.0;
    hidden var _dy = 0.0;
    hidden var _nx; hidden var _ny; hidden var _ndeb; hidden var _nnb; hidden var _ntype; hidden var _nbox;

    function initialize(suivi) {
        _suivi = suivi;
        nettoyerAncienneCarte();
    }

    function active() {
        return lirePropriete("fondCarte", true) == true;
    }

    // L'ancienne version gardait des images IGN : on libère la place
    hidden function nettoyerAncienneCarte() {
        try {
            var m = Application.Storage.getValue("carte");
            if (m instanceof Dictionary && m["tuiles"] instanceof Array) {
                var t = m["tuiles"];
                for (var k = 0; k < t.size(); k++) {
                    Application.Storage.deleteValue("c" + t[k]);
                }
            }
            Application.Storage.deleteValue("carte");
        } catch (e) {
        }
    }

    // Appelé à chaque parcours prêt
    function preparer(p) {
        if (!p.pret) {
            return;
        }
        var cle = p.url + "|" + p.lat0 + "|" + p.lon0 + "|" + p.nb;
        if (cle.equals(_cleSession)) {
            return;
        }
        _cleSession = cle;
        _parcours = p;
        if (!chargerCache(p)) {
            vider();
        }
        if (System.getDeviceSettings().phoneConnected) {
            _essais = 0;
            telecharger();
        }
    }

    function recharger() {
        if (_parcours != null && System.getDeviceSettings().phoneConnected) {
            _essais = 0;
            telecharger();
        }
    }

    hidden function vider() {
        fx = []; fy = []; ldeb = []; lnb = []; ltype = []; lbox = [];
        pret = false;
    }

    hidden function urlFond() {
        var u = _parcours.url;
        var q = u.find("?");
        if (q != null) {
            u = u.substring(0, q);
        }
        // remplace le nom du fichier par fond.txt
        var dernier = 0;
        var reste = u;
        var decal = 0;
        var i = reste.find("/");
        while (i != null) {
            dernier = decal + i;
            decal = dernier + 1;
            reste = u.substring(decal, u.length());
            i = reste.find("/");
        }
        return u.substring(0, dernier + 1) + "fond.txt";
    }

    hidden function telecharger() {
        if (_requete || _timer != null) {
            // une requête sans réponse depuis plus de 40 s est abandonnée
            if (_requete && _timer == null && System.getTimer() - _debutRequete > 40000) {
                _requete = false;
            } else {
                _aRefaire = true;
                return;
            }
        }
        _aRefaire = false;
        _requete = true;
        _debutRequete = System.getTimer();
        if (!pret) {
            etat = "Chemins...";
        }
        WatchUi.requestUpdate();
        var url = urlFond() + "?v=" + System.getTimer();
        Communications.makeWebRequest(url, null, {
            :method => Communications.HTTP_REQUEST_METHOD_GET,
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_TEXT_PLAIN
        }, method(:surReponse));
    }

    function surReponse(code, data) as Void {
        _requete = false;
        if (_aRefaire) {
            telecharger();
            return;
        }
        if (code == 404) {
            // parcours envoyé sans chemins
            etat = "";
            WatchUi.requestUpdate();
            return;
        }
        if (code != 200 || !(data instanceof String)) {
            _essais++;
            if (_essais < 2 && code != -104) {
                telecharger();
                return;
            }
            etat = pret ? "" : "Chemins indisponibles (" + code + ")";
            WatchUi.requestUpdate();
            return;
        }
        var octets = null;
        try {
            octets = StringUtil.convertEncodedString(data, {
                :fromRepresentation => StringUtil.REPRESENTATION_STRING_PLAIN_TEXT,
                :toRepresentation => StringUtil.REPRESENTATION_BYTE_ARRAY
            });
        } catch (e) {
            octets = null;
        }
        data = null;
        if (octets == null) {
            etat = "";
            return;
        }
        _octets = octets;
        _pos = 0;
        _nx = []; _ny = []; _ndeb = []; _nnb = []; _ntype = []; _nbox = [];
        _type = -1; _debutLigne = true; _num = 0; _neg = false; _chiffre = false; _attendX = true;
        _origine = [];
        _dx = 0.0; _dy = 0.0;
        _rejet = false;
        _timer = new Timer.Timer();
        _timer.start(method(:etape), 50, true);
    }

    function etape() as Void {
        var o = _octets;
        var n = o.size();
        var fin = _pos + FOND_OCTETS_PAR_TIC;
        if (fin > n) {
            fin = n;
        }
        for (var i = _pos; i < fin; i++) {
            lireOctet(o[i]);
        }
        _pos = fin;
        if (_pos >= n) {
            lireOctet(10);   // termine la dernière ligne
            _timer.stop();
            _timer = null;
            _octets = null;
            installer();
        }
    }

    hidden function lireOctet(b) {
        if (_debutLigne) {
            _debutLigne = false;
            _attendX = true;
            if (b == 101) {          // e : eau
                _type = 0;
            } else if (b == 114) {   // r : route
                _type = 1;
            } else if (b == 99) {    // c : chemin
                _type = 2;
            } else if (b == 111) {   // o : origine
                _type = 9;
            } else {
                _type = -1;
            }
            if (_type >= 0 && _type <= 2) {
                _ndeb.add(_nx.size());
                _nnb.add(0);
                _ntype.add(_type);
                _nbox.add(999999); _nbox.add(-999999); _nbox.add(999999); _nbox.add(-999999);
            }
            if (b == 10) {
                _debutLigne = true;
            }
            return;
        }
        if (b >= 48 && b <= 57) {
            _num = _num * 10 + (b - 48);
            _chiffre = true;
        } else if (b == 45) {
            _neg = true;
        } else if (b == 32 || b == 10 || b == 13) {
            if (_chiffre) {
                nombre(_neg ? -_num : _num);
            }
            _num = 0;
            _neg = false;
            _chiffre = false;
            if (b == 10) {
                _debutLigne = true;
            }
        }
    }

    hidden function nombre(v) {
        if (_type == 9) {
            _origine.add(v);
            if (_origine.size() == 2) {
                // décalage entre l'origine du fichier et celle du parcours sur la montre
                var xy = _parcours.projeter(_origine[0] / 1000000.0d, _origine[1] / 1000000.0d);
                _dx = xy[0];
                _dy = xy[1];
                // l'origine du fichier doit être le départ du parcours chargé
                if (_dx * _dx + _dy * _dy > 400.0) {
                    _rejet = true;
                }
            }
            return;
        }
        if (_type < 0 || _type > 2) {
            return;
        }
        if (_attendX) {
            _x = v;
            _attendX = false;
            return;
        }
        _attendX = true;
        if (_nx.size() >= FOND_MAX_POINTS) {
            return;
        }
        var x = (_x + _dx).toNumber();
        var y = (v + _dy).toNumber();
        _nx.add(x);
        _ny.add(y);
        var l = _nnb.size() - 1;
        _nnb[l] = _nnb[l] + 1;
        var b = l * 4;
        if (x < _nbox[b]) { _nbox[b] = x; }
        if (x > _nbox[b + 1]) { _nbox[b + 1] = x; }
        if (y < _nbox[b + 2]) { _nbox[b + 2] = y; }
        if (y > _nbox[b + 3]) { _nbox[b + 3] = y; }
    }

    hidden function installer() {
        if (_rejet || _aRefaire) {
            _nx = null; _ny = null; _ndeb = null; _nnb = null; _ntype = null; _nbox = null;
            etat = "";
            if (_aRefaire) {
                telecharger();
            }
            return;
        }
        fx = _nx; fy = _ny; ldeb = _ndeb; lnb = _nnb; ltype = _ntype; lbox = _nbox;
        _nx = null; _ny = null; _ndeb = null; _nnb = null; _ntype = null; _nbox = null;
        pret = ldeb.size() > 0;
        etat = "";
        sauvegarder();
        WatchUi.requestUpdate();
    }

    // ---------- Copie sur la montre ----------

    hidden function sauvegarder() {
        try {
            var ancien = Application.Storage.getValue("fmeta");
            if (ancien instanceof Dictionary && ancien["n"] != null) {
                for (var a = 0; a * FOND_BLOC < ancien["n"]; a++) {
                    Application.Storage.deleteValue("fx" + a);
                    Application.Storage.deleteValue("fy" + a);
                }
            }
            var k = 0;
            for (var i = 0; i < fx.size(); i += FOND_BLOC) {
                var f = i + FOND_BLOC;
                if (f > fx.size()) {
                    f = fx.size();
                }
                Application.Storage.setValue("fx" + k, fx.slice(i, f));
                Application.Storage.setValue("fy" + k, fy.slice(i, f));
                k++;
            }
            Application.Storage.setValue("flignes", [ldeb, lnb, ltype, lbox]);
            Application.Storage.setValue("fmeta", {
                "url" => _parcours.url, "lat0" => _parcours.lat0, "lon0" => _parcours.lon0, "n" => fx.size()
            });
        } catch (e) {
        }
    }

    hidden function chargerCache(p) {
        try {
            var m = Application.Storage.getValue("fmeta");
            if (!(m instanceof Dictionary) || !p.url.equals(m["url"]) || m["lat0"] != p.lat0 || m["lon0"] != p.lon0) {
                return false;
            }
            var n = m["n"];
            var x = [];
            var y = [];
            var k = 0;
            while (x.size() < n) {
                var bx = Application.Storage.getValue("fx" + k);
                var by = Application.Storage.getValue("fy" + k);
                if (bx == null || by == null) {
                    return false;
                }
                x.addAll(bx);
                y.addAll(by);
                k++;
            }
            var l = Application.Storage.getValue("flignes");
            if (!(l instanceof Array) || l.size() != 4) {
                return false;
            }
            fx = x; fy = y;
            ldeb = l[0]; lnb = l[1]; ltype = l[2]; lbox = l[3];
            pret = ldeb.size() > 0;
            return true;
        } catch (e) {
            return false;
        }
    }
}

// Sillage — chargement et géométrie du parcours GPX
import Toybox.Lang;
import Toybox.Math;
import Toybox.Application;
import Toybox.Communications;
import Toybox.StringUtil;
import Toybox.Timer;
import Toybox.System;
import Toybox.WatchUi;
import Toybox.Time;

const RAYON_TERRE = 6371000.0d;
const DEG_RAD = 0.017453292519943295d;
const MAX_POINTS = 1500;        // au-delà, la trace est allégée
const TAILLE_BLOC = 250;        // points par clé de stockage
const OCTETS_PAR_TIC = 2000;    // octets lus toutes les 50 ms
const TAILLE_MAX_FICHIER = 350000;
const BLOC_DESSIN = 16;         // points par morceau pour sauter ce qui est hors écran

// Codes des noms d'attributs "lat" et "lon" (3 octets)
const CODE_LAT = 7102836;
const CODE_LON = 7106414;

class Parcours {
    // Trace prête à l'emploi, en mètres autour du premier point
    var px;
    var py;
    var pd;               // distance cumulée depuis le départ
    var pe = null;        // altitude de chaque point en mètres (null si le GPX n'en a pas)
    var nb = 0;
    var total = 0.0;
    var lat0 = 0.0d;
    var lon0 = 0.0d;
    var cosLat0 = 1.0d;
    var pret = false;
    var etat = "";
    var progresLecture = -1;
    var url = "";
    // Cadre englobant pour l'aperçu avant le GPS
    var centreX = 0.0;
    var centreY = 0.0;
    var rayon = 100.0;
    // Boîte englobante de chaque morceau de BLOC_DESSIN points : minx, maxx, miny, maxy
    var boites = [];

    hidden var _suivi;
    hidden var _requete = false;
    hidden var _debutRequete = 0;
    hidden var _urlEnCours = "";

    // Lecture en cours
    hidden var _octets = null;
    hidden var _pos = 0;
    hidden var _timer = null;
    hidden var _nx = null;
    hidden var _ny = null;
    hidden var _ne = null;    // altitudes, null tant qu'elles ne sont pas lues
    hidden var _ae = null;
    hidden var _nlat0 = 0.0d;
    hidden var _nlon0 = 0.0d;
    hidden var _ncos = 1.0d;
    hidden var _pas = 8.0;
    hidden var _enAttente = false;
    hidden var _ax = 0.0;
    hidden var _ay = 0.0;
    hidden var _typePt = 0;   // 1 = trkpt, 2 = rtept

    // Automate de lecture du GPX
    hidden var _st = 0;
    hidden var _nom;
    hidden var _nomLong = 0;
    hidden var _attCode = 0;
    hidden var _attLong = 0;
    hidden var _debutAtt = false;
    hidden var _quel = 0;
    hidden var _guillemet = 34;
    hidden var _num = 0.0d;
    hidden var _div = 1.0d;
    hidden var _neg = false;
    hidden var _frac = false;
    hidden var _lat = null;
    hidden var _lon = null;

    // Résultat de distSeg (évite de créer des tableaux)
    hidden var _t = 0.0;
    hidden var _qx = 0.0;
    hidden var _qy = 0.0;

    function initialize(suivi) {
        _suivi = suivi;
        px = [];
        py = [];
        pd = [];
        _nom = new [5];
    }

    // ---------- Chargement ----------

    // Charge la copie gardée sur la montre, puis met à jour depuis Internet si le téléphone est là
    function demarrer() {
        var u = lireUrl();
        if (u.length() == 0) {
            if (!pret) {
                etat = "Aucun parcours.\nAjoute l'adresse\ndu fichier GPX.";
            }
            signaler();
            return;
        }
        if (!pret || !u.equals(url)) {
            chargerCache(u);
        }
        if (System.getDeviceSettings().phoneConnected) {
            telecharger(u);
        } else if (!pret) {
            etat = "Téléphone non connecté.\nOuvre Garmin Connect\nsur l'iPhone.";
            signaler();
        }
    }

    function lireUrl() {
        var u = lirePropriete("urlParcours", "");
        if (!(u instanceof String)) {
            return "";
        }
        // Un lien github.com/.../blob/... devient le lien brut du fichier
        var i = u.find("github.com/");
        if (i != null && u.find("/blob/") != null && u.find("raw.githubusercontent") == null) {
            var chemin = u.substring(i + 11, u.length());
            var j = chemin.find("/blob/");
            u = "https://raw.githubusercontent.com/" + chemin.substring(0, j) + "/" + chemin.substring(j + 6, chemin.length());
        }
        return u;
    }

    hidden function telecharger(u) {
        // une requête restée sans réponse plus de 40 s est abandonnée
        if (_requete && _timer == null && System.getTimer() - _debutRequete > 40000) {
            _requete = false;
        }
        if (_requete || _timer != null) {
            return;
        }
        _debutRequete = System.getTimer();
        if (u.length() < 8 || !u.substring(0, 8).equals("https://")) {
            erreur("L'adresse doit\ncommencer par https://");
            return;
        }
        _requete = true;
        _urlEnCours = u;
        if (!pret) {
            etat = "Téléchargement\ndu parcours...";
        }
        signaler();
        // Paramètre unique : contourne le cache de GitHub (5 min) après un nouvel envoi
        var adresse = u + (u.find("?") == null ? "?v=" : "&v=") + Time.now().value();
        Communications.makeWebRequest(adresse, null, {
            :method => Communications.HTTP_REQUEST_METHOD_GET,
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_TEXT_PLAIN
        }, method(:surReponse));
    }

    function surReponse(code, data) as Void {
        _requete = false;
        if (code != 200 || !(data instanceof String)) {
            erreur(messageErreur(code));
            return;
        }
        if (data.length() > TAILLE_MAX_FICHIER) {
            erreur("Fichier GPX trop gros.\nAllège la trace.");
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
            erreur("Lecture du fichier\nimpossible.");
            return;
        }
        commencerLecture(octets);
    }

    hidden function messageErreur(code) {
        if (code == 404) {
            return "Fichier introuvable (404).\nVérifie l'adresse.";
        }
        if (code == -104 || code == -2) {
            return "Téléphone non connecté.";
        }
        if (code == -402 || code == -403) {
            return "Fichier trop gros\npour la montre.";
        }
        if (code == -400 || code == -1002) {
            return "Le serveur n'envoie pas\nun fichier texte.";
        }
        return "Erreur de téléchargement\n(code " + code + ")";
    }

    hidden function erreur(texte) {
        if (pret) {
            _suivi.afficherMessage(texte);
        } else {
            etat = texte;
        }
        signaler();
    }

    hidden function signaler() {
        WatchUi.requestUpdate();
    }

    // ---------- Lecture du GPX, par petits morceaux ----------

    hidden function commencerLecture(octets) {
        _octets = octets;
        _pos = 0;
        _nx = [];
        _ny = [];
        _ne = [];
        _ae = null;
        _pas = 8.0;
        _enAttente = false;
        _typePt = 0;
        _st = 0;
        _lat = null;
        _lon = null;
        progresLecture = 0;
        _timer = new Timer.Timer();
        _timer.start(method(:etapeLecture), 50, true);
    }

    function etapeLecture() as Void {
        var o = _octets;
        var n = o.size();
        var fin = _pos + OCTETS_PAR_TIC;
        if (fin > n) {
            fin = n;
        }
        for (var i = _pos; i < fin; i++) {
            lireOctet(o[i]);
        }
        _pos = fin;
        progresLecture = (n > 0) ? (_pos * 100) / n : 100;
        if (_pos >= n) {
            terminerLecture();
        }
        if (!pret) {
            signaler();
        }
    }

    hidden function lireOctet(b) {
        if (_st == 0) {
            // texte : on attend '<'
            if (b == 60) {
                _st = 1;
                _nomLong = 0;
                _lat = null;
                _lon = null;
            }
        } else if (_st == 1) {
            // nom de la balise
            if (b == 32 || b == 9 || b == 10 || b == 13) {
                _st = estPoint() ? 2 : 6;
                _debutAtt = true;
                _attLong = 0;
                _attCode = 0;
            } else if (b == 62) {
                _st = 0;
                if (_nomLong == 3 && _nom[0] == 101 && _nom[1] == 108 && _nom[2] == 101) {
                    // <ele> : altitude du point qu'on vient de lire
                    _st = 7;
                    _num = 0.0d;
                    _div = 1.0d;
                    _neg = false;
                    _frac = false;
                }
            } else {
                if (_nomLong < 5) {
                    _nom[_nomLong] = b;
                }
                _nomLong++;
            }
        } else if (_st == 2) {
            // attributs d'un point
            if (b == 62) {
                if (_lat != null && _lon != null) {
                    ajouterPoint(_lat, _lon);
                }
                _st = 0;
            } else if (b == 32 || b == 9 || b == 10 || b == 13) {
                _debutAtt = true;
                _attLong = 0;
                _attCode = 0;
            } else if (b == 61) {
                _quel = 0;
                if (_debutAtt && _attLong == 3) {
                    if (_attCode == CODE_LAT) {
                        _quel = 1;
                    } else if (_attCode == CODE_LON) {
                        _quel = 2;
                    }
                }
                _st = 3;
            } else if (_debutAtt) {
                if (_attLong < 3) {
                    _attCode = _attCode * 256 + b;
                }
                _attLong++;
            }
        } else if (_st == 3) {
            // on attend le guillemet ouvrant
            if (b == 34 || b == 39) {
                _guillemet = b;
                if (_quel > 0) {
                    _st = 4;
                    _num = 0.0d;
                    _div = 1.0d;
                    _neg = false;
                    _frac = false;
                } else {
                    _st = 5;
                }
            }
        } else if (_st == 4) {
            // nombre (latitude ou longitude)
            if (b == _guillemet) {
                var v = _num / _div;
                if (_neg) {
                    v = -v;
                }
                if (_quel == 1) {
                    _lat = v;
                } else {
                    _lon = v;
                }
                _st = 2;
                _debutAtt = false;
            } else if (b >= 48 && b <= 57) {
                _num = _num * 10.0d + (b - 48);
                if (_frac) {
                    _div = _div * 10.0d;
                }
            } else if (b == 45) {
                _neg = true;
            } else if (b == 46) {
                _frac = true;
            }
        } else if (_st == 5) {
            // valeur d'un autre attribut : ignorée
            if (b == _guillemet) {
                _st = 2;
                _debutAtt = false;
            }
        } else if (_st == 7) {
            // altitude, jusqu'à la balise suivante
            if (b == 60) {
                noterAltitude((_neg ? -_num : _num) / _div);
                _st = 1;
                _nomLong = 0;
                _lat = null;
                _lon = null;
            } else if (b >= 48 && b <= 57) {
                _num = _num * 10.0d + (b - 48);
                if (_frac) {
                    _div = _div * 10.0d;
                }
            } else if (b == 45) {
                _neg = true;
            } else if (b == 46) {
                _frac = true;
            }
        } else {
            // autre balise : on attend sa fin
            if (b == 62) {
                _st = 0;
            }
        }
    }

    // trkpt (trace) ou rtept (itinéraire) ; on garde le premier type rencontré
    hidden function estPoint() {
        if (_nomLong != 5) {
            return false;
        }
        var t = 0;
        if (_nom[0] == 116 && _nom[1] == 114 && _nom[2] == 107 && _nom[3] == 112 && _nom[4] == 116) {
            t = 1;
        } else if (_nom[0] == 114 && _nom[1] == 116 && _nom[2] == 101 && _nom[3] == 112 && _nom[4] == 116) {
            t = 2;
        }
        if (t == 0) {
            return false;
        }
        if (_typePt == 0) {
            _typePt = t;
        }
        return t == _typePt;
    }

    hidden function noterAltitude(v) {
        if (_enAttente) {
            _ae = v.toFloat();
        } else if (_ne.size() > 0) {
            _ne[_ne.size() - 1] = v.toFloat();
        }
    }

    hidden function ajouterPoint(latDeg, lonDeg) {
        var la = latDeg * DEG_RAD;
        var lo = lonDeg * DEG_RAD;
        if (_nx.size() == 0) {
            _nlat0 = la;
            _nlon0 = lo;
            _ncos = Math.cos(la);
            _nx.add(0.0);
            _ny.add(0.0);
            _ne.add(null);
            return;
        }
        var x = ((lo - _nlon0) * _ncos * RAYON_TERRE).toFloat();
        var y = ((la - _nlat0) * RAYON_TERRE).toFloat();
        var k = _nx.size() - 1;
        var dx = x - _nx[k];
        var dy = y - _ny[k];
        if (dx * dx + dy * dy < _pas * _pas) {
            // trop proche du point précédent : gardé de côté pour la fin
            _enAttente = true;
            _ax = x;
            _ay = y;
            _ae = null;
            return;
        }
        _nx.add(x);
        _ny.add(y);
        _ne.add(null);
        _enAttente = false;
        if (_nx.size() >= MAX_POINTS) {
            decimer();
        }
    }

    // Garde un point sur deux (et le dernier)
    hidden function decimer() {
        var n = _nx.size();
        var x = [];
        var y = [];
        var z = [];
        for (var i = 0; i < n; i += 2) {
            x.add(_nx[i]);
            y.add(_ny[i]);
            z.add(_ne[i]);
        }
        if ((n - 1) % 2 != 0) {
            x.add(_nx[n - 1]);
            y.add(_ny[n - 1]);
            z.add(_ne[n - 1]);
        }
        _nx = x;
        _ny = y;
        _ne = z;
        _pas = _pas * 2;
    }

    hidden function terminerLecture() {
        _timer.stop();
        _timer = null;
        _octets = null;
        progresLecture = -1;
        if (_enAttente) {
            _nx.add(_ax);
            _ny.add(_ay);
            _ne.add(_ae);
            _enAttente = false;
        }
        if (_nx.size() < 2) {
            _nx = null;
            _ny = null;
            _ne = null;
            erreur("Aucun point trouvé\ndans le fichier GPX.");
            return;
        }
        installer(_nx, _ny, _nlat0, _nlon0, _ne);
        _nx = null;
        _ny = null;
        _ne = null;
        url = _urlEnCours;
        etat = "";
        sauvegarder();
        _suivi.nouveauParcours();
    }

    hidden function installer(x, y, la0, lo0, z) {
        var n = x.size();
        // altitudes : utiles seulement si tous les points en ont une
        pe = (z != null && z.size() == n) ? z : null;
        for (var a = 0; pe != null && a < n; a++) {
            if (z[a] == null) {
                pe = null;
            }
        }
        var d = new [n];
        var t = 0.0;
        var minX = x[0];
        var maxX = x[0];
        var minY = y[0];
        var maxY = y[0];
        d[0] = 0.0;
        for (var i = 1; i < n; i++) {
            var dx = x[i] - x[i - 1];
            var dy = y[i] - y[i - 1];
            t += Math.sqrt(dx * dx + dy * dy);
            d[i] = t;
            if (x[i] < minX) { minX = x[i]; }
            if (x[i] > maxX) { maxX = x[i]; }
            if (y[i] < minY) { minY = y[i]; }
            if (y[i] > maxY) { maxY = y[i]; }
        }
        px = x;
        py = y;
        pd = d;
        nb = n;
        total = t;
        lat0 = la0;
        lon0 = lo0;
        cosLat0 = Math.cos(la0);
        centreX = (minX + maxX) / 2.0;
        centreY = (minY + maxY) / 2.0;
        var r = (maxX - minX) > (maxY - minY) ? (maxX - minX) / 2.0 : (maxY - minY) / 2.0;
        rayon = r < 50.0 ? 50.0 : r;
        var nbBoites = (n - 2) / BLOC_DESSIN + 1;
        var bt = new [nbBoites * 4];
        for (var k = 0; k < nbBoites; k++) {
            var i0 = k * BLOC_DESSIN;
            var i1 = i0 + BLOC_DESSIN;
            if (i1 > n - 1) {
                i1 = n - 1;
            }
            var bx0 = x[i0];
            var bx1 = bx0;
            var by0 = y[i0];
            var by1 = by0;
            for (var j = i0 + 1; j <= i1; j++) {
                if (x[j] < bx0) { bx0 = x[j]; }
                if (x[j] > bx1) { bx1 = x[j]; }
                if (y[j] < by0) { by0 = y[j]; }
                if (y[j] > by1) { by1 = y[j]; }
            }
            bt[k * 4] = bx0;
            bt[k * 4 + 1] = bx1;
            bt[k * 4 + 2] = by0;
            bt[k * 4 + 3] = by1;
        }
        boites = bt;
        pret = n >= 2;
    }

    // ---------- Copie sur la montre (pour partir sans réseau) ----------

    hidden function sauvegarder() {
        try {
            // efface seulement l'ancien parcours (la carte est gardée à part)
            var ancien = Application.Storage.getValue("meta");
            if (ancien instanceof Dictionary && ancien["n"] != null) {
                for (var a = 0; a * TAILLE_BLOC < ancien["n"]; a++) {
                    Application.Storage.deleteValue("x" + a);
                    Application.Storage.deleteValue("y" + a);
                    Application.Storage.deleteValue("e" + a);
                }
            }
            var k = 0;
            for (var i = 0; i < nb; i += TAILLE_BLOC) {
                var f = i + TAILLE_BLOC;
                if (f > nb) {
                    f = nb;
                }
                Application.Storage.setValue("x" + k, px.slice(i, f));
                Application.Storage.setValue("y" + k, py.slice(i, f));
                if (pe != null) {
                    Application.Storage.setValue("e" + k, pe.slice(i, f));
                }
                k++;
            }
            Application.Storage.setValue("meta", {"url" => url, "n" => nb, "lat0" => lat0, "lon0" => lon0});
        } catch (e) {
            // pas grave : le parcours reste utilisable jusqu'à la fermeture
        }
    }

    hidden function chargerCache(u) {
        try {
            var meta = Application.Storage.getValue("meta");
            if (meta == null || !(meta instanceof Dictionary)) {
                return;
            }
            if (!u.equals(meta["url"])) {
                return;
            }
            var n = meta["n"];
            var x = [];
            var y = [];
            var z = [];
            var k = 0;
            while (x.size() < n) {
                var bx = Application.Storage.getValue("x" + k);
                var by = Application.Storage.getValue("y" + k);
                if (bx == null || by == null) {
                    return;
                }
                x.addAll(bx);
                y.addAll(by);
                var bz = Application.Storage.getValue("e" + k);
                if (bz != null) {
                    z.addAll(bz);
                }
                k++;
            }
            if (x.size() < 2) {
                return;
            }
            installer(x, y, meta["lat0"], meta["lon0"], z);
            url = u;
            etat = "";
            _suivi.nouveauParcours();
        } catch (e) {
            // copie illisible : on attend le téléchargement
        }
    }

    // ---------- Géométrie ----------

    function projeter(latDeg, lonDeg) {
        var la = latDeg * DEG_RAD;
        var lo = lonDeg * DEG_RAD;
        return [((lo - lon0) * cosLat0 * RAYON_TERRE).toFloat(), ((la - lat0) * RAYON_TERRE).toFloat()];
    }

    hidden function distSeg(i, x, y) {
        var ax = px[i];
        var ay = py[i];
        var dx = px[i + 1] - ax;
        var dy = py[i + 1] - ay;
        var l2 = dx * dx + dy * dy;
        var t = 0.0;
        if (l2 > 0.0) {
            t = ((x - ax) * dx + (y - ay) * dy) / l2;
            if (t < 0.0) {
                t = 0.0;
            } else if (t > 1.0) {
                t = 1.0;
            }
        }
        _t = t;
        _qx = ax + t * dx;
        _qy = ay + t * dy;
        var ex = x - _qx;
        var ey = y - _qy;
        return ex * ex + ey * ey;
    }

    // Segment du parcours qui correspond le mieux à la position, entre sMin et sMax
    // (en mètres depuis le départ) : [indice, t, distance, x projeté, y projeté].
    // Quand le parcours repasse au même endroit, la distance seule ne suffit pas à
    // savoir à quel passage on est. On ajoute donc :
    //  - poids x l'écart avec sPrevu, là où l'on s'attend à être (au plus « plafond » mètres) ;
    //  - 25 m si l'on avance à l'opposé du tracé (cap en radians, null si l'on est trop lent).
    function chercher(x, y, sMin, sMax, sPrevu, poids, plafond, cap) {
        if (!pret) {
            return null;
        }
        var iMin = -1;
        var coutMin = 1.0e9;
        for (var i = 0; i < nb - 1; i++) {
            if (pd[i + 1] < sMin) {
                continue;
            }
            if (pd[i] > sMax) {
                break;
            }
            var d2 = distSeg(i, x, y);
            if (d2 >= coutMin * coutMin) {
                continue;
            }
            var ec = pd[i] + _t * (pd[i + 1] - pd[i]) - sPrevu;
            if (ec < 0) {
                ec = -ec;
            }
            ec = ec * poids;
            var cout = Math.sqrt(d2) + (ec > plafond ? plafond : ec);
            if (cap != null && cout < coutMin && ecartCap(i, cap) > 2.1) {
                cout += 25.0;
            }
            if (cout < coutMin) {
                coutMin = cout;
                iMin = i;
            }
        }
        if (iMin < 0) {
            return null;
        }
        var dFinal = distSeg(iMin, x, y);
        return [iMin, _t, Math.sqrt(dFinal), _qx, _qy];
    }

    // Altitude du parcours à s mètres du départ ; i = segment proche, pour chercher vite
    hidden function altitudeA(s, i) {
        while (i > 0 && pd[i] > s) { i--; }
        while (i < nb - 2 && pd[i + 1] < s) { i++; }
        var l = pd[i + 1] - pd[i];
        return pe[i] + (l > 0 ? (s - pd[i]) / l : 0.0) * (pe[i + 1] - pe[i]);
    }

    // Pente du parcours autour de s, un peu en avance sur le coureur (0.05 = 5 %)
    function pente(s, i) {
        if (pe == null || i < 0) {
            return 0.0;
        }
        var a = s - 30.0;
        var b = s + 90.0;
        if (a < 0) { a = 0.0; }
        if (b > total) { b = total; }
        return b - a < 40.0 ? 0.0 : (altitudeA(b, i) - altitudeA(a, i)) / (b - a);
    }

    // Angle entre notre cap et le sens du tracé, de 0 (même sens) à pi (sens opposé)
    function ecartCap(i, cap) {
        var dx = px[i + 1] - px[i];
        var dy = py[i + 1] - py[i];
        if (dx * dx + dy * dy < 1.0) {
            return 0.0;
        }
        var d = cap - Math.atan2(dx, dy);
        while (d > Math.PI) { d -= 2 * Math.PI; }
        while (d < -Math.PI) { d += 2 * Math.PI; }
        return d < 0 ? -d : d;
    }

    // Départ et arrivée proches l'un de l'autre (boucle ou aller-retour)
    function enBoucle() {
        var dx = px[nb - 1] - px[0];
        var dy = py[nb - 1] - py[0];
        return Math.sqrt(dx * dx + dy * dy) < total * 0.25;
    }
}

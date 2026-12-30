// Sillage — position, suivi du parcours, alertes et enregistrement
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.Activity;
import Toybox.ActivityRecording;
import Toybox.Attention;
import Toybox.Application;
import Toybox.System;
import Toybox.WatchUi;

class Suivi {
    var parcours;
    var fond;
    var page = 0;                 // 0 = carte, 1 = grands chiffres, 2 = données
    var zooms = [50, 100, 200, 400, 800, 1600, 3200, 6400];
    var zoom = 3;                 // rayon affiché : 400 m

    var aFix = false;
    var qualite = 0;
    var lat = null;
    var lon = null;
    var x = 0.0;
    var y = 0.0;
    var cap = 0.0;                // radians, 0 = nord
    var vitesse = 0.0;            // m/s
    var vitesseLissee = 0.0;      // m/s, lissée sur quelques secondes pour l'allure
    var altitude = null;
    var cible = 465.0;            // allure visée ici, selon la pente (s/km)
    hidden var _pente = 0.0;
    hidden var _vitesseTenue = 0.0;     // m/s, moyenne sur une quinzaine de secondes
    hidden var _attendu = 0.0;          // secondes qu'il aurait fallu à l'allure visée
    hidden var _attenduKm = 0.0;

    var idx = -1;                 // segment du parcours où l'on se trouve
    var ecart = 0.0;
    var progression = 0.0;
    var qx = 0.0;                 // point le plus proche sur le parcours
    var qy = 0.0;
    var hors = false;
    var mauvaisSens = false;
    var arrive = false;
    var rejoint = false;          // vrai une fois qu'on est arrivé sur le parcours

    var session = null;
    var message = null;
    var finMessage = 0;

    hidden var _dernierKm = 0;
    hidden var _tempsDernierKm = 0;
    hidden var _compteHors = 0;
    hidden var _compteSens = 0;
    hidden var _derniereAlerte = 0;
    hidden var _compteRecherche = 0;
    hidden var _compteRejoint = 0;
    hidden var _aPos = false;           // x et y contiennent la position précédente
    hidden var _couru = 0.0;            // mètres faits depuis qu'on a rejoint le parcours
    hidden var _entree = 0.0;           // endroit du parcours où on l'a rejoint, en mètres
    hidden var _alerteSens = 0;
    hidden var _partout = false;        // « Me relocaliser » : chercher aussi sur la fin du parcours
    hidden var _economeActif = false;   // mode automatique : passé en GPS seul
    hidden var _bonsFix = 0;            // points GPS de bonne qualité d'affilée

    // Réglages gardés en mémoire (relus seulement quand ils changent)
    var rSeuil = 40;
    var rAlertes = true;
    var rSport = 2;
    var rOrientation = 1;
    var rFond = true;
    var rAllure = 465;            // allure visée, en secondes par km (0 = aucune)
    var rSatellites = 0;          // 0 = automatique, 1 = GPS seul, 2 = GPS + Galileo
    var dernierFix = 0;           // heure du dernier point GPS reçu

    function initialize() {
        chargerReglages();
        parcours = new Parcours(self);
        fond = new Fond(self);
    }

    // Renvoie true si le choix des satellites a changé
    function chargerReglages() {
        var ancienSat = rSatellites;
        rSeuil = lirePropriete("seuilEcart", 40);
        rAlertes = lirePropriete("alertes", true) == true;
        rSport = lirePropriete("sport", 2);
        rOrientation = lirePropriete("orientation", 1);
        rFond = lirePropriete("fondCarte", true) == true;
        rSatellites = lirePropriete("satellites", 0);
        rAllure = lirePropriete("allureVisee", 465);
        return ancienSat != rSatellites;
    }

    // ---------- GPS ----------

    // Mode automatique : GPS + Galileo pour trouver vite la position,
    // puis GPS seul (plus économe) une fois le signal bien établi
    function demarrerGps() {
        var multi = (rSatellites == 2) || (rSatellites == 0 && !_economeActif);
        appliquerGps(multi);
    }

    hidden function appliquerGps(multi) {
        var options = null;
        if (Position has :hasConfigurationSupport) {
            var conf = multi ? Position.CONFIGURATION_GPS_GALILEO : Position.CONFIGURATION_GPS;
            if (Position.hasConfigurationSupport(conf)) {
                options = {:acquisitionType => Position.LOCATION_CONTINUOUS, :configuration => conf};
            }
        }
        if (options == null && (Position has :CONSTELLATION_GPS)) {
            var c = multi ? [Position.CONSTELLATION_GPS, Position.CONSTELLATION_GALILEO] : [Position.CONSTELLATION_GPS];
            options = {:acquisitionType => Position.LOCATION_CONTINUOUS, :constellations => c};
        }
        try {
            if (options != null) {
                Position.enableLocationEvents(options, method(:surPosition));
                return;
            }
        } catch (e) {
        }
        Position.enableLocationEvents(Position.LOCATION_CONTINUOUS, method(:surPosition));
    }

    // Appelé chaque seconde : bascule entre recherche rapide et mode économe
    function surveillerGps() {
        if (rSatellites != 0) {
            return;
        }
        if (!_economeActif && _bonsFix >= 30) {
            _economeActif = true;
            appliquerGps(false);
        } else if (_economeActif && System.getTimer() - dernierFix > 20000) {
            // signal perdu (tunnel, forêt dense...) : on reprend tous les satellites
            _economeActif = false;
            _bonsFix = 0;
            appliquerGps(true);
        }
    }

    // Après un changement de réglage
    function redemarrerGps() {
        _economeActif = false;
        _bonsFix = 0;
        arreterGps();
        demarrerGps();
    }

    function arreterGps() {
        Position.enableLocationEvents(Position.LOCATION_DISABLE, method(:surPosition));
    }

    function surPosition(info as Position.Info) as Void {
        qualite = (info.accuracy == null) ? 0 : info.accuracy;
        if (info.position == null || qualite < Position.QUALITY_POOR) {
            aFix = false;   // l'écran sera redessiné par la minuterie
            _bonsFix = 0;
            return;
        }
        var ecoule = (System.getTimer() - dernierFix) / 1000.0;
        if (ecoule > 5.0) { ecoule = 5.0; }
        dernierFix = System.getTimer();
        if (qualite >= Position.QUALITY_GOOD) {
            _bonsFix++;
        } else {
            _bonsFix = 0;
        }
        var deg = info.position.toDegrees();
        lat = deg[0];
        lon = deg[1];
        aFix = true;
        vitesse = (info.speed != null) ? info.speed : 0.0;
        vitesseLissee = vitesseLissee * 0.7 + vitesse * 0.3;
        _vitesseTenue = _vitesseTenue * 0.93 + vitesse * 0.07;
        altitude = info.altitude;
        if (vitesse > 1.0 && info.heading != null) {
            cap = info.heading;
        } else {
            var ai = Activity.getActivityInfo();
            if (ai != null && ai.currentHeading != null) {
                cap = ai.currentHeading;
            }
        }
        localiser();
        majCible();
        if (enregistre()) {
            _attendu += vitesse * ecoule * cible / 1000.0;
        }
        verifierKilometre();
        WatchUi.requestUpdate();
    }

    // Appelé quand un parcours (nouveau ou gardé en mémoire) est prêt
    function nouveauParcours() {
        recommencer(false);
        afficherMessage("Parcours chargé\n" + fmtDist(parcours.total));
        localiser();
        fond.preparer(parcours);
    }

    // Menu « Me relocaliser »
    function relocaliser() {
        recommencer(true);
        localiser();
    }

    hidden function recommencer(partout) {
        idx = -1;
        progression = 0.0;
        ecart = 0.0;
        hors = false;
        mauvaisSens = false;
        arrive = false;
        rejoint = false;
        _partout = partout;
        _compteHors = 0;
        _compteSens = 0;
        _compteRejoint = 0;
        _aPos = false;
        _couru = 0.0;
        _alerteSens = 0;
    }

    // Jusqu'où chercher sur le parcours. Sur une boucle, le départ et l'arrivée sont au
    // même endroit : la fin reste interdite tant qu'on n'a pas couru assez pour y être.
    hidden function limite(p) {
        if (_partout || !p.enBoucle() || _couru >= p.total * 0.4) {
            return p.total;
        }
        var l = p.total * 0.6;
        return progression + 200.0 > l ? progression + 200.0 : l;
    }

    hidden function localiser() {
        var p = parcours;
        if (!p.pret || lat == null) {
            return;
        }
        var xy = p.projeter(lat, lon);
        var pas = 0.0;
        if (_aPos) {
            var mx = xy[0] - x;
            var my = xy[1] - y;
            pas = Math.sqrt(mx * mx + my * my);
        }
        _aPos = true;
        x = xy[0];
        y = xy[1];
        var sens = vitesse > 1.0 ? cap : null;
        var bouge = vitesse > 0.5 || pas > 3.0;
        var r;

        // En route vers le parcours : on cherche où le rejoindre, sans alerte
        if (!rejoint) {
            r = p.chercher(x, y, 0.0, limite(p), 0.0, 0.02, 15.0, sens);
            if (r == null) {
                return;
            }
            ecart = r[2];
            qx = r[3];
            qy = r[4];
            _compteRejoint = (ecart <= rSeuil) ? _compteRejoint + 1 : 0;
            if (_compteRejoint >= 2) {
                rejoint = true;
                placer(p, r);
                _entree = progression;
                alerter(5);
            }
            return;
        }

        if (bouge && pas < 300.0) {
            _couru += pas;
        }
        // Sur le parcours : on avance de proche en proche.
        // Perdu ou à contresens : une fois toutes les 3 s, on cherche plus loin.
        var large = false;
        if (hors || mauvaisSens) {
            _compteRecherche = (_compteRecherche + 1) % 3;
            large = _compteRecherche == 0;
        }
        if (large) {
            r = p.chercher(x, y, 0.0, limite(p), progression, 0.02, 15.0, sens);
        } else {
            var quart = p.total * 0.25;
            var avant = 120.0 + 2.0 * pas;
            var arriere = 80.0;
            if (avant > quart) { avant = quart; }
            if (arriere > quart) { arriere = quart; }
            r = p.chercher(x, y, progression - arriere, progression + avant,
                           bouge ? progression + pas : progression, 0.15, 1000.0, sens);
        }
        if (r == null) {
            return;
        }
        placer(p, r);
        controler(p);
    }

    hidden function placer(p, r) {
        idx = r[0];
        ecart = r[2];
        qx = r[3];
        qy = r[4];
        var a = p.pd[idx];
        progression = a + r[1] * (p.pd[idx + 1] - a);
    }

    hidden function controler(p) {
        // Une fois arrivé, plus d'alerte : on peut rentrer chez soi tranquille
        if (arrive) {
            hors = false;
            mauvaisSens = false;
            return;
        }
        var seuil = rSeuil;
        var maintenant = System.getTimer();

        // Hors parcours (3 mesures de suite pour éviter les fausses alertes)
        if (ecart > seuil) {
            _compteHors++;
            if (_compteHors >= 3) {
                var suivi = progression - _entree;
                if (!hors && suivi < 100.0 && suivi > -100.0) {
                    // on n'a fait que croiser le parcours (en allant au départ) : pas d'alerte
                    recommencer(_partout);
                    return;
                }
                if (!hors) {
                    hors = true;
                    mauvaisSens = false;
                    alerter(1);
                    _derniereAlerte = maintenant;
                } else if (maintenant - _derniereAlerte > 45000) {
                    alerter(1);
                    _derniereAlerte = maintenant;
                }
            }
        } else {
            _compteHors = 0;
            if (hors && ecart < seuil * 0.7) {
                hors = false;
                alerter(2);
            }
        }

        // Mauvais sens : on avance à l'opposé du tracé
        if (!hors && vitesse > 1.0) {
            var d = p.ecartCap(idx, cap);
            if (d > 2.1) {
                _compteSens++;
                if (_compteSens >= 8 && !mauvaisSens) {
                    mauvaisSens = true;
                    if (_alerteSens == 0 || maintenant - _alerteSens > 60000) {
                        _alerteSens = maintenant;
                        alerter(3);
                    }
                }
            } else if (d < 1.2) {
                _compteSens = 0;
                mauvaisSens = false;
            }
        }

        // Arrivée : au bout du tracé, et après avoir vraiment couru
        if (p.total - progression < 30.0 && ecart <= seuil && (_partout || _couru >= p.total * 0.35)) {
            arrive = true;
            hors = false;
            mauvaisSens = false;
            alerter(4);
        }
    }

    // 1 hors parcours, 2 retour, 3 mauvais sens, 4 arrivée, 5 parcours rejoint au départ
    hidden function alerter(type) {
        var textes = ["", "Hors parcours !", "De retour\nsur le parcours", "Mauvais sens ?", "Arrivée !",
                      "C'est parti !\n" + fmtDist(parcours.total - progression)];
        if (type == 1 || type == 3) {
            page = 0;   // on montre la carte pour rejoindre le tracé
        }
        afficherMessage(textes[type]);
        if (!rAlertes && type != 4) {
            return;
        }
        if (Attention has :vibrate) {
            var v;
            if (type == 2 || type == 5) {
                v = [new Attention.VibeProfile(50, 250)];
            } else if (type == 4) {
                v = [new Attention.VibeProfile(100, 300), new Attention.VibeProfile(0, 150),
                     new Attention.VibeProfile(100, 300), new Attention.VibeProfile(0, 150),
                     new Attention.VibeProfile(100, 700)];
            } else {
                v = [new Attention.VibeProfile(100, 500), new Attention.VibeProfile(0, 200),
                     new Attention.VibeProfile(100, 500)];
            }
            Attention.vibrate(v);
        }
        if (Attention has :playTone) {
            try {
                Attention.playTone((type == 2 || type == 5) ? Attention.TONE_KEY : Attention.TONE_ALERT_HI);
            } catch (e) {
            }
        }
        if (Attention has :backlight) {
            try {
                Attention.backlight(true);
            } catch (e) {
            }
        }
    }

    function afficherMessage(texte) {
        message = texte;
        finMessage = System.getTimer() + 4000;
        WatchUi.requestUpdate();
    }

    // ---------- Allure ----------

    // Allure affichée en min/km (sauf à vélo, en km/h)
    function enAllure() {
        return rSport != 3;
    }

    function texteVitesse(v) {
        if (!enAllure()) {
            return (v * 3.6).format("%.1f") + " km/h";
        }
        return fmtAllure(v) + " /km";
    }

    // ---------- Allure visée ----------

    function viseAllure() {
        return rAllure > 0 && enAllure();
    }

    // -1 trop vite, 0 dans l'allure, 1 plus tranquille, null si l'on ne court pas.
    // Marge de 20 secondes par km de chaque côté.
    function jugerAllure(secondes, visee) {
        if (!viseAllure() || secondes == null) {
            return null;
        }
        if (secondes < visee - 20) {
            return -1;
        }
        return secondes > visee + 20 ? 1 : 0;
    }

    // Allure visée à cet endroit du parcours. En montée, elle ralentit à effort égal :
    // 4,5 % de temps en plus par 1 % de pente (équation de course de l'ACSM).
    // En descente, elle ne change pas : accélérer y fatigue les genoux et les tibias.
    hidden function majCible() {
        var p = (rejoint && !hors && !arrive) ? parcours.pente(progression, idx) : 0.0;
        _pente = _pente * 0.85 + p * 0.15;
        cible = rAllure * (_pente > 0.0 ? 1.0 + 4.5 * _pente : 1.0);
    }

    // Côte trop raide pour courir tranquillement : mieux vaut marcher
    function coteRaide() {
        return viseAllure() && cible > 720.0 && _pente > 0.06;
    }

    function etatAllure() {
        if (!aFix || _vitesseTenue < 1.4) {
            return null;   // à l'arrêt ou en marchant
        }
        return jugerAllure(1000.0 / _vitesseTenue, cible);
    }

    // Allure moyenne de la sortie en cours
    function allureMoyenne() {
        var ai = Activity.getActivityInfo();
        if (ai == null || ai.elapsedDistance == null || ai.timerTime == null || ai.elapsedDistance < 50) {
            return null;
        }
        return ai.elapsedDistance / (ai.timerTime / 1000.0);
    }

    // Une vibration et l'allure du kilomètre à chaque kilomètre
    hidden function verifierKilometre() {
        if (!enregistre()) {
            return;
        }
        var ai = Activity.getActivityInfo();
        if (ai == null || ai.elapsedDistance == null || ai.timerTime == null) {
            return;
        }
        var km = (ai.elapsedDistance / 1000.0).toNumber();
        if (km > _dernierKm && ai.timerTime > _tempsDernierKm) {
            var duree = (ai.timerTime - _tempsDernierKm) / 1000;
            _dernierKm = km;
            _tempsDernierKm = ai.timerTime;
            var texte = "Km " + km + "\n";
            if (enAllure()) {
                var tenue = (duree / 60).toString() + ":" + (duree % 60).format("%02d") + " /km";
                var avis = jugerAllure(duree, _attendu - _attenduKm);
                _attenduKm = _attendu;
                if (avis == null) {
                    texte = texte + tenue;
                } else {
                    texte = "Km " + km + " : " + tenue + "\n" + (avis < 0 ? "Trop vite" : (avis == 0 ? "Bonne allure" : "Tranquille"));
                }
            } else {
                texte = texte + (3600.0 / duree).format("%.1f") + " km/h";
            }
            afficherMessage(texte);
            if (rAlertes && (Attention has :vibrate)) {
                Attention.vibrate([new Attention.VibeProfile(80, 200), new Attention.VibeProfile(0, 150),
                                   new Attention.VibeProfile(80, 200)]);
            }
        }
    }

    // ---------- Enregistrement de l'activité ----------

    function enregistre() {
        return session != null && session.isRecording();
    }

    function demarrerActivite() {
        var reprise = session != null;
        if (session == null) {
            _dernierKm = 0;
            _tempsDernierKm = 0;
            _attendu = 0.0;
            _attenduKm = 0.0;
            session = ActivityRecording.createSession({
                :name => "Sillage",
                :sport => sportChoisi(),
                :subSport => Activity.SUB_SPORT_GENERIC
            });
        }
        session.start();
        afficherMessage(reprise ? "Reprise" : "Enregistrement\nlancé");
    }

    function pause() {
        if (enregistre()) {
            session.stop();
        }
    }

    function enregistrer() {
        if (session != null) {
            if (session.isRecording()) {
                session.stop();
            }
            session.save();
            session = null;
            afficherMessage("Activité enregistrée");
        }
    }

    function supprimer() {
        if (session != null) {
            if (session.isRecording()) {
                session.stop();
            }
            session.discard();
            session = null;
            afficherMessage("Activité supprimée");
        }
    }

    hidden function sportChoisi() {
        var s = rSport;
        if (s == 1) {
            return Activity.SPORT_WALKING;
        } else if (s == 2) {
            return Activity.SPORT_RUNNING;
        } else if (s == 3) {
            return Activity.SPORT_CYCLING;
        }
        return Activity.SPORT_HIKING;
    }

    // Fermeture de l'appli : on ne perd jamais une sortie en cours
    function arretTotal() {
        if (session != null) {
            if (session.isRecording()) {
                session.stop();
            }
            session.save();
            session = null;
        }
        arreterGps();
    }
}

// ---------- Outils ----------

function lirePropriete(cle, defaut) {
    var v = null;
    try {
        v = Application.Properties.getValue(cle);
    } catch (e) {
        v = null;
    }
    return (v == null) ? defaut : v;
}

function fmtDist(m) {
    if (m == null) {
        return "--";
    }
    if (m < 0) {
        m = 0;
    }
    if (m < 1000) {
        return m.toNumber().toString() + " m";
    }
    if (m < 10000) {
        return (m / 1000.0).format("%.2f") + " km";
    }
    return (m / 1000.0).format("%.1f") + " km";
}

// Allure en min/km à partir d'une vitesse en m/s
function fmtAllure(v) {
    if (v == null || v < 0.5) {
        return "--:--";
    }
    var s = (1000.0 / v).toNumber();
    if (s > 5999) {
        return "--:--";
    }
    return (s / 60).toString() + ":" + (s % 60).format("%02d");
}

function fmtDuree(ms) {
    if (ms == null) {
        return "0:00";
    }
    var s = ms / 1000;
    var h = s / 3600;
    var mn = (s % 3600) / 60;
    var sec = s % 60;
    if (h > 0) {
        return h.toString() + ":" + mn.format("%02d") + ":" + sec.format("%02d");
    }
    return mn.toString() + ":" + sec.format("%02d");
}

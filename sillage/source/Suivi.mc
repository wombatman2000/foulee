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

    var idx = -1;                 // segment du parcours où l'on se trouve
    var ecart = 0.0;
    var progression = 0.0;
    var qx = 0.0;                 // point le plus proche sur le parcours
    var qy = 0.0;
    var hors = false;
    var mauvaisSens = false;
    var arrive = false;

    var session = null;
    var message = null;
    var finMessage = 0;

    hidden var _dernierKm = 0;
    hidden var _tempsDernierKm = 0;
    hidden var _compteHors = 0;
    hidden var _compteSens = 0;
    hidden var _derniereAlerte = 0;
    hidden var _compteRecherche = 0;
    hidden var _economeActif = false;   // mode automatique : passé en GPS seul
    hidden var _bonsFix = 0;            // points GPS de bonne qualité d'affilée

    // Réglages gardés en mémoire (relus seulement quand ils changent)
    var rSeuil = 40;
    var rAlertes = true;
    var rSport = 2;
    var rOrientation = 1;
    var rFond = true;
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
        verifierKilometre();
        WatchUi.requestUpdate();
    }

    // Appelé quand un parcours (nouveau ou gardé en mémoire) est prêt
    function nouveauParcours() {
        idx = -1;
        hors = false;
        mauvaisSens = false;
        arrive = false;
        _compteHors = 0;
        _compteSens = 0;
        progression = 0.0;
        localiser();
        afficherMessage("Parcours chargé\n" + fmtDist(parcours.total));
        fond.preparer(parcours);
    }

    function relocaliser() {
        idx = -1;
        localiser();
    }

    hidden function localiser() {
        var p = parcours;
        if (!p.pret || lat == null) {
            return;
        }
        var xy = p.projeter(lat, lon);
        x = xy[0];
        y = xy[1];
        // Hors parcours : recherche sur tout le tracé une fois toutes les 3 s seulement
        var autour = idx;
        if (hors) {
            _compteRecherche = (_compteRecherche + 1) % 3;
            if (_compteRecherche == 0) {
                autour = -1;
            }
        }
        var r = p.plusProche(x, y, autour);
        if (r == null) {
            return;
        }
        idx = r[0];
        ecart = r[2];
        qx = r[3];
        qy = r[4];
        var a = p.pd[idx];
        var b = p.pd[idx + 1];
        progression = a + r[1] * (b - a);
        controler(p);
    }

    hidden function controler(p) {
        var seuil = rSeuil;
        var maintenant = System.getTimer();

        // Hors parcours (3 mesures de suite pour éviter les fausses alertes)
        if (ecart > seuil) {
            _compteHors++;
            if (_compteHors >= 3) {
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
            var dx = p.px[idx + 1] - p.px[idx];
            var dy = p.py[idx + 1] - p.py[idx];
            if (dx * dx + dy * dy > 1.0) {
                var d = cap - Math.atan2(dx, dy);
                while (d > Math.PI) { d -= 2 * Math.PI; }
                while (d < -Math.PI) { d += 2 * Math.PI; }
                if (d < 0) { d = -d; }
                if (d > 2.1) {
                    _compteSens++;
                    if (_compteSens >= 8 && !mauvaisSens) {
                        mauvaisSens = true;
                        alerter(3);
                    }
                } else if (d < 1.2) {
                    _compteSens = 0;
                    mauvaisSens = false;
                }
            }
        }

        // Arrivée
        if (!arrive && p.total - progression < 30.0 && progression > p.total * 0.5) {
            arrive = true;
            alerter(4);
        }
    }

    // 1 hors parcours, 2 retour, 3 mauvais sens, 4 arrivée
    hidden function alerter(type) {
        var textes = ["", "Hors parcours !", "De retour\nsur le parcours", "Mauvais sens ?", "Arrivée !"];
        if (type == 1 || type == 3) {
            page = 0;   // on montre la carte pour rejoindre le tracé
        }
        afficherMessage(textes[type]);
        if (!rAlertes && type != 4) {
            return;
        }
        if (Attention has :vibrate) {
            var v;
            if (type == 2) {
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
                Attention.playTone(type == 2 ? Attention.TONE_KEY : Attention.TONE_ALERT_HI);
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
                texte = texte + (duree / 60).toString() + ":" + (duree % 60).format("%02d") + " /km";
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

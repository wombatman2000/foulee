// Sillage — suivi de parcours GPX pour Garmin Venu 2S
import Toybox.Lang;
import Toybox.Application;
import Toybox.WatchUi;
import Toybox.Timer;
import Toybox.System;

class SillageApp extends Application.AppBase {
    var suivi = null;
    hidden var _timer = null;

    function initialize() {
        AppBase.initialize();
    }

    function onStart(state) {
        suivi = new Suivi();
        suivi.demarrerGps();
        suivi.parcours.demarrer();
        _timer = new Timer.Timer();
        _timer.start(method(:tic), 1000, true);
    }

    function onStop(state) {
        if (_timer != null) {
            _timer.stop();
        }
        if (suivi != null) {
            suivi.arretTotal();
        }
    }

    function getInitialView() {
        return [new VueSuivi(), new DelegueSuivi()];
    }

    // Réglages modifiés depuis Garmin Connect (version installée via le store)
    function onSettingsChanged() {
        if (suivi != null) {
            if (suivi.chargerReglages()) {
                suivi.redemarrerGps();
            }
            suivi.parcours.demarrer();
        }
        WatchUi.requestUpdate();
    }

    // Une seule mise à jour par seconde : quand le GPS envoie des points,
    // c'est lui qui déclenche le dessin ; la minuterie ne prend le relais que s'il se tait
    function tic() as Void {
        if (suivi != null) {
            suivi.surveillerGps();
        }
        if (suivi == null || System.getTimer() - suivi.dernierFix > 1500) {
            WatchUi.requestUpdate();
        }
    }
}

function getApp() {
    return Application.getApp();
}

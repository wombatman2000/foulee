// Sillage — suivi de parcours GPX pour Garmin Venu 2S
import Toybox.Lang;
import Toybox.Application;
import Toybox.WatchUi;
import Toybox.Timer;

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
            suivi.parcours.demarrer();
        }
        WatchUi.requestUpdate();
    }

    function tic() as Void {
        WatchUi.requestUpdate();
    }
}

function getApp() {
    return Application.getApp();
}

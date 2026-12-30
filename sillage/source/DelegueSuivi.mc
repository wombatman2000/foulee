// Sillage — boutons, écran tactile et menus
import Toybox.Lang;
import Toybox.WatchUi;
import Toybox.System;
import Toybox.Application;

class DelegueSuivi extends WatchUi.BehaviorDelegate {
    function initialize() {
        BehaviorDelegate.initialize();
    }

    // Bouton du haut : démarrer / mettre en pause l'enregistrement
    function onKey(evt) {
        if (evt.getKey() == WatchUi.KEY_ENTER) {
            var s = getApp().suivi;
            if (s.enregistre()) {
                s.pause();
                ouvrirMenuPause();
            } else {
                s.demarrerActivite();
            }
            WatchUi.requestUpdate();
            return true;
        }
        return false;
    }

    // Bouton du bas (ou glisser vers la droite)
    function onBack() {
        var s = getApp().suivi;
        if (s.page != 0) {
            s.page = 0;
            WatchUi.requestUpdate();
            return true;
        }
        if (s.enregistre()) {
            s.afficherMessage("Bouton du haut\npour arrêter");
            return true;
        }
        if (s.session != null) {
            ouvrirMenuPause();
            return true;
        }
        return false;   // quitte l'appli
    }

    // Glisser vers le haut ou le bas : changer de page
    function onSwipe(evt) {
        var d = evt.getDirection();
        if (d == WatchUi.SWIPE_UP || d == WatchUi.SWIPE_DOWN) {
            var s = getApp().suivi;
            s.page = (d == WatchUi.SWIPE_UP) ? (s.page + 1) % 3 : (s.page + 2) % 3;
            WatchUi.requestUpdate();
            return true;
        }
        return false;
    }

    // Toucher la carte : moitié haute = zoomer, moitié basse = dézoomer
    function onTap(evt) {
        var s = getApp().suivi;
        if (s.page == 2) {
            ouvrirMenuPrincipal();
            return true;
        }
        if (s.page == 1) {
            return true;
        }
        var c = evt.getCoordinates();
        var h = System.getDeviceSettings().screenHeight;
        if (c[1] < h / 2) {
            if (s.zoom > 0) {
                s.zoom--;
            }
        } else if (s.zoom < s.zooms.size() - 1) {
            s.zoom++;
        }
        WatchUi.requestUpdate();
        return true;
    }

    // Appui long sur l'écran ou menu : réglages rapides
    function onHold(evt) {
        ouvrirMenuPrincipal();
        return true;
    }

    function onMenu() {
        ouvrirMenuPrincipal();
        return true;
    }
}

function ouvrirMenuPause() {
    var m = new WatchUi.Menu2({:title => "Pause"});
    m.addItem(new WatchUi.MenuItem("Reprendre", null, :reprendre, null));
    m.addItem(new WatchUi.MenuItem("Enregistrer", "Envoi vers Garmin Connect", :enregistrer, null));
    m.addItem(new WatchUi.MenuItem("Supprimer", null, :supprimer, null));
    WatchUi.pushView(m, new DelegueMenuPause(), WatchUi.SLIDE_UP);
}

function ouvrirMenuPrincipal() {
    var s = getApp().suivi;
    var o = s.rOrientation;
    var m = new WatchUi.Menu2({:title => "Sillage"});
    m.addItem(new WatchUi.MenuItem("Recharger le parcours", "Depuis Internet", :recharger, null));
    m.addItem(new WatchUi.MenuItem("Allure visée", texteAllureVisee(s.rAllure), :allure, null));
    m.addItem(new WatchUi.MenuItem("Orientation", o == 1 ? "Sens de marche en haut" : "Nord en haut", :orientation, null));
    m.addItem(new WatchUi.MenuItem("Me relocaliser", "Sur tout le parcours", :relocaliser, null));
    var fc = s.rFond;
    m.addItem(new WatchUi.MenuItem("Chemins autour", fc ? "Affichés" : "Masqués", :fondCarte, null));
    WatchUi.pushView(m, new DelegueMenuPrincipal(), WatchUi.SLIDE_UP);
}

function texteAllureVisee(a) {
    return a > 0 ? (a / 60).toString() + ":" + (a % 60).format("%02d") + " /km" : "Aucune";
}

// Choix de l'allure visée : aucune, puis de 9:00 à 4:30 par quarts de minute
function ouvrirMenuAllure() {
    var actuelle = getApp().suivi.rAllure;
    var m = new WatchUi.Menu2({:title => "Allure visée"});
    m.addItem(new WatchUi.MenuItem("Aucune", null, 0, null));
    var rang = 0;
    var i = 1;
    for (var a = 540; a >= 270; a -= 15) {
        m.addItem(new WatchUi.MenuItem(texteAllureVisee(a), null, a, null));
        if (a == actuelle) {
            rang = i;
        }
        i++;
    }
    if (m has :setFocus) {
        m.setFocus(rang);
    }
    WatchUi.pushView(m, new DelegueMenuAllure(), WatchUi.SLIDE_UP);
}

class DelegueMenuAllure extends WatchUi.Menu2InputDelegate {
    function initialize() {
        Menu2InputDelegate.initialize();
    }

    function onSelect(item) {
        var s = getApp().suivi;
        Application.Properties.setValue("allureVisee", item.getId());
        s.chargerReglages();
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        s.afficherMessage("Allure visée\n" + texteAllureVisee(s.rAllure));
    }
}

class DelegueMenuPause extends WatchUi.Menu2InputDelegate {
    function initialize() {
        Menu2InputDelegate.initialize();
    }

    function onSelect(item) {
        var s = getApp().suivi;
        var id = item.getId();
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        if (id == :reprendre) {
            s.demarrerActivite();
        } else if (id == :enregistrer) {
            s.enregistrer();
        } else if (id == :supprimer) {
            WatchUi.pushView(new WatchUi.Confirmation("Supprimer l'activité ?"), new DelegueSuppression(), WatchUi.SLIDE_IMMEDIATE);
        }
        WatchUi.requestUpdate();
    }
}

class DelegueSuppression extends WatchUi.ConfirmationDelegate {
    function initialize() {
        ConfirmationDelegate.initialize();
    }

    function onResponse(reponse) {
        if (reponse == WatchUi.CONFIRM_YES) {
            getApp().suivi.supprimer();
        }
        return true;
    }
}

class DelegueMenuPrincipal extends WatchUi.Menu2InputDelegate {
    function initialize() {
        Menu2InputDelegate.initialize();
    }

    function onSelect(item) {
        var s = getApp().suivi;
        var id = item.getId();
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        if (id == :recharger) {
            s.afficherMessage("Téléchargement\ndu parcours...");
            s.parcours.demarrer();
            s.fond.recharger();
        } else if (id == :allure) {
            ouvrirMenuAllure();
        } else if (id == :orientation) {
            Application.Properties.setValue("orientation", s.rOrientation == 1 ? 0 : 1);
            s.chargerReglages();
        } else if (id == :relocaliser) {
            s.relocaliser();
        } else if (id == :fondCarte) {
            Application.Properties.setValue("fondCarte", !s.rFond);
            s.chargerReglages();
        }
        WatchUi.requestUpdate();
    }
}

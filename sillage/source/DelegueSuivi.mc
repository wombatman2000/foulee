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
    var o = lirePropriete("orientation", 1);
    var m = new WatchUi.Menu2({:title => "Sillage"});
    m.addItem(new WatchUi.MenuItem("Recharger le parcours", "Depuis Internet", :recharger, null));
    m.addItem(new WatchUi.MenuItem("Orientation", o == 1 ? "Sens de marche en haut" : "Nord en haut", :orientation, null));
    m.addItem(new WatchUi.MenuItem("Me relocaliser", "Sur tout le parcours", :relocaliser, null));
    var fc = lirePropriete("fondCarte", true) == true;
    m.addItem(new WatchUi.MenuItem("Chemins autour", fc ? "Affichés" : "Masqués", :fondCarte, null));
    WatchUi.pushView(m, new DelegueMenuPrincipal(), WatchUi.SLIDE_UP);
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
        } else if (id == :orientation) {
            var o = lirePropriete("orientation", 1);
            Application.Properties.setValue("orientation", o == 1 ? 0 : 1);
        } else if (id == :relocaliser) {
            s.relocaliser();
        } else if (id == :fondCarte) {
            var fc = lirePropriete("fondCarte", true) == true;
            Application.Properties.setValue("fondCarte", !fc);
        }
        WatchUi.requestUpdate();
    }
}

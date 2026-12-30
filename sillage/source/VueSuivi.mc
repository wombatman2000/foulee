// Sillage — affichage (page carte et page données)
import Toybox.Lang;
import Toybox.Graphics;
import Toybox.WatchUi;
import Toybox.Math;
import Toybox.System;
import Toybox.Activity;

const COULEUR_TRACE = 0x00AAFF;
const COULEUR_FAIT = 0x555555;
const COULEUR_ALERTE = 0xFF7700;
const COULEUR_DEPART = 0x33CC66;
const COULEUR_ARRIVEE = 0xFF3333;

class VueSuivi extends WatchUi.View {
    // Transformation carte -> écran
    hidden var _ox = 0.0;
    hidden var _oy = 0.0;
    hidden var _c = 1.0;
    hidden var _s = 0.0;
    hidden var _ech = 1.0;
    hidden var _cx = 0;
    hidden var _cy = 0;
    hidden var _polices = null;   // [police allure, restant, chrono, hauteur totale] calculées une fois

    function initialize() {
        View.initialize();
    }

    function onUpdate(dc) {
        var s = getApp().suivi;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        if (s.page == 0) {
            dessinerCarte(dc, s);
        } else if (s.page == 1) {
            dessinerSimple(dc, s);
        } else {
            dessinerDonnees(dc, s);
        }
        dessinerMessage(dc, s);
    }

    hidden function ecran(xm, ym) {
        var dx = xm - _ox;
        var dy = ym - _oy;
        return [(_cx + (dx * _c - dy * _s) * _ech).toNumber(), (_cy - (dx * _s + dy * _c) * _ech).toNumber()];
    }

    // ---------- Page carte ----------

    hidden function dessinerCarte(dc, s) {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var p = s.parcours;

        if (!p.pret) {
            var t = p.etat;
            if (p.progresLecture >= 0) {
                t = "Lecture du parcours\n" + p.progresLecture + " %";
            }
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, h / 2, Graphics.FONT_SMALL, t, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
            dessinerStatut(dc, s, cx);
            return;
        }

        var surPosition = s.aFix && s.lat != null;
        var capEnHaut = surPosition && s.rOrientation == 1;
        var rot = capEnHaut ? s.cap : 0.0;
        _c = Math.cos(rot);
        _s = Math.sin(rot);
        _cx = cx;
        if (surPosition) {
            _ox = s.x;
            _oy = s.y;
            _cy = capEnHaut ? h / 2 + 55 : h / 2;
            _ech = (w / 2 - 15).toFloat() / s.zooms[s.zoom];
        } else {
            // Pas encore de GPS : aperçu du parcours entier
            _ox = p.centreX;
            _oy = p.centreY;
            _cy = h / 2;
            _ech = (w / 2 - 30).toFloat() / p.rayon;
        }

        // Chemins, routes et cours d'eau autour du parcours
        if (s.fond.pret && s.fond.active()) {
            dessinerChemins(dc, s.fond, w, h);
        }

        // Tracé : déjà parcouru en gris, reste en bleu.
        // On ne calcule que les morceaux dont la boîte touche la zone visible.
        dc.setPenWidth(6);
        var n = p.nb;
        var tx = p.px;
        var ty = p.py;
        var bt = p.boites;
        var rv = (w / 2 + 60).toFloat() / _ech;
        var vx0 = _ox - rv;
        var vx1 = _ox + rv;
        var vy0 = _oy - rv;
        var vy1 = _oy + rv;
        var couleur = -1;
        var nbBoites = bt.size() / 4;
        var fait = surPosition ? s.idx : -1;
        for (var k = 0; k < nbBoites; k++) {
            var b = k * 4;
            if (bt[b] > vx1 || bt[b + 1] < vx0 || bt[b + 2] > vy1 || bt[b + 3] < vy0) {
                continue;
            }
            var i0 = k * BLOC_DESSIN;
            var i1 = i0 + BLOC_DESSIN;
            if (i1 > n - 1) {
                i1 = n - 1;
            }
            var dx = tx[i0] - _ox;
            var dy = ty[i0] - _oy;
            var x0 = (_cx + (dx * _c - dy * _s) * _ech).toNumber();
            var y0 = (_cy - (dx * _s + dy * _c) * _ech).toNumber();
            for (var i = i0 + 1; i <= i1; i++) {
                dx = tx[i] - _ox;
                dy = ty[i] - _oy;
                var sx = (_cx + (dx * _c - dy * _s) * _ech).toNumber();
                var sy = (_cy - (dx * _s + dy * _c) * _ech).toNumber();
                if (!((x0 < -20 && sx < -20) || (x0 > w + 20 && sx > w + 20) ||
                      (y0 < -20 && sy < -20) || (y0 > h + 20 && sy > h + 20))) {
                    var cl = (i <= fait) ? COULEUR_FAIT : COULEUR_TRACE;
                    if (cl != couleur) {
                        dc.setColor(cl, Graphics.COLOR_TRANSPARENT);
                        couleur = cl;
                    }
                    dc.drawLine(x0, y0, sx, sy);
                }
                x0 = sx;
                y0 = sy;
            }
        }

        // Arrivée puis départ
        var e = ecran(tx[n - 1], ty[n - 1]);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(e[0], e[1], 10);
        dc.setColor(COULEUR_ARRIVEE, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(e[0], e[1], 6);
        e = ecran(tx[0], ty[0]);
        dc.setColor(COULEUR_DEPART, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(e[0], e[1], 7);

        // Chemin pour rejoindre le parcours
        if (surPosition && (s.hors || !s.rejoint)) {
            var q = ecran(s.qx, s.qy);
            dc.setPenWidth(3);
            dc.setColor(COULEUR_ALERTE, Graphics.COLOR_TRANSPARENT);
            dc.drawLine(_cx, _cy, q[0], q[1]);
            dc.fillCircle(q[0], q[1], 6);
        }

        // Position
        if (surPosition) {
            fleche(dc, _cx, _cy, capEnHaut ? 0.0 : s.cap);
        }

        // Nord quand la carte tourne
        if (capEnHaut) {
            var nx = (cx - _s * 150).toNumber();
            var ny = (h / 2 - _c * 150).toNumber();
            dc.setColor(COULEUR_ARRIVEE, Graphics.COLOR_BLACK);
            dc.drawText(nx, ny, Graphics.FONT_XTINY, "N", Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        }

        // Haut : distance restante
        dessinerStatut(dc, s, cx);
        var restant = surPosition ? p.total - s.progression : p.total;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.drawText(cx, 32, Graphics.FONT_MEDIUM, fmtDist(restant), Graphics.TEXT_JUSTIFY_CENTER);
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_BLACK);
        dc.drawText(cx, 76, Graphics.FONT_XTINY, surPosition ? "restants" : "longueur du parcours", Graphics.TEXT_JUSTIFY_CENTER);

        // Bas : alerte ou vitesse + chrono
        var yb = h - 100;
        if (!s.aFix) {
            dc.setColor(Graphics.COLOR_YELLOW, Graphics.COLOR_BLACK);
            dc.drawText(cx, yb, Graphics.FONT_SMALL, "Recherche GPS...", Graphics.TEXT_JUSTIFY_CENTER);
        } else if (!s.rejoint) {
            dc.setColor(Graphics.COLOR_BLACK, COULEUR_TRACE);
            dc.drawText(cx, yb, Graphics.FONT_SMALL, " Parcours à " + fmtDist(s.ecart) + " ", Graphics.TEXT_JUSTIFY_CENTER);
        } else if (s.arrive) {
            dc.setColor(Graphics.COLOR_BLACK, COULEUR_DEPART);
            dc.drawText(cx, yb, Graphics.FONT_SMALL, " Parcours terminé ", Graphics.TEXT_JUSTIFY_CENTER);
        } else if (s.hors) {
            dc.setColor(Graphics.COLOR_WHITE, COULEUR_ALERTE);
            dc.drawText(cx, yb, Graphics.FONT_SMALL, " Hors parcours " + fmtDist(s.ecart) + " ", Graphics.TEXT_JUSTIFY_CENTER);
        } else if (s.mauvaisSens) {
            dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_YELLOW);
            dc.drawText(cx, yb, Graphics.FONT_SMALL, " Mauvais sens ? ", Graphics.TEXT_JUSTIFY_CENTER);
        } else {
            var info = s.texteVitesse(s.vitesseLissee);
            if (s.session != null) {
                var ai = Activity.getActivityInfo();
                info = info + "   " + fmtDuree(ai != null ? ai.timerTime : null);
            }
            dc.setColor(couleurAllure(s), Graphics.COLOR_BLACK);
            dc.drawText(cx, yb, Graphics.FONT_SMALL, info, Graphics.TEXT_JUSTIFY_CENTER);
        }
        if (s.fond.etat.length() > 0) {
            dc.setColor(Graphics.COLOR_YELLOW, Graphics.COLOR_BLACK);
            dc.drawText(cx, h - 58, Graphics.FONT_XTINY, s.fond.etat, Graphics.TEXT_JUSTIFY_CENTER);
        } else if (surPosition) {
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_BLACK);
            dc.drawText(cx, h - 58, Graphics.FONT_XTINY, "rayon " + fmtDist(s.zooms[s.zoom]), Graphics.TEXT_JUSTIFY_CENTER);
        }
    }

    hidden function fleche(dc, x, y, a) {
        // contour noir pour rester visible sur la carte, puis flèche blanche
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon(pointsFleche(x, y, a, 1.35));
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon(pointsFleche(x, y, a, 1.0));
    }

    hidden function pointsFleche(x, y, a, k) {
        var pts = [[0, -18], [12, 13], [0, 6], [-12, 13]];
        var c = Math.cos(a);
        var sn = Math.sin(a);
        var poly = [];
        for (var i = 0; i < pts.size(); i++) {
            var u = pts[i][0] * k;
            var v = pts[i][1] * k;
            poly.add([(x + u * c - v * sn).toNumber(), (y + u * sn + v * c).toNumber()]);
        }
        return poly;
    }

    // Lignes du fond : on saute celles dont la boîte est hors de l'écran
    hidden function dessinerChemins(dc, f, w, h) {
        var couleurs = [0x1F5F8B, 0x9A9A9A, 0x6E6E6E];
        var epaisseurs = [3, 4, 2];
        var rayonEcran = (w * 0.75) / _ech;   // en mètres
        var tx = f.fx;
        var ty = f.fy;
        var nl = f.ldeb.size();
        var typeCourant = -1;
        for (var l = 0; l < nl; l++) {
            var b = l * 4;
            var cxl = (f.lbox[b] + f.lbox[b + 1]) / 2.0 - _ox;
            var cyl = (f.lbox[b + 2] + f.lbox[b + 3]) / 2.0 - _oy;
            var demi = ((f.lbox[b + 1] - f.lbox[b]) + (f.lbox[b + 3] - f.lbox[b + 2])) / 2.0;
            var lim = rayonEcran + demi;
            if (cxl > lim || cxl < -lim || cyl > lim || cyl < -lim) {
                continue;
            }
            var t = f.ltype[l];
            if (t != typeCourant) {
                dc.setColor(couleurs[t], Graphics.COLOR_TRANSPARENT);
                dc.setPenWidth(epaisseurs[t]);
                typeCourant = t;
            }
            var d = f.ldeb[l];
            var n = f.lnb[l];
            var x0 = 0;
            var y0 = 0;
            for (var i = 0; i < n; i++) {
                var dx = tx[d + i] - _ox;
                var dy = ty[d + i] - _oy;
                var sx = (_cx + (dx * _c - dy * _s) * _ech).toNumber();
                var sy = (_cy - (dx * _s + dy * _c) * _ech).toNumber();
                if (i > 0) {
                    dc.drawLine(x0, y0, sx, sy);
                }
                x0 = sx;
                y0 = sy;
            }
        }
    }

    // Petit bandeau tout en haut : enregistrement et qualité GPS
    hidden function dessinerStatut(dc, s, cx) {
        if (s.session != null) {
            dc.setColor(s.enregistre() ? Graphics.COLOR_RED : Graphics.COLOR_YELLOW, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(cx - 34, 18, 6);
        }
        var cg = Graphics.COLOR_RED;
        if (s.qualite >= 4) {
            cg = Graphics.COLOR_GREEN;
        } else if (s.qualite == 3) {
            cg = Graphics.COLOR_YELLOW;
        } else if (s.qualite == 2) {
            cg = COULEUR_ALERTE;
        }
        dc.setColor(cg, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx + 10, 4, Graphics.FONT_XTINY, "GPS", Graphics.TEXT_JUSTIFY_CENTER);
    }

    // ---------- Page grands chiffres ----------

    hidden function dessinerSimple(dc, s) {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var p = s.parcours;
        var ai = Activity.getActivityInfo();
        dessinerStatut(dc, s, cx);

        // Allure (ou vitesse à vélo)
        var valeur;
        var unite;
        if (s.enAllure()) {
            valeur = s.aFix ? fmtAllure(s.vitesseLissee) : "--:--";
            unite = "/km";
        } else {
            valeur = s.aFix ? (s.vitesseLissee * 3.6).format("%.1f") : "--";
            unite = "km/h";
        }
        // Tailles adaptées à l'écran (calculées une seule fois)
        if (_polices == null) {
            var pA = Graphics.FONT_NUMBER_HOT;
            var pB = Graphics.FONT_NUMBER_MEDIUM;
            var pC = Graphics.FONT_NUMBER_MILD;
            var ht = dc.getFontHeight(Graphics.FONT_XTINY);
            var tot = 3 * ht + dc.getFontHeight(pA) + dc.getFontHeight(pB) + dc.getFontHeight(pC);
            if (tot > h - 40) {
                pA = Graphics.FONT_NUMBER_MEDIUM;
                pB = Graphics.FONT_NUMBER_MILD;
                tot = 3 * ht + dc.getFontHeight(pA) + 2 * dc.getFontHeight(pB);
            }
            _polices = [pA, pB, pC, tot];
        }
        var fA = _polices[0];
        var fB = _polices[1];
        var fC = _polices[2];
        var y = (h - _polices[3]) / 2 + 6;
        y = grandChiffre(dc, cx, y, titreAllure(s), valeur, unite, fA, couleurAllure(s));
        dc.setColor(0x333333, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        dc.drawLine(50, y - 2, w - 50, y - 2);

        // Distance restante
        var m = null;
        if (p.pret) {
            m = (s.aFix && s.lat != null) ? p.total - s.progression : p.total;
            if (m < 0) {
                m = 0;
            }
        }
        var dv = "--";
        var du = "";
        if (m != null) {
            if (m < 1000) {
                dv = m.toNumber().toString();
                du = "m";
            } else {
                dv = (m / 1000.0).format(m < 10000 ? "%.2f" : "%.1f");
                du = "km";
            }
        }
        y = grandChiffre(dc, cx, y, "RESTANT", dv, du, fB, Graphics.COLOR_WHITE);
        dc.setColor(0x333333, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(50, y - 2, w - 50, y - 2);

        // Chrono
        var chrono = (ai != null && s.session != null) ? fmtDuree(ai.timerTime) : "0:00";
        grandChiffre(dc, cx, y, "CHRONO", chrono, "", fC, Graphics.COLOR_WHITE);
    }

    // Allure visée : vert = dedans, orange = trop vite, blanc = plus tranquille (ou pas d'allure visée)
    hidden function couleurAllure(s) {
        var e = s.etatAllure();
        if (e == null || e > 0) {
            return Graphics.COLOR_WHITE;
        }
        return e < 0 ? COULEUR_ALERTE : COULEUR_DEPART;
    }

    hidden function titreAllure(s) {
        if (!s.enAllure()) {
            return "VITESSE";
        }
        if (!s.viseAllure()) {
            return "ALLURE";
        }
        if (s.coteRaide()) {
            return "CÔTE : MARCHE";
        }
        var c = ((s.cible + 2.5) / 5).toNumber() * 5;   // arrondie à 5 secondes
        var visee = (c / 60).toString() + ":" + (c % 60).format("%02d");
        // titre court : l'écran est rond et étroit à cette hauteur
        return (s.etatAllure() == -1 ? "RALENTIS " : "VISE ") + visee;
    }

    // Petit titre, grand nombre et son unité à droite
    hidden function grandChiffre(dc, cx, y, titre, valeur, unite, police, couleur) {
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, y, Graphics.FONT_XTINY, titre, Graphics.TEXT_JUSTIFY_CENTER);
        dc.setColor(couleur, Graphics.COLOR_TRANSPARENT);
        var yv = y + dc.getFontHeight(Graphics.FONT_XTINY) - 4;
        dc.drawText(cx, yv, police, valeur, Graphics.TEXT_JUSTIFY_CENTER);
        if (unite.length() > 0) {
            var lv = dc.getTextWidthInPixels(valeur, police);
            var hv = dc.getFontHeight(police);
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx + lv / 2 + 4, yv + hv - dc.getFontHeight(Graphics.FONT_XTINY) - 6, Graphics.FONT_XTINY, unite, Graphics.TEXT_JUSTIFY_LEFT);
        }
        return yv + dc.getFontHeight(police);
    }

    // ---------- Page données ----------

    hidden function dessinerDonnees(dc, s) {
        var w = dc.getWidth();
        var cx = w / 2;
        var p = s.parcours;
        var ai = Activity.getActivityInfo();

        var restant = null;
        if (p.pret) {
            restant = s.aFix ? p.total - s.progression : p.total;
        }
        dessinerStatut(dc, s, cx);
        caseDonnee(dc, cx, 30, "Restant", fmtDist(restant), Graphics.FONT_LARGE);

        caseDonnee(dc, cx - 78, 112, "Parcouru", p.pret && s.aFix ? fmtDist(s.progression) : "--", Graphics.FONT_MEDIUM);
        caseDonnee(dc, cx + 78, 112, "Écart", p.pret && s.aFix ? fmtDist(s.ecart) : "--", Graphics.FONT_MEDIUM);

        var moy = s.allureMoyenne();
        caseDonnee(dc, cx - 78, 186, s.enAllure() ? "Allure" : "Vitesse", s.aFix ? s.texteVitesse(s.vitesseLissee) : "--", Graphics.FONT_MEDIUM);
        caseDonnee(dc, cx + 78, 186, s.enAllure() ? "Allure moy." : "Vit. moy.", (moy != null && s.session != null) ? s.texteVitesse(moy) : "--", Graphics.FONT_MEDIUM);

        var chrono = (ai != null && s.session != null) ? fmtDuree(ai.timerTime) : "--";
        var dist = (ai != null && s.session != null && ai.elapsedDistance != null) ? fmtDist(ai.elapsedDistance) : "--";
        caseDonnee(dc, cx - 62, 258, "Chrono", chrono, Graphics.FONT_SMALL);
        caseDonnee(dc, cx + 62, 258, "Distance", dist, Graphics.FONT_SMALL);
    }

    hidden function caseDonnee(dc, x, y, titre, valeur, police) {
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, y, Graphics.FONT_XTINY, titre, Graphics.TEXT_JUSTIFY_CENTER);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, y + 24, police, valeur, Graphics.TEXT_JUSTIFY_CENTER);
    }

    // ---------- Message temporaire ----------

    hidden function dessinerMessage(dc, s) {
        if (s.message == null || System.getTimer() > s.finMessage) {
            return;
        }
        var w = dc.getWidth();
        var h = dc.getHeight();
        dc.setColor(0x222222, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(30, h / 2 - 45, w - 60, 90, 14);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2, h / 2, Graphics.FONT_SMALL, s.message, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }
}

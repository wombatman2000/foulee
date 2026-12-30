/* Foulée — générateur de boucles (course à pied et VTT)
   Calcul des chemins : BRouter (données OpenStreetMap), avec le profil boucle.brf. */
(function (root) {
'use strict';

/* ---------- géométrie (points [lat, lng, altitude?]) ---------- */
const RT = 6371008.8, rad = d => d * Math.PI / 180;
function hav(a, b) {
  const s = Math.sin(rad(b[0] - a[0]) / 2) ** 2 + Math.cos(rad(a[0])) * Math.cos(rad(b[0])) * Math.sin(rad(b[1] - a[1]) / 2) ** 2;
  return 2 * RT * Math.asin(Math.min(1, Math.sqrt(s)));
}
const longueur = pts => { let d = 0; for (let i = 1; i < pts.length; i++) d += hav(pts[i - 1], pts[i]); return d; };
function vers(p, cap, m) { // point à m mètres de p dans la direction cap (0 = nord)
  const d = m / RT, b = rad(cap), la = rad(p[0]), lo = rad(p[1]);
  const la2 = Math.asin(Math.sin(la) * Math.cos(d) + Math.cos(la) * Math.sin(d) * Math.cos(b));
  const lo2 = lo + Math.atan2(Math.sin(b) * Math.sin(d) * Math.cos(la), Math.cos(d) - Math.sin(la) * Math.sin(la2));
  return [la2 * 180 / Math.PI, lo2 * 180 / Math.PI];
}
function cap(a, b) {
  const dl = rad(b[1] - a[1]), la1 = rad(a[0]), la2 = rad(b[0]);
  return (Math.atan2(Math.sin(dl) * Math.cos(la2), Math.cos(la1) * Math.sin(la2) - Math.sin(la1) * Math.cos(la2) * Math.cos(dl)) * 180 / Math.PI + 360) % 360;
}
const plan = pts => { const la0 = rad(pts[0][0]), c = Math.cos(la0); return p => [rad(p[1] - pts[0][1]) * c * RT, rad(p[0] - pts[0][0]) * RT]; };
function hasard(graine) { // tirage reproductible
  let s = (graine >>> 0) || 1;
  return () => { s ^= s << 13; s >>>= 0; s ^= s >>> 17; s ^= s << 5; s >>>= 0; return s / 4294967296; };
}
// Coupe la trace à d mètres du départ
function couper(pts, d) {
  const out = [pts[0]]; let t = 0;
  for (let i = 1; i < pts.length; i++) {
    const l = hav(pts[i - 1], pts[i]);
    if (t + l >= d) {
      const k = l ? (d - t) / l : 0, a = pts[i - 1], b = pts[i];
      out.push([a[0] + (b[0] - a[0]) * k, a[1] + (b[1] - a[1]) * k, a[2] != null && b[2] != null ? a[2] + (b[2] - a[2]) * k : null]);
      return out;
    }
    t += l; out.push(pts[i]);
  }
  return out;
}
// Montée cumulée, avec un seuil de 5 m contre le bruit
function montee(pts) {
  let up = 0, ref = null;
  for (const p of pts) {
    if (p[2] == null || isNaN(p[2])) continue;
    if (ref === null) ref = p[2];
    else if (p[2] > ref + 5) { up += p[2] - ref; ref = p[2]; }
    else if (p[2] < ref - 5) ref = p[2];
  }
  return up;
}
// Douglas-Peucker : garde la forme à tol mètres près, et le relief à la moitié de tol
function alleger(pts, tol) {
  const xy = pts.map(plan(pts)), garde = new Uint8Array(pts.length), pile = [[0, pts.length - 1]];
  garde[0] = garde[pts.length - 1] = 1;
  while (pile.length) {
    const [a, b] = pile.pop(), dx = xy[b][0] - xy[a][0], dy = xy[b][1] - xy[a][1], l2 = dx * dx + dy * dy;
    let max = 0, im = -1;
    for (let i = a + 1; i < b; i++) {
      const px = xy[i][0] - xy[a][0], py = xy[i][1] - xy[a][1], t = l2 ? Math.max(0, Math.min(1, (px * dx + py * dy) / l2)) : 0;
      const ici = pts[i][2], att = pts[a][2] + (pts[b][2] - pts[a][2]) * t;
      const d = Math.max(Math.hypot(px - t * dx, py - t * dy), ici != null && isFinite(att) ? Math.abs(ici - att) * 2 : 0);
      if (d > max) { max = d; im = i; }
    }
    if (max > tol) { garde[im] = 1; pile.push([a, im], [im, b]); }
  }
  return pts.filter((_, i) => garde[i]);
}
// Part de la trace parcourue deux fois (les 250 m autour du départ ne comptent pas)
function redite(pts) {
  const xy = pts.map(plan(pts)), ech = [], PAS = 15, PRES = 13;
  let s = 0;
  for (let i = 1; i < xy.length; i++) {
    const l = Math.hypot(xy[i][0] - xy[i - 1][0], xy[i][1] - xy[i - 1][1]), n = Math.max(1, Math.round(l / PAS));
    for (let k = 0; k < n; k++) ech.push([xy[i - 1][0] + (xy[i][0] - xy[i - 1][0]) * k / n, xy[i - 1][1] + (xy[i][1] - xy[i - 1][1]) * k / n, s + l * k / n]);
    s += l;
  }
  const grille = new Map(), cle = (x, y) => Math.floor(x / PRES) + '_' + Math.floor(y / PRES);
  ech.forEach(e => { const k = cle(e[0], e[1]); if (!grille.has(k)) grille.set(k, []); grille.get(k).push(e); });
  const bord = Math.min(250, s * .12); let vus = 0, double = 0;
  for (const e of ech) {
    if (e[2] < bord || e[2] > s - bord) continue;
    vus++; let ok = false;
    for (let a = -1; a <= 1 && !ok; a++) for (let b = -1; b <= 1 && !ok; b++)
      for (const f of grille.get(cle(e[0] + a * PRES, e[1] + b * PRES)) || [])
        if (Math.abs(f[2] - e[2]) > 90 && Math.hypot(f[0] - e[0], f[1] - e[1]) < PRES) { ok = true; break; }
    if (ok) double++;
  }
  return vus ? double / vus : 0;
}

/* ---------- trace compacte pour l'enregistrement ---------- */
function coder(pts) {
  let out = ''; const prec = [0, 0, 0];
  const mettre = v => { v = v < 0 ? ~(v << 1) : v << 1; while (v >= 32) { out += String.fromCharCode((32 | (v & 31)) + 63); v >>= 5; } out += String.fromCharCode(v + 63); };
  for (const p of pts) [Math.round(p[0] * 1e5), Math.round(p[1] * 1e5), Math.round(p[2] || 0)].forEach((v, i) => { mettre(v - prec[i]); prec[i] = v; });
  return out;
}
function decoder(txt) {
  const out = [], prec = [0, 0, 0]; let i = 0;
  while (i < txt.length) {
    for (let k = 0; k < 3; k++) {
      let v = 0, dec = 0, c;
      do { c = txt.charCodeAt(i++) - 63; v |= (c & 31) << dec; dec += 5; } while (c >= 32);
      prec[k] += v & 1 ? ~(v >> 1) : v >> 1;
    }
    out.push([prec[0] / 1e5, prec[1] / 1e5, prec[2]]);
  }
  return out;
}
const xml = s => String(s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
function gpx(nom, pts) {
  return `<?xml version="1.0" encoding="UTF-8"?>\n<gpx version="1.1" creator="Foulee" xmlns="http://www.topografix.com/GPX/1/1">\n<trk><name>${xml(nom)}</name><trkseg>\n` +
    pts.map(p => `<trkpt lat="${p[0].toFixed(6)}" lon="${p[1].toFixed(6)}">${p[2] != null ? `<ele>${Number(p[2]).toFixed(1)}</ele>` : ''}</trkpt>`).join('\n') + '\n</trkseg></trk></gpx>';
}

/* ---------- lecture de la réponse BRouter ---------- */
const CHEMIN = /^(track|path|footway|cycleway|bridleway|pedestrian|steps)$/, AXE = /^(primary|secondary|tertiary|trunk)(_link)?$/;
const DUR = /^(asphalt|paved|concrete|paving_stones|cobblestone|sett|metal)$/;
function lire(json) {
  const f = json?.features?.[0]; if (!f) throw new Error('VIDE');
  const pts = f.geometry.coordinates.map(c => [c[1], c[0], c.length > 2 ? c[2] : null]);
  const pr = f.properties || {}, msg = pr.messages || [], iD = (msg[0] || []).indexOf('Distance'), iT = (msg[0] || []).indexOf('WayTags');
  let tot = 0, chemins = 0, axes = 0, mous = 0;
  for (let i = 1; i < msg.length; i++) {
    const d = parseFloat(msg[i][iD]) || 0, t = {};
    String(msg[i][iT] || '').split(/\s+/).forEach(kv => { const k = kv.indexOf('='); if (k > 0) t[kv.slice(0, k)] = kv.slice(k + 1); });
    tot += d;
    const dur = t.surface ? DUR.test(t.surface) : t.tracktype === 'grade1' || !/^(track|path|bridleway)$/.test(t.highway || '');
    if (CHEMIN.test(t.highway || '') || !dur) chemins += d;
    if (!dur) mous += d;
    if (AXE.test(t.highway || '')) axes += d;
  }
  tot = tot || 1;
  return { pts, long: longueur(pts), dplus: parseFloat(pr['filtered ascend']), chemins: chemins / tot, mous: mous / tot, axes: axes / tot };
}

/* ---------- recherche ---------- */
// Points de passage : le départ est sur un cercle décalé vers la direction voulue
function passages(depart, direction, rayon, sens, n, rnd) {
  const centre = vers(depart, direction, rayon), out = [depart.slice(0, 2)];
  for (let i = 1; i < n; i++) out.push(vers(centre, direction + 180 + sens * (360 / n) * i + (rnd() - .5) * 70 / n, rayon * (.88 + rnd() * .24)));
  out.push(depart.slice(0, 2));
  return out;
}
const borne = (v, a, b) => Math.max(a, Math.min(b, v));
/* o : depart, km, vtt, terrain, forme ('boucle'|'ar'), direction (degrés ou null), graine, detour,
       route(points) -> réponse BRouter, stop() -> bool, etape(texte) */
async function chercher(o) {
  const cible = o.km * 1000, ar = o.forme === 'ar', rnd = hasard(o.graine), n = cible < 15000 ? 4 : cible < 40000 ? 5 : 6;
  const detour = o.detour || 1.3, base = o.direction == null ? rnd() * 360 : o.direction;
  const ecart = o.direction == null ? 120 : 28;
  const rayon = m => ar ? cible / 2 / detour * 1.1 : cible / (2 * m * Math.sin(Math.PI / m) * detour);
  // trois essais à la fois ; sur les petites boucles, l'un d'eux est un simple triangle, plus facile à refermer
  const piste = i => { const m = !ar && cible < 12000 && i === 1 ? 3 : n; return { dir: base + (i - 1) * ecart + (rnd() - .5) * 20, sens: rnd() < .5 ? 1 : -1, n: m, r: rayon(m) }; };
  let pistes = [0, 1, 2].map(piste);
  let best = null, erreur = null, appris = null;
  const essai = async p => {
    const pp = ar ? [o.depart.slice(0, 2), vers(o.depart, p.dir, p.r)] : passages(o.depart, p.dir, p.r, p.sens, p.n, rnd);
    const t = lire(await o.route(pp));
    if (ar) {
      t.vrai = t.long;
      if (t.long > cible / 2) t.pts = couper(t.pts, cible / 2);
      const retour = t.pts.slice().reverse();
      t.dplus = montee(t.pts) + montee(retour);
      t.pts = t.pts.concat(retour.slice(1)); t.long = longueur(t.pts); t.redite = 0;
    } else { t.vrai = t.long; t.redite = redite(t.pts); }
    if (!(t.dplus >= 0)) t.dplus = montee(t.pts);
    t.err = Math.abs(t.long - cible) / cible;
    const fuit = o.terrain === 1 ? 1 - t.chemins : o.terrain === 2 ? t.mous : 0;
    t.note = 4 * t.err + 1.3 * t.redite + 1.6 * t.axes + .6 * fuit;
    t.bon = t.err <= (cible <= 3000 ? .12 : .08) && t.redite <= .15 && t.axes <= .15 && fuit <= .6;
    let vol = 0; for (let i = 1; i < pp.length; i++) vol += hav(pp[i - 1], pp[i]);
    t.detour = borne(t.vrai / (vol || 1), 1.05, 2.5);
    return t;
  };
  for (let tour = 0; tour < 4; tour++) {
    if (tour === 3 && best && best.err <= .15 && best.redite <= .3) break;
    if (o.stop?.()) throw new Error('STOP');
    o.etape?.(tour ? 'J’ajuste la distance' : 'Je cherche des chemins');
    const res = await Promise.all(pistes.map(p => essai(p).catch(e => ({ e }))));
    if (o.stop?.()) throw new Error('STOP');
    res.forEach(t => {
      if (t.e) { erreur = t.e; return; }
      if (t.long > 300 && (!best || t.note < best.note)) best = t;
      appris = appris ? (appris + t.detour) / 2 : t.detour;
    });
    if (best?.bon) break;
    // plus rien ne répond : inutile d'insister
    if (res.every(t => t.e && !/not mapped|position|island|no track|not found|VIDE/i.test(t.e.message))) break;
    const tourne = () => o.direction == null ? 35 + rnd() * 50 : (rnd() - .5) * 60;
    pistes = pistes.map((p, i) => {
      const t = res[i];
      if (t.e) return { ...p, dir: p.dir + tourne(), r: p.r * .85 };
      if (t.long < 300) return { ...p, dir: p.dir + tourne(), r: p.r * 1.35 };
      const k = ar ? borne(cible / 2 / t.vrai * 1.1, .6, 1.8) : borne(cible / t.long, .55, 1.8);
      if (t.redite > .35 || (tour && t !== best)) return { ...p, dir: p.dir + tourne(), sens: -p.sens, r: p.r * Math.sqrt(k) };
      return { ...p, r: p.r * k };
    });
  }
  if (!best) throw erreur || new Error('VIDE');
  best.appris = appris; best.forme = ar ? 'ar' : 'boucle';
  return best;
}
// Une boucle, ou un aller-retour à la bonne distance quand aucune vraie boucle n'existe ici
async function creer(o) {
  if (o.forme === 'ar') return chercher(o);
  let b = null, e = null;
  try { b = await chercher(o); } catch (x) { if (x.message === 'STOP' || /RESEAU|LENT/.test(x.message)) throw x; e = x; }
  if (b && b.err <= .3 && b.redite <= .6) return b;
  try {
    const a = await chercher({ ...o, forme: 'ar', detour: undefined });
    return b && a.err >= b.err ? b : { ...a, repli: true, appris: b?.appris };
  } catch (x) { if (x.message === 'STOP') throw x; if (b) return b; throw e || x; }
}

const api = { hav, vers, cap, longueur, couper, montee, alleger, redite, coder, decoder, gpx, lire, passages, chercher, creer, hasard };
if (typeof module !== 'undefined' && module.exports) { module.exports = api; return; }

/* ---------- accès au calculateur ---------- */
const SERVEUR = 'https://brouter.de/brouter', V = document.currentScript?.src.split('?')[1] || '';
let texteProfil = null; const profils = {};
let enCours = new Set();
function aller(url, opt, ms) {
  const c = new AbortController(), t = setTimeout(() => c.abort(), ms); enCours.add(c);
  return fetch(url, { ...opt, signal: c.signal }).catch(e => { throw new Error(e.name === 'AbortError' ? 'LENT' : 'RESEAU'); })
    .finally(() => { clearTimeout(t); enCours.delete(c); });
}
async function profil(vtt, terrain) {
  const k = `${vtt}|${terrain}`;
  if (!profils[k]) profils[k] = (async () => {
    if (!texteProfil) { const r = await fetch('boucle.brf' + (V ? '?' + V : '')); if (!r.ok) throw new Error('RESEAU'); texteProfil = await r.text(); }
    const corps = texteProfil.replace(/(assign vtt\s*=\s*)\w+/, `$1${vtt}`).replace(/(assign terrain\s*=\s*)\d/, `$1${terrain}`);
    const j = await (await aller(SERVEUR + '/profile', { method: 'POST', headers: { 'Content-Type': 'text/plain' }, body: corps }, 20000)).json();
    if (j.error || !j.profileid) throw new Error('PROFIL');
    return j.profileid;
  })().catch(e => { delete profils[k]; if (e.message === 'RESEAU' || e.message === 'LENT') throw e; return vtt ? 'trekking' : 'hiking-mountain'; });
  return profils[k];
}
async function itineraire(points, vtt, terrain, encore) {
  const id = await profil(vtt, terrain);
  const r = await aller(`${SERVEUR}?lonlats=${points.map(p => p[1].toFixed(6) + ',' + p[0].toFixed(6)).join('|')}&profile=${encodeURIComponent(id)}&alternativeidx=0&format=geojson`, {}, 45000);
  const txt = await r.text();
  if (r.ok) { try { return JSON.parse(txt); } catch (e) {} }
  if (!encore && /profile/i.test(txt)) { delete profils[`${vtt}|${terrain}`]; return itineraire(points, vtt, terrain, true); } // le serveur a oublié le profil
  throw new Error(txt.trim().slice(0, 200) || 'Erreur ' + r.status);
}
const enClair = e => {
  const m = String(e?.message || e);
  if (m === 'RESEAU') return 'Pas de connexion au calculateur d’itinéraires. Vérifie ton réseau et réessaie.';
  if (m === 'LENT' || /timeout|killed|too many/i.test(m)) return 'Le calculateur est surchargé. Réessaie dans une minute.';
  if (/not mapped|position|island|no track|not found|VIDE/i.test(m)) return 'Aucun chemin praticable trouvé ici. Déplace le départ sur la carte ou change la distance.';
  return 'Le calcul a échoué. Réessaie dans une minute.';
};

/* ---------- carte (Leaflet, chargé à la demande) ---------- */
let leaflet = null;
function chargerCarte() {
  return leaflet ||= new Promise((ok, ko) => {
    const css = document.createElement('link'); css.rel = 'stylesheet'; css.href = 'leaflet/leaflet.css'; document.head.appendChild(css);
    const js = document.createElement('script'); js.src = 'leaflet/leaflet.js'; js.onload = () => ok(root.L); js.onerror = () => { leaflet = null; ko(new Error('RESEAU')); };
    document.head.appendChild(js);
  });
}
const enFrance = p => p[0] > 41.2 && p[0] < 51.2 && p[1] > -5.3 && p[1] < 9.7;
const FONDS = {
  ign: ['https://data.geopf.fr/wmts?SERVICE=WMTS&REQUEST=GetTile&VERSION=1.0.0&LAYER=GEOGRAPHICALGRIDSYSTEMS.PLANIGNV2&STYLE=normal&TILEMATRIXSET=PM&FORMAT=image/png&TILEMATRIX={z}&TILEROW={y}&TILECOL={x}', '© IGN · © OpenStreetMap'],
  osm: ['https://tile.openstreetmap.org/{z}/{x}/{y}.png', '© OpenStreetMap'],
};

/* ---------- réglages retenus ---------- */
const LS = 'foulee-boucle';
const R = Object.assign({ sport: 'course', forme: 'boucle', mesure: 'min', course: { km: 5, min: 30 }, vtt: { km: 15, min: 60 }, allure: { course: null, vtt: null }, terrain: 1, dir: '', detour: {}, depart: null, habituel: null, derniere: null },
  (() => { try { return JSON.parse(localStorage.getItem(LS) || '{}'); } catch (e) { return {}; } })());
const garder = () => { try { localStorage.setItem(LS, JSON.stringify(R)); } catch (e) {} };
const DIRS = { '': 'N’importe', N: 'Nord', NE: 'Nord-est', E: 'Est', SE: 'Sud-est', S: 'Sud', SO: 'Sud-ouest', O: 'Ouest', NO: 'Nord-ouest' };
const DEG = { N: 0, NE: 45, E: 90, SE: 135, S: 180, SO: 225, O: 270, NO: 315 };
const LIM_ALLURE = { course: [210, 720], vtt: [90, 480] }, PAS_ALLURE = 5; // secondes par km
const LIM = { course: { km: [1, 30, .5], min: [10, 180, 5] }, vtt: { km: [3, 80, 1], min: [20, 300, 5] } };

const mediane = l => { l = l.slice().sort((a, b) => a - b); return l[Math.floor(l.length / 2)]; };
// Allure en s/km : celle que tu as choisie, sinon une estimation
const allure = (A, sport) => R.allure[sport] ? { s: R.allure[sport], d: 'choisie par toi', choisie: true } : estimer(A, sport);
// Tes dernières sorties si possible, sinon une valeur par défaut
function estimer(A, sport) {
  const recents = (l, f) => l.filter(f).sort((a, b) => b.date.localeCompare(a.date)).slice(0, 5);
  const depuis = A.F.addDays(A.F.iso(new Date()), -90);
  if (sport === 'vtt') {
    const l = recents(A.S.others || [], o => ['MountainBikeRide', 'GravelRide'].includes(o.sport) && o.dist > 3000 && o.dur > 600 && o.date >= depuis).map(o => o.dur / (o.dist / 1000));
    return l.length ? { s: mediane(l), d: 'd’après tes dernières sorties VTT' } : { s: 3600 / 13, d: 'à 13 km/h, faute de sorties VTT récentes' };
  }
  const l = recents(A.S.runs || [], r => r.dist > 1.5 && r.dur > 300 && r.date >= depuis).map(r => r.dur / r.dist);
  return l.length > 1 ? { s: mediane(l), d: 'd’après tes dernières sorties' } : { s: A.F.paceMid('ef', A.ctx()), d: 'à ton allure d’endurance' };
}
const surface = t => t.mous >= .6 ? 'chemin' : t.mous <= .15 ? 'route' : 'mixte';
function nommer(pts, km, sport, forme, F) {
  const loin = pts.reduce((m, p) => { const d = hav(pts[0], p); return d > m[0] ? [d, p] : m; }, [0, pts[0]])[1];
  const d = ['nord', 'nord-est', 'est', 'sud-est', 'sud', 'sud-ouest', 'ouest', 'nord-ouest'][Math.round(cap(pts[0], loin) / 45) % 8];
  return `${forme === 'ar' ? 'Aller-retour' : 'Boucle'}${sport === 'vtt' ? ' VTT' : ''} ${F.fmtKm(km)} km ${d}`;
}
// Petit dessin de la trace, sans carte (fonctionne hors ligne)
function dessin(trace) {
  const pts = decoder(trace), xy = pts.map(plan(pts)), xs = xy.map(p => p[0]), ys = xy.map(p => p[1]);
  const x0 = Math.min(...xs), y0 = Math.min(...ys), w = Math.max(...xs) - x0 || 1, h = Math.max(...ys) - y0 || 1, e = Math.min(300 / w, 130 / h);
  const P = p => `${((p[0] - x0) * e + (320 - w * e) / 2).toFixed(1)},${((h - p[1] + y0) * e + (150 - h * e) / 2).toFixed(1)}`;
  const [cx, cy] = P(xy[0]).split(',');
  return `<svg class="trace" viewBox="0 0 320 150" role="img" aria-label="Forme du parcours"><polyline points="${xy.map(P).join(' ')}"/><circle cx="${cx}" cy="${cy}" r="5"/></svg>`;
}
async function telecharger(A, nom, trace) {
  await A.saveFiles([{ name: A.F.ascii(nom, 60).replace(/[^A-Za-z0-9]+/g, '-').replace(/^-|-$/g, '') + '.gpx', data: gpx(nom, decoder(trace)), type: 'application/gpx+xml' }]);
}
// Passe la trace à la page Sillage (même site, donc même mémoire), qui la prépare pour la montre
function versMontre(A, nom, trace) {
  try { localStorage.setItem('sillage.attente', JSON.stringify({ nom, gpx: gpx(nom, decoder(trace)), t: Date.now() })); }
  catch (e) { A.toast('Le téléphone a refusé l’enregistrement (stockage plein).'); return; }
  location.href = 'montre/';
}

/* ---------- écran ---------- */
function ouvrir(A, opt = {}) {
  const { F, esc } = A, $ = (s, el) => el.querySelector(s);
  if (opt.km) { R.sport = 'course'; R.mesure = 'km'; R.course.km = borne(Math.round(opt.km * 2) / 2, ...LIM.course.km); garder(); }
  const seg = (nom, choix, val) => `<div class="seg" role="group" data-seg="${nom}">${choix.map(([k, l]) => `<button type="button" data-v="${k}" aria-pressed="${String(k) === String(val)}">${l}</button>`).join('')}</div>`;
  const body = `<div id="bc-carte" class="bc-carte"></div>
    <div class="spread" style="align-items:center;margin-top:-6px"><p class="small muted" id="bc-dep" style="flex:1;min-width:0">Recherche de ta position…</p></div>
    <div class="grid2"><button class="btn" type="button" id="bc-gps">Ma position</button><button class="btn" type="button" id="bc-hab" disabled>Toujours partir d’ici</button></div>
    <div id="bc-res" class="col" style="gap:12px" aria-live="polite"></div>
    <div class="grid2">${seg('sport', [['course', 'Course'], ['vtt', 'VTT']], R.sport)}${seg('forme', [['boucle', 'Boucle'], ['ar', 'Aller-ret.']], R.forme)}</div>
    <div class="col" style="gap:8px">${seg('mesure', [['min', 'Durée'], ['km', 'Distance']], R.mesure)}
      <div class="spread"><output id="bc-val" class="bc-val num"></output><span class="small muted" id="bc-eq"></span></div>
      <input type="range" id="bc-r" class="bc-range" aria-label="Durée ou distance"></div>
    <div class="col" style="gap:8px"><div class="spread" style="align-items:center"><div style="min-width:0"><span class="small muted">Allure</span><div class="spread" style="justify-content:flex-start;gap:10px"><output id="bc-al" class="bc-val num"></output><span class="small muted" id="bc-kmh"></span></div></div><button class="btn" type="button" id="bc-auto">Auto</button></div>
      <div class="bc-pas"><button class="btn" type="button" data-pas="-1" aria-label="5 secondes de moins par kilomètre">−</button><input type="range" id="bc-ra" class="bc-range" step="${PAS_ALLURE}" aria-label="Allure en minutes par kilomètre"><button class="btn" type="button" data-pas="1" aria-label="5 secondes de plus par kilomètre">+</button></div>
      <p class="small muted" id="bc-src"></p></div>
    <div class="field"><span>Terrain</span>${seg('terrain', [[1, 'Chemins'], [0, 'Peu importe'], [2, 'Route']], R.terrain)}</div>
    <label class="field"><span>Direction</span><select id="bc-dir">${Object.entries(DIRS).map(([k, l]) => `<option value="${k}" ${k === R.dir ? 'selected' : ''}>${l}</option>`).join('')}</select></label>
    <button class="btn primary block" type="button" id="bc-go">Créer le parcours</button>
    <p class="small muted">Tracé d’après OpenStreetMap, sans les voies marquées privées ou interdites. Sur place, la signalisation prime.</p>`;
  A.openSheet('Créer un parcours', body, el => {
    let map = null, L = null, fond = null, marque = null, lignes = null, depart = null, precision = null, choisi = false, veille = null, trouve = null, stop = false, travail = false, tic = null;
    const montre = () => {
      const l = LIM[R.sport][R.mesure], v = R[R.sport][R.mesure], r = $('#bc-r', el), a = allure(A, R.sport);
      [r.min, r.max, r.step] = l; r.value = v;
      $('#bc-val', el).textContent = R.mesure === 'km' ? `${F.fmtKm(v)} km` : F.fmtDurRound(v * 60).replace(/'$/, ' min');
      $('#bc-eq', el).textContent = R.mesure === 'km' ? `≈ ${F.fmtDurRound(v * a.s).replace(/'$/, ' min')}` : `≈ ${F.fmtKm(v * 60 / a.s)} km`;
      const ra = $('#bc-ra', el); [ra.min, ra.max] = LIM_ALLURE[R.sport]; ra.value = a.s; ra.setAttribute('aria-valuetext', `${F.fmtPace(a.s)} par kilomètre`);
      $('#bc-al', el).textContent = `${F.fmtPace(a.s)} /km`; $('#bc-kmh', el).textContent = `${F.fmtKm(3600 / a.s)} km/h`;
      $('#bc-src', el).textContent = a.choisie ? `Ton allure ${R.sport === 'vtt' ? 'VTT' : 'de course'}, gardée pour la prochaine fois.` : `Estimée ${a.d}.`;
      $('#bc-auto', el).hidden = !a.choisie;
      const tps = $('#bc-tps', el); if (tps && trouve) tps.textContent = F.fmtDurRound(trouve.km * allure(A, trouve.sport).s);
      if (!travail) $('#bc-go', el).textContent = R.forme === 'ar' ? 'Créer l’aller-retour' : 'Créer la boucle';
    };
    el.querySelectorAll('[data-seg]').forEach(g => g.onclick = e => {
      const b = e.target.closest('button'); if (!b) return;
      R[g.dataset.seg] = g.dataset.seg === 'terrain' ? +b.dataset.v : b.dataset.v; garder();
      g.querySelectorAll('button').forEach(x => x.setAttribute('aria-pressed', x === b)); montre();
    });
    $('#bc-r', el).oninput = e => { R[R.sport][R.mesure] = +e.target.value; montre(); };
    $('#bc-r', el).onchange = garder;
    const regler = v => { R.allure[R.sport] = v && borne(v, ...LIM_ALLURE[R.sport]); montre(); };
    $('#bc-ra', el).oninput = e => regler(+e.target.value);
    $('#bc-ra', el).onchange = garder;
    $('#bc-auto', el).onclick = () => { regler(null); garder(); };
    el.querySelectorAll('[data-pas]').forEach(b => b.onclick = () => { // au multiple de 5 s suivant
      const x = allure(A, R.sport).s / PAS_ALLURE, n = +b.dataset.pas > 0 ? Math.floor(x + .01) + 1 : Math.ceil(x - .01) - 1;
      regler(n * PAS_ALLURE); garder();
    });
    $('#bc-dir', el).onchange = e => { R.dir = e.target.value; garder(); };
    montre();

    /* départ */
    const dire = t => { $('#bc-dep', el).textContent = t; };
    // Départ habituel : utile quand la route la plus proche n'est pas celle par où l'on sort
    const surHabituel = () => !!(R.habituel && depart && hav(depart, R.habituel) < 3);
    const boutonHabituel = () => { const b = $('#bc-hab', el); b.disabled = !depart; b.textContent = surHabituel() ? 'Oublier ce départ' : 'Toujours partir d’ici'; };
    const partirHabituel = zoom => { choisi = true; finVeille(); placer(R.habituel.slice(), zoom); dire('Départ : ton départ habituel. Touche la carte pour en choisir un autre.'); };
    $('#bc-hab', el).onclick = () => {
      if (surHabituel()) { R.habituel = null; garder(); boutonHabituel(); dire('Départ habituel oublié.'); return; }
      R.habituel = [+depart[0].toFixed(5), +depart[1].toFixed(5)]; garder(); partirHabituel(); A.toast('Départ habituel retenu');
    };
    const placer = (p, zoom) => {
      depart = p; R.depart = [+p[0].toFixed(5), +p[1].toFixed(5)]; garder(); boutonHabituel();
      if (!map) return;
      fondPour(p);
      if (marque) marque.setLatLng(p); else {
        marque = L.marker(p, { icon: L.divIcon({ className: '', html: '<div class="bc-dep"></div>', iconSize: [20, 20], iconAnchor: [10, 10] }), draggable: true, keyboard: false }).addTo(map);
        marque.on('dragend', () => { const q = marque.getLatLng(); aLaMain([q.lat, q.lng]); });
      }
      if (zoom) map.setView(p, Math.max(map.getZoom(), 16));
    };
    const aLaMain = p => { choisi = true; finVeille(); placer(p); dire('Départ : le point rouge. Touche la carte pour le déplacer.'); };
    const finVeille = () => { if (veille != null) { navigator.geolocation.clearWatch(veille); veille = null; } };
    const chercherPosition = exact => new Promise(ok => { // exact : ma position même près du départ habituel
      finVeille(); choisi = false;
      if (!navigator.geolocation) { dire('Position indisponible. Touche la carte pour placer le départ.'); return ok(false); }
      dire('Recherche de ta position…'); let fini = false, vue = false;
      const fin = r => { if (!fini) { fini = true; finVeille(); clearTimeout(min); ok(r); } };
      const min = setTimeout(() => { if (precision == null) dire('Position introuvable pour l’instant. Touche la carte pour placer le départ.'); fin(precision != null); }, 15000);
      precision = null;
      veille = navigator.geolocation.watchPosition(g => {
        if (choisi || fini || !el.contains($('#bc-dep', el))) return fin(false);
        if (precision != null && g.coords.accuracy > precision) return;
        const ici = [g.coords.latitude, g.coords.longitude];
        if (exact !== true && R.habituel && hav(ici, R.habituel) < 600) { precision = g.coords.accuracy; partirHabituel(!trouve); return fin(true); }
        precision = g.coords.accuracy; placer([g.coords.latitude, g.coords.longitude], !vue && !trouve); vue = true;
        dire(`Départ : ta position (± ${Math.round(precision)} m). Si tu sors par un autre côté, touche la carte à cet endroit.`);
        if (precision <= 30) fin(true);
      }, e => { if (choisi) return fin(false); if (exact !== true && R.habituel) { partirHabituel(!trouve); return fin(true); } dire(e.code === 1 ? 'Position refusée. Autorise-la pour ce site, ou touche la carte pour placer le départ.' : 'Position introuvable pour l’instant. Touche la carte pour placer le départ.'); fin(false); },
      { enableHighAccuracy: true, maximumAge: 5000, timeout: 15000 });
    });
    $('#bc-gps', el).onclick = () => chercherPosition(true);

    /* carte */
    let nomFond = '';
    const fondPour = p => {
      const n = enFrance(p) ? 'ign' : 'osm'; if (n === nomFond) return; nomFond = n; fond?.remove();
      fond = L.tileLayer(FONDS[n][0], { maxZoom: 19, attribution: FONDS[n][1] }).addTo(map);
    };
    const tracer = t => {
      if (!map) return;
      lignes?.remove(); const g = lignes = L.layerGroup().addTo(map), ll = t.pts.map(p => [p[0], p[1]]);
      L.polyline(ll, { color: '#fff', weight: 8, opacity: .9, interactive: false }).addTo(g);
      L.polyline(ll, { color: '#C63A23', weight: 4.5, interactive: false }).addTo(g);
      if (t.forme !== 'ar') { // flèches de sens
        const tot = longueur(t.pts), n = 6; let s = 0, k = 1;
        for (let i = 1; i < t.pts.length && k <= n; i++) {
          s += hav(t.pts[i - 1], t.pts[i]);
          if (s >= tot * (k - .5) / n) { k++; L.marker(ll[i], { icon: L.divIcon({ className: '', html: `<svg class="bc-fl" viewBox="0 0 16 16" style="transform:rotate(${Math.round(cap(t.pts[i - 1], t.pts[i]))}deg)"><path d="M3 11l5-6 5 6"/></svg>`, iconSize: [16, 16], iconAnchor: [8, 8] }), interactive: false, keyboard: false }).addTo(g); }
        }
      }
      map.fitBounds(L.latLngBounds(ll), { padding: [26, 26] });
    };
    chargerCarte().then(l => {
      const boite = $('#bc-carte', el); if (!boite) return;
      L = l; map = L.map(boite, { zoomControl: false, attributionControl: true, tap: true }); map.attributionControl.setPrefix('');
      const p0 = depart || R.depart; map.setView(p0 || [46.6, 2.4], p0 ? 16 : 5); fondPour(p0 || [46.6, 2.4]);
      if (depart) placer(depart);
      map.on('click', e => { if (!travail) aLaMain([e.latlng.lat, e.latlng.lng]); });
      setTimeout(() => map && map.invalidateSize(), 250);
      if (trouve) tracer(trouve);
    }).catch(() => { $('#bc-carte', el).innerHTML = '<p class="small muted" style="padding:14px">La carte n’a pas pu se charger. Le calcul marche quand même avec ta position.</p>'; });
    const der = R.derniere;
    if (der && Date.now() - der.t < 12 * 3600e3 && !opt.km) { trouve = { ...der, pts: decoder(der.trace) }; resultat(true); }
    chercherPosition();
    const nettoyer = () => { finVeille(); clearInterval(tic); stop = true; enCours.forEach(c => c.abort()); if (map) { map.remove(); map = null; } A.sheet.removeEventListener('close', nettoyer); };
    A.sheet.addEventListener('close', nettoyer);

    /* résultat */
    function resultat(ancien) {
      const t = trouve, a = allure(A, t.sport), res = $('#bc-res', el), ecart = Math.round((t.km / t.voulu - 1) * 100);
      const infos = [];
      const loinDuBut = Math.abs(ecart) > 12;
      if (t.repli) infos.push(`Pas de vraie boucle de ${F.fmtKm(t.voulu)} km trouvée ici : voici un aller-retour.`);
      if (loinDuBut) infos.push(`Tu voulais ${F.fmtKm(t.voulu)} km : c’est le plus proche que j’ai trouvé. Essaie « Un autre »${t.forme === 'ar' ? '' : ', ou l’aller-retour, plus facile à caler'}.`);
      if (t.redite > .2) infos.push(`${Math.round(t.redite * 100)} % du tracé se fait deux fois.`);
      if (t.axes * t.km > .15) infos.push(`${F.fmtKm(t.axes * t.km)} km le long d’une route passante : sois visible.`);
      res.innerHTML = `${ancien ? '<p class="small muted">Ton dernier parcours créé :</p>' : ''}<div class="metrics"><div><b>${F.fmtKm(t.km)}</b><span>km</span></div><div><b id="bc-tps">${F.fmtDurRound(t.km * a.s)}</b><span>environ</span></div><div><b>${Math.round(t.dplus)}</b><span>m D+</span></div><div><b>${Math.round(t.chemins * 100)} %</b><span>chemins</span></div></div>
        ${infos.map(i => `<div class="note info">${esc(i)}</div>`).join('')}
        <button class="btn primary block" type="button" id="bc-montre">Envoyer vers ma montre</button>
        <div class="bc-3"><button class="btn" type="button" id="bc-autre">Un autre</button><button class="btn" type="button" id="bc-garder">${t.id ? 'Enregistré' : 'Enregistrer'}</button><button class="btn" type="button" id="bc-gpx">GPX</button></div>`;
      $('#bc-montre', el).onclick = () => versMontre(A, t.nom, t.trace);
      $('#bc-gpx', el).onclick = () => telecharger(A, t.nom, t.trace);
      $('#bc-autre', el).onclick = () => lancer();
      const g = $('#bc-garder', el); g.disabled = !!t.id;
      g.onclick = async () => {
        const r = { id: F.uid('p'), name: t.nom, km: t.km, dplus: Math.round(t.dplus), surface: t.surface, kind: t.forme, sport: t.sport, trace: t.trace, link: '', notes: '' };
        if (await A.Store.saveRoute(r)) { t.id = r.id; if (R.derniere) { R.derniere.id = r.id; garder(); } g.textContent = 'Enregistré'; g.disabled = true; A.toast('Ajouté à Mes parcours'); }
      };
    }
    /* calcul */
    async function lancer() {
      if (travail) { stop = true; enCours.forEach(c => c.abort()); return; }
      const go = $('#bc-go', el), res = $('#bc-res', el);
      if (!depart) { res.innerHTML = '<div class="note">Il me faut un départ : attends ta position ou touche la carte.</div>'; el.scrollTop = 0; return; }
      travail = true; stop = false; go.textContent = 'Annuler'; go.classList.remove('primary'); el.scrollTop = 0;
      let etape = 'Je cherche des chemins'; const t0 = Date.now();
      const aff = () => { res.innerHTML = `<div class="note info">${etape}… ${Math.round((Date.now() - t0) / 1000)} s</div>`; }; aff(); tic = setInterval(aff, 1000);
      const sport = R.sport, forme = R.forme, terrain = R.terrain, vtt = sport === 'vtt', a = allure(A, sport);
      const voulu = R.mesure === 'km' ? R[sport].km : R[sport].min * 60 / a.s, cle = `${sport}${terrain}`;
      try {
        const t = await creer({ depart: depart.slice(0, 2), km: voulu, vtt, terrain, forme, direction: R.dir ? DEG[R.dir] : null, graine: Math.floor(Math.random() * 1e9) + 1,
          detour: R.detour[cle], route: p => itineraire(p, vtt, terrain), stop: () => stop, etape: x => { etape = x; } });
        if (t.appris && t.forme !== 'ar') R.detour[cle] = +((R.detour[cle] || t.appris) * .5 + t.appris * .5).toFixed(3);
        const leger = alleger(t.pts, 3), km = Math.round(t.long / 100) / 10;
        R.derniere = { t: Date.now(), nom: nommer(t.pts, km, sport, t.forme, F), trace: coder(leger), km, voulu, dplus: t.dplus, chemins: t.chemins, axes: t.axes, redite: t.redite, surface: surface(t), sport, forme: t.forme, repli: !!t.repli };
        garder(); if (!map && !el.contains(res)) return;
        trouve = { ...R.derniere, pts: leger }; tracer(trouve); clearInterval(tic); resultat();
      } catch (e) {
        clearInterval(tic);
        if (stop) { if (trouve) resultat(); else res.innerHTML = ''; } else res.innerHTML = `<div class="note">${esc(enClair(e))}</div>`;
      } finally { travail = false; clearInterval(tic); go.classList.add('primary'); montre(); }
    }
    $('#bc-go', el).onclick = lancer;
  });
}

root.FouleeBoucle = { ...api, ouvrir, dessin, versMontre, telecharger };
})(typeof window !== 'undefined' ? window : globalThis);

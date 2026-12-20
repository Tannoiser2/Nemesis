// Mappa della Struttura per il telefono: SVG con le stanze scoperte, i corridoi, Intrusi e Personaggi.
// Si sposta trascinando con un dito e si ingrandisce pizzicando con due (o con la rotella).
// Le mosse possibili lampeggiano: toccandole si sceglie.
import { STANZE } from './stanze_dati.js';

// stessa geometria di scripts/mappa.gd
const R_STANZA = 132, R_IBER = 160;
const APOTEMA = R_STANZA * 0.8660254;
const UNITA = APOTEMA * 2 / 2.864;
const PASSO = UNITA * (2.95 + 2.864);
const IBERNATORIO = '4,0';
const ASPETTO_CORR = 478 / 512;
const COL_SEZ = { A: '#3fa7ff', B: '#ffc24a', C: '#ff5a5f' };
const FIG = { adulto: 'fig_adulto', larva: 'fig_larva', drone: 'fig_drone', regina: 'fig_regina' };

function cr(k) { const p = k.split(','); return [Number(p[0]), Number(p[1])]; }
function centro(k) { const [c, r] = cr(k); return [PASSO * 0.6 + c * PASSO * 0.5, PASSO * 0.55 + r * PASSO * 0.866]; }
function raggio(k) { return k === IBERNATORIO ? R_IBER : R_STANZA; }
function sezione(k) { const c = cr(k)[0]; return c <= 2 ? 'A' : c <= 5 ? 'B' : 'C'; }
function estremi(kc) { return kc.split('|'); }
function tratto(kc) {
  const [e0, e1] = estremi(kc);
  const a = centro(e0), b = centro(e1);
  const l = Math.hypot(b[0] - a[0], b[1] - a[1]);
  const d = [(b[0] - a[0]) / l, (b[1] - a[1]) / l];
  const ra = raggio(e0) * 0.866, rb = raggio(e1) * 0.866;
  return [[a[0] + d[0] * ra, a[1] + d[1] * ra], [b[0] - d[0] * rb, b[1] - d[1] * rb]];
}
function esagono(c, r) {
  const p = [];
  for (let k = 0; k < 6; k++) { const a = (90 + 60 * k) * Math.PI / 180; p.push(`${(c[0] + Math.cos(a) * r).toFixed(1)},${(c[1] + Math.sin(a) * r).toFixed(1)}`); }
  return p.join(' ');
}
function esc(t) { return String(t ?? '').replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c])); }

export class MappaTel {
  constructor(box) {
    this.box = box;
    this.t = null;               // trasformazione {x, y, s}
    this.dita = new Map();
    this.onTocca = null;
    this.bbox = null;
    this._ultimo = '';
    box.addEventListener('pointerdown', (e) => this._giu(e));
    box.addEventListener('pointermove', (e) => this._muovi(e));
    box.addEventListener('pointerup', (e) => this._su(e));
    box.addEventListener('pointercancel', (e) => this._su(e, true));
    box.addEventListener('wheel', (e) => { e.preventDefault(); this._zoom(e.deltaY < 0 ? 1.15 : 1 / 1.15, e.offsetX, e.offsetY); }, { passive: false });
  }

  // S: stato del tavolo; mio: il mio personaggio; evid: {stanze: {k: indice}, corr: {k: indice}}
  disegna(S, mio, evid) {
    this.S = S;
    const nuoveMete = JSON.stringify(evid || {}) !== JSON.stringify(this.evid || {});
    this.evid = evid;
    const stanze = S.stanze || {};
    const corr = S.corridoi || {};
    const pg = S.pg || [];
    // area da inquadrare: stanze scoperte e caselle in fondo ai corridoi inesplorati
    let x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9;
    const allarga = (k, r) => { const c = centro(k); x0 = Math.min(x0, c[0] - r); y0 = Math.min(y0, c[1] - r); x1 = Math.max(x1, c[0] + r); y1 = Math.max(y1, c[1] + r); };
    const ignote = {};
    for (const k of Object.keys(stanze)) allarga(k, raggio(k) * 1.05);
    for (const k of Object.keys(corr)) for (const e of estremi(k)) if (!stanze[e]) { ignote[e] = true; allarga(e, R_STANZA * 0.9); }
    this.bbox = [x0, y0, x1, y1];

    let h = '<defs><radialGradient id="fiamma"><stop offset="0" stop-color="#ffcc55" stop-opacity=".0"/><stop offset=".6" stop-color="#ff7a1a" stop-opacity=".35"/><stop offset="1" stop-color="#ff3a0a" stop-opacity=".85"/></radialGradient>'
      + '<filter id="ombra"><feDropShadow dx="0" dy="3" stdDeviation="4" flood-color="#000" flood-opacity=".8"/></filter></defs><g id="tr">';
    let hEv = '';   // mosse possibili: disegnate sopra a tutto
    // caselle ancora sconosciute
    for (const k of Object.keys(ignote)) {
      const c = centro(k);
      h += `<polygon points="${esagono(c, R_STANZA * 0.92)}" fill="#0a1412" stroke="#2a4a43" stroke-width="3" stroke-dasharray="14 10"/>`;
      h += `<text x="${c[0]}" y="${c[1] + 8}" text-anchor="middle" font-family="Oxanium" font-size="26" fill="#4d7a70">?</text>`;
    }
    // corridoi
    for (const [k, c] of Object.entries(corr)) {
      const [a, b] = tratto(k);
      const lung = Math.hypot(b[0] - a[0], b[1] - a[1]);
      const ang = Math.atan2(b[1] - a[1], b[0] - a[0]) * 180 / Math.PI;
      const m = [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2];
      const alto = lung * ASPETTO_CORR;
      const imgc = c.rinf ? 'rinforzato' : c.img;
      h += `<g transform="translate(${m[0].toFixed(1)},${m[1].toFixed(1)}) rotate(${ang.toFixed(1)})">`;
      if (imgc) h += `<image href="img/corridoi/${esc(imgc)}.webp" x="${-lung / 2}" y="${-alto / 2}" width="${lung}" height="${alto}" preserveAspectRatio="none"/>`;
      else h += `<rect x="${-lung / 2}" y="${-alto * 0.22}" width="${lung}" height="${alto * 0.44}" fill="#16211f" stroke="#2b3f3a" stroke-width="3"/>`;
      if (c.porta === 'chiusa' || c.porta === 'distrutta') {
        const lato = c.porta_lato && estremi(k)[0] === c.porta_lato ? -1 : 1;
        h += `<rect x="${lato * lung * 0.36 - 9}" y="${-alto * 0.32}" width="18" height="${alto * 0.64}" rx="4" fill="${c.porta === 'chiusa' ? '#c9d6d2' : '#8a4b2a'}" stroke="#000" stroke-width="3"/>`;
      }
      h += '</g>';
      if (evid.corr && k in evid.corr) hEv += `<g data-o="${evid.corr[k]}"><circle cx="${m[0]}" cy="${m[1]}" r="58" fill="#ffd86b22" stroke="#ffd86b" stroke-width="8" class="evid"/><circle cx="${m[0]}" cy="${m[1]}" r="64" fill="transparent"/>`
        + `<circle cx="${m[0]}" cy="${m[1]}" r="26" fill="#ffd86b" stroke="#000" stroke-width="4"/><text x="${m[0]}" y="${m[1] + 11}" text-anchor="middle" font-family="Oxanium" font-size="32" font-weight="bold" fill="#111">${evid.corr[k] + 1}</text></g>`;
      if (c.seg) h += `<g transform="translate(${m[0] + 34},${m[1] - 34})"><polygon points="0,-24 22,16 -22,16" fill="#ffd200" stroke="#000" stroke-width="4"/><rect x="-3" y="-10" width="6" height="14" fill="#000"/><rect x="-3" y="7" width="6" height="5" fill="#000"/></g>`;
      if (c.rinf) h += `<circle cx="${m[0]}" cy="${m[1]}" r="18" fill="#fad227" stroke="#000" stroke-width="3"/><text x="${m[0]}" y="${m[1] + 8}" text-anchor="middle" font-family="Oxanium" font-size="22" fill="#111">0</text>`;
    }
    // stanze
    for (const [k, st] of Object.entries(stanze)) {
      const c = centro(k);
      const r = raggio(k);
      const def = STANZE[st.def] || {};
      const col = COL_SEZ[sezione(k)];
      if (st.def === 'hibernatorium' && !S.hib_scoperto) {
        h += `<polygon points="${esagono(c, r)}" fill="#0e1a26" stroke="${col}" stroke-width="5"/>`;
        h += `<text x="${c[0]}" y="${c[1] - 6}" text-anchor="middle" font-family="Oxanium" font-size="30" fill="#b7d3f0">IBERNATORIO</text><text x="${c[0]}" y="${c[1] + 28}" text-anchor="middle" font-family="Exo" font-size="22" fill="#8aa">non scoperto</text>`;
      } else if (def.img) {
        h += `<image href="img/stanze/${esc(def.img)}.webp" x="${c[0] - R_STANZA * 1.02}" y="${c[1] - R_STANZA * 1.02}" width="${R_STANZA * 2.04}" height="${R_STANZA * 2.04}"/>`;
        h += `<polygon points="${esagono(c, r)}" fill="none" stroke="${col}" stroke-width="4" opacity=".8"/>`;
      } else {
        h += `<polygon points="${esagono(c, r)}" fill="#0e1a26" stroke="${col}" stroke-width="5"/>`;
        h += `<text x="${c[0]}" y="${c[1] - 10}" text-anchor="middle" font-family="Oxanium" font-size="26" fill="#cfe">${esc((def.nome || st.def).toUpperCase())}</text>`;
        if (st.def === 'hibernatorium') h += `<text x="${c[0]}" y="${c[1] + 26}" text-anchor="middle" font-family="Oxanium" font-size="24" fill="${S.hib_attivo ? '#6f6' : '#f66'}">${S.hib_attivo ? 'ATTIVO' : 'SPENTO'}</text>`;
      }
      if (st.fuoco) h += `<polygon points="${esagono(c, r * 0.98)}" fill="url(#fiamma)"/><text x="${c[0]}" y="${c[1] - r * 0.62}" text-anchor="middle" font-family="Oxanium" font-size="24" fill="#ffb347" stroke="#000" stroke-width="5" paint-order="stroke">INCENDIO</text>`;
      if (st.guasto) h += `<text x="${c[0]}" y="${c[1] - r * 0.62 + (st.fuoco ? 28 : 0)}" text-anchor="middle" font-family="Oxanium" font-size="24" fill="#ff6b6b" stroke="#000" stroke-width="5" paint-order="stroke">GUASTO</text>`;
      for (let n = 0; n < (st.sic || 0); n++) h += `<image href="img/seg/sicurezza.webp" x="${c[0] + r * 0.5 - n * 30}" y="${c[1] - r * 0.78}" width="34" height="34"/>`;
      if (evid.stanze && k in evid.stanze) hEv += `<g data-o="${evid.stanze[k]}"><polygon points="${esagono(c, r)}" fill="#ffd86b22" stroke="#ffd86b" stroke-width="10" class="evid"/>`
        + `<circle cx="${c[0]}" cy="${c[1] - r * 0.45}" r="26" fill="#ffd86b" stroke="#000" stroke-width="4"/><text x="${c[0]}" y="${c[1] - r * 0.45 + 11}" text-anchor="middle" font-family="Oxanium" font-size="32" font-weight="bold" fill="#111">${evid.stanze[k] + 1}</text></g>`;
    }
    // Intrusi
    const nelleStanze = {}, neiCorr = {};
    for (const x of S.intrusi || []) {
      if (x.st) (nelleStanze[x.st] ||= []).push(x);
      else if (x.co) (neiCorr[x.co] ||= []).push(x);
    }
    const figura = (x, px, py, dim) => {
      const f = FIG[x.t] || ('neo_fig_' + x.t);
      return `<image href="img/seg/${esc(f)}.webp" x="${px - dim / 2}" y="${py - dim / 2}" width="${dim}" height="${dim}" filter="url(#ombra)"/>`
        + (x.colpi ? `<text x="${px + dim * 0.38}" y="${py - dim * 0.3}" font-family="Oxanium" font-size="20" fill="#ff6b6b" stroke="#000" stroke-width="4" paint-order="stroke">${x.colpi}</text>` : '');
    };
    for (const [k, l] of Object.entries(nelleStanze)) {
      const c = centro(k);
      const dim = l.length > 3 ? 62 : 80;
      l.forEach((x, n) => { h += figura(x, c[0] + (n - (l.length - 1) / 2) * dim * 0.8, c[1] - 30, dim); });
    }
    for (const [k, l] of Object.entries(neiCorr)) {
      const [a, b] = tratto(k);
      const m = [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2];
      const d = [(b[0] - a[0]), (b[1] - a[1])];
      const ld = Math.hypot(d[0], d[1]);
      const dim = l.length > 2 ? 52 : 64;
      l.forEach((x, n) => { const o = (n - (l.length - 1) / 2) * dim * 0.7 / ld; h += figura(x, m[0] + d[0] * o, m[1] + d[1] * o, dim); });
    }
    // Personaggi
    const perStanza = {};
    for (const p of pg) if (p.stato === 'attivo' && p.pos) (perStanza[p.pos] ||= []).push(p);
    for (const [k, l] of Object.entries(perStanza)) {
      const c = centro(k);
      l.forEach((p, n) => {
        const px = c[0] + (n - (l.length - 1) / 2) * 62, py = c[1] + 58;
        const io = p.i === mio;
        h += `<g filter="url(#ombra)"><clipPath id="cp${p.i}"><circle cx="${px}" cy="${py}" r="27"/></clipPath>`
          + `<image href="img/ritratti/ritratto_${esc(p.volto || p.id)}.webp" x="${px - 28}" y="${py - 28}" width="56" height="56" clip-path="url(#cp${p.i})" preserveAspectRatio="xMidYMid slice"/>`
          + `<circle cx="${px}" cy="${py}" r="28" fill="none" stroke="${esc(p.colore)}" stroke-width="${io ? 8 : 5}"/>`
          + (io ? `<circle cx="${px}" cy="${py}" r="36" fill="none" stroke="#fff" stroke-width="3" stroke-dasharray="6 5"/>` : '') + '</g>';
      });
    }
    h += hEv + '</g>';
    this.box.querySelector('svg')?.remove();
    const ns = 'http://www.w3.org/2000/svg';
    const svg = document.createElementNS(ns, 'svg');
    svg.innerHTML = h;
    this.box.prepend(svg);
    this.svg = svg;
    this.g = svg.querySelector('#tr');
    // la prima volta (o se la mappa è cresciuta molto) inquadra tutto
    const firma = Object.keys(stanze).length + ':' + Object.keys(corr).length;
    if (!this.t || (firma !== this._ultimo && !this._toccata) || (nuoveMete && Object.keys(evid.corr || {}).length + Object.keys(evid.stanze || {}).length > 0)) this.inquadra(mio);
    this._ultimo = firma;
    this._applica();
  }

  // inquadra la Struttura scoperta, con il mio personaggio ben visibile
  inquadra(mio) {
    const w = this.box.clientWidth || 360, hh = this.box.clientHeight || 500;
    let [x0, y0, x1, y1] = this.bbox || [0, 0, 1000, 1000];
    const p = (this.S?.pg || [])[mio];
    // con delle mosse da scegliere: si inquadrano il personaggio e le mete possibili
    const mete = [];
    for (const k of Object.keys(this.evid?.corr || {})) mete.push(...estremi(k));
    for (const k of Object.keys(this.evid?.stanze || {})) mete.push(k);
    if (mete.length && p?.pos) mete.push(p.pos);
    if (mete.length) {
      x0 = 1e9; y0 = 1e9; x1 = -1e9; y1 = -1e9;
      for (const k of mete) { const c = centro(k); x0 = Math.min(x0, c[0] - R_STANZA); y0 = Math.min(y0, c[1] - R_STANZA); x1 = Math.max(x1, c[0] + R_STANZA); y1 = Math.max(y1, c[1] + R_STANZA); }
    }
    const s = Math.min(w / (x1 - x0), hh / (y1 - y0)) * 0.94;
    this.t = { s, x: w / 2 - (x0 + x1) / 2 * s, y: hh / 2 - (y0 + y1) / 2 * s };
    this._toccata = false;
    this._applica();
  }

  _applica() { if (this.g && this.t) this.g.setAttribute('transform', `translate(${this.t.x.toFixed(1)},${this.t.y.toFixed(1)}) scale(${this.t.s.toFixed(4)})`); }
  _zoom(f, cx, cy) {
    if (!this.t) return;
    const s = Math.max(0.08, Math.min(2.5, this.t.s * f));
    const k = s / this.t.s;
    this.t.x = cx - (cx - this.t.x) * k;
    this.t.y = cy - (cy - this.t.y) * k;
    this.t.s = s;
    this._toccata = true;
    this._applica();
  }
  _pos(e) { const r = this.box.getBoundingClientRect(); return [e.clientX - r.left, e.clientY - r.top]; }
  _giu(e) {
    if (e.target.closest('button')) return;
    this.box.setPointerCapture?.(e.pointerId);
    const p = this._pos(e);
    this.dita.set(e.pointerId, p);
    if (this.dita.size === 1) { this.inizio = { p, tempo: Date.now(), bersaglio: e.target, mosso: 0 }; }
    this._prima = null;
  }
  _muovi(e) {
    if (!this.dita.has(e.pointerId) || !this.t) return;
    const p = this._pos(e);
    const vecchio = this.dita.get(e.pointerId);
    if (this.dita.size === 1) {
      this.t.x += p[0] - vecchio[0];
      this.t.y += p[1] - vecchio[1];
      if (this.inizio) this.inizio.mosso += Math.abs(p[0] - vecchio[0]) + Math.abs(p[1] - vecchio[1]);
      this.dita.set(e.pointerId, p);
      this._toccata = true;
      this._applica();
      return;
    }
    this.dita.set(e.pointerId, p);
    const [a, b] = [...this.dita.values()];
    const dist = Math.hypot(a[0] - b[0], a[1] - b[1]);
    const mezzo = [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2];
    if (this._prima) {
      this.t.x += mezzo[0] - this._prima.mezzo[0];
      this.t.y += mezzo[1] - this._prima.mezzo[1];
      this._zoom(dist / this._prima.dist, mezzo[0], mezzo[1]);
    }
    this._prima = { dist, mezzo };
    if (this.inizio) this.inizio.mosso = 999;   // un pizzico non è un tocco
  }
  _su(e, annulla) {
    const era = this.dita.has(e.pointerId);
    this.dita.delete(e.pointerId);
    this._prima = null;
    // staccando un dito durante il pizzico, l'altro riparte da dov'è (niente salti)
    if (this.dita.size === 1) { const [id] = this.dita.keys(); this.dita.set(id, this.dita.get(id)); }
    if (!era || annulla || this.dita.size > 0 || !this.inizio) return;
    const ok = this.inizio.mosso < 12 && Date.now() - this.inizio.tempo < 600;
    const el = this.inizio.bersaglio?.closest?.('[data-o]');
    this.inizio = null;
    if (ok && el && this.onTocca) this.onTocca(Number(el.dataset.o));
  }
}

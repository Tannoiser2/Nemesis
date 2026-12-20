// Pagina del telefono: il giocatore sceglie il suo personaggio e gioca da qui (la TV mostra il tavolo).
// Legge lo stato che il tavolo pubblica su Firebase (nemesis/rooms/<codice>/game) e risponde con gli atti.
// Schede in basso: Azioni, Carte (a tutto schermo, si scorrono), Mappa (mosse da toccare), Scheda, Diario.
// Prova senza rete: telefono.html?prova=<file json con lo stato>&req=azione|muovi|carte|sino&io=0
import { creaRete, RADICE } from './rete.js';
import { MappaTel } from './mappa_tel.js';

const q = new URLSearchParams(location.search);
const codice = String(q.get('s') || '').toUpperCase().replace(/[^A-Z]/g, '');
const $ = (id) => document.getElementById(id);
const app = $('app'), ingresso = $('ingresso'), zoom = $('zoom'), foglio = $('foglio');
let rete = null;
let stato = null;      // ultimo stato del tavolo
let posti = {};        // slot -> {uid, name}
let mio = -1;          // il mio posto (indice del personaggio)
let risposto = '';     // id dell'ultima richiesta a cui ho risposto
let scelte = [];       // carte selezionate in una scelta di carte
let reqVista = '';     // richiesta già vista (per cambiare scheda una volta sola)
let vista = 'carte';   // scheda aperta
let cartaIdx = 0;      // carta mostrata
let foglioRidotto = false;
let mappa = null;
let online = true;

const NOMI_GETTONI = { M: 'munizioni', O: 'ossigeno', K: 'medikit', G: 'granata' };
const STATI = { attivo: '', morto: 'MORTO', lander: 'sul Lander', fuggito: 'FUGGITO', ibernato: 'IBERNATO' };
const FASI = { giocatori: 'Fase dei giocatori', intrusi: 'Fase degli Intrusi', evento: 'Fase Evento', pulizia: 'Pulizia', preparazione: 'Preparazione', fine: 'Fine della partita' };
// icone delle schede disegnate a mano (niente simboli che il font non ha)
const ICONE = {
  azioni: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2"><circle cx="12" cy="12" r="8"/><circle cx="12" cy="12" r="3"/><path d="M12 1v5M12 18v5M1 12h5M18 12h5"/></svg>',
  carte: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2"><rect x="7" y="3" width="12" height="17" rx="2"/><path d="M4 7v12a2 2 0 0 0 2 2h9"/></svg>',
  mappa: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2"><path d="M8 3l-5 3v15l5-3 8 3 5-3V3l-5 3z"/><path d="M8 3v15M16 6v15"/></svg>',
  scheda: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2"><circle cx="12" cy="8" r="4"/><path d="M4 21c1-4 4-6 8-6s7 2 8 6"/></svg>',
  diario: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2"><path d="M5 4h14v16H5z"/><path d="M8 8h8M8 12h8M8 16h5"/></svg>',
};
const NOMI_SCHEDE = { azioni: 'Azioni', carte: 'Carte', mappa: 'Mappa', scheda: 'Scheda', diario: 'Diario' };

function esc(t) { return String(t ?? '').replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c])); }
function img(n) { return `img/carte/${n}.webp`; }
function vibra(ms) { if (navigator.vibrate) navigator.vibrate(ms); }

// ---------------------------------------------------------------- avvio
async function avvia() {
  if (q.get('prova')) return avviaProva();
  if (!codice) { mostraIngresso('<div class="avviso">Manca il codice della stanza: inquadra di nuovo il QR sulla TV.</div>'); return; }
  try {
    rete = creaRete();
    await rete.init();
  } catch (e) {
    mostraIngresso(`<div class="avviso">Non riesco a collegarmi: ${esc(e?.message || e)}</div>`);
    return;
  }
  const host = await rete.get(`${RADICE}/${codice}/host`);
  if (!host) { mostraIngresso(`<div class="avviso">La stanza ${esc(codice)} non esiste (o la partita è finita).</div>`); return; }
  rete.on(`${RADICE}/${codice}/seats`, (v) => {
    posti = v || {};
    if (mio < 0) for (const k of Object.keys(posti)) if (posti[k]?.uid === rete.uid) mio = Number(k);
    if (mio >= 0 && !posti[mio]) mio = -1;
    disegna();
  });
  rete.on(`${RADICE}/${codice}/game`, (v) => {
    if (!v?.d) return;
    try { stato = JSON.parse(v.d); } catch (e) { return; }
    disegna();
  });
  rete.onConnessione = (ok) => { online = ok; aggiornaAvviso(); };
}

// prova senza rete: stato da un file e una richiesta finta
async function avviaProva() {
  stato = await (await fetch(q.get('prova'))).json();
  mio = Number(q.get('io') || 0);
  const p = stato.S.pg[mio];
  const tipo = q.get('req');
  if (tipo === 'azione') {
    stato.req = { id: 'p1', p: mio, tipo: 'azione', giocabili: [0, 2], scegli_obiettivo: true, dati: { opzioni: [
      { id: 'muovi', testo: 'Muoviti', ok: true, costo: 1 }, { id: 'cauto', testo: 'Muoviti con cautela', ok: true, costo: 2 },
      { id: 'sparo', testo: 'Spara', ok: false, costo: 1 }, { id: 'raffica', testo: 'Raffica in un Corridoio', ok: true, costo: 1 },
      { id: 'sicurezza', testo: 'Metti 1 segnalino Sicurezza', ok: true, costo: 1 }, { id: 'stanza', testo: 'Usa la Stanza', ok: true, costo: 2 },
      { id: 'oggetto', testo: 'Usa un Oggetto', ok: true, costo: 1 }, { id: 'tattico', testo: 'Usa la Cintura tattica', ok: true, costo: 1 },
      { id: 'passa', testo: 'Passa', ok: true, costo: 0 }] } };
  } else if (tipo === 'muovi') {
    const op = [];
    for (const k of Object.keys(stato.S.corridoi)) if (k.split('|').includes(p.pos)) op.push({ id: k, corr: k, testo: 'Corridoio verso ' + k.split('|').find((x) => x !== p.pos) });
    stato.req = { id: 'p2', p: mio, tipo: 'opzione', dati: { testo: 'In quale Corridoio ti muovi?', opzioni: op, annulla: true } };
  } else if (tipo === 'carte') {
    stato.req = { id: 'p3', p: mio, tipo: 'carte', dati: { testo: 'Scarta 2 carte per pagare Usa la Stanza', n: 2, min: 2, filtro: p.mano.map((c, j) => j).filter((j) => p.mano[j].k === 'azione') } };
  } else if (tipo === 'sino') {
    stato.req = { id: 'p4', p: mio, tipo: 'si_no', dati: { testo: 'Rilevatore di movimento: il Rumore dà PERICOLO. Scarti 1 carta per ritirare?' } };
  } else if (tipo === 'opzione') {
    stato.req = { id: 'p5', p: mio, tipo: 'opzione', dati: { testo: 'Quale Oggetto usi?', opzioni: [{ id: 'a', testo: 'Kit medico' }, { id: 'b', testo: 'Bombola di ossigeno' }, { id: 'c', testo: 'Torcia' }], annulla: true } };
  }
  if (q.get('vista')) vista = q.get('vista');
  rete = { push: (path, v) => console.log('ATTO', path, JSON.stringify(v)) };
  disegna();
}

function mostraIngresso(html) {
  app.style.display = 'none';
  ingresso.style.display = 'block';
  $('ingresso-c').innerHTML = html;
}

// ---------------------------------------------------------------- scelta del personaggio
function disegnaIngresso() {
  const S = stato.S;
  const liberi = (stato.remoti || []).map((i) => S.pg[i]);
  let h = `<h2>Stanza ${esc(codice)}</h2><div>Il tuo nome:</div>
    <input id="nome" maxlength="20" value="${esc(localStorage.getItem('nemesis_nome') || '')}" placeholder="Marine">
    <h2 style="margin-top:14px">Scegli il tuo personaggio</h2>`;
  if (!liberi.length) h += '<div class="stato">Sulla TV nessun personaggio è impostato come «Telefono / online».</div>';
  for (const p of liberi) {
    const preso = posti[p.i];
    h += `<button class="posto${preso ? ' sec' : ''}" data-i="${p.i}" ${preso ? 'disabled' : ''}>
      <img src="img/ritratti/ritratto_${esc(p.volto || p.id)}.webp" alt=""><span><b>${esc(p.nome)}</b><br>
      <span class="stato">${preso ? 'preso da ' + esc(preso.name) : 'libero'}</span></span></button>`;
  }
  mostraIngresso(h);
  ingresso.querySelectorAll('.posto').forEach((b) => b.addEventListener('click', () => siedi(Number(b.dataset.i))));
}

async function siedi(i) {
  const nome = ($('nome')?.value || '').trim() || 'Marine';
  localStorage.setItem('nemesis_nome', nome);
  try {
    await rete.set(`${RADICE}/${codice}/seats/${i}`, { uid: rete.uid, name: nome, tel: true });
    rete.set(`${RADICE}/${codice}/members/${rete.uid}`, true).catch(() => {});
    mio = i;
    disegna();
  } catch (e) {
    alert('Questo posto è già stato preso.');
  }
}

// ---------------------------------------------------------------- utilità del personaggio
function barraSalute(p, grande) {
  let h = `<div class="salute${grande ? ' grande' : ''}">`;
  for (let k = 0; k < 10; k++) {
    const z = k < 3 ? 0 : k < 6 ? 1 : k < 9 ? 2 : 3;
    const cop = k < 9 && Math.floor(k / 3) < p.ferite.length;
    h += `<div class="z${z}${k === p.salute ? ' mark' : ''}${cop ? ' cop' : ''}"></div>`;
  }
  return h + '</div>';
}
function oggetti(p) {
  const l = [];
  for (const o of p.mani || []) if (o) l.push(o);
  for (const o of (p.sotto || [])) l.push(o);
  for (const o of (p.zaino || [])) l.push(o);
  if (p.armatura) l.push(p.armatura);
  return l;
}
function munizioni(o) {
  if ((o.tratti || []).includes('senza_munizioni') || !(o.tratti || []).includes('distanza')) return '';
  let n = 0;
  for (const g of o.gettoni || []) if (g && g.t === 'M') n += g.v;
  return `Mun. ${n}`;
}
function nomeStanza(k) {
  const st = stato?.S?.stanze?.[k];
  return st ? (window.__STANZE?.[st.def]?.nome || st.def) : 'zona inesplorata';
}

// ---------------------------------------------------------------- disegno generale
function richiestaMia() {
  return stato.req && stato.req.p === mio && String(stato.req.id) !== risposto ? stato.req : null;
}
function opzioniMappa(req) {
  const ev = { stanze: {}, corr: {} };
  if (req?.tipo !== 'opzione') return null;
  let n = 0;
  (req.dati.opzioni || []).forEach((o, k) => {
    if (o.corr) { ev.corr[o.corr] = k; n++; } else if (o.stanza) { ev.stanze[o.stanza] = k; n++; }
  });
  return n ? ev : null;
}

function disegna() {
  if (!stato) return;
  if (mio < 0) { disegnaIngresso(); return; }
  const S = stato.S;
  const p = S.pg[mio];
  if (!p) { mio = -1; disegnaIngresso(); return; }
  ingresso.style.display = 'none';
  app.style.display = 'flex';
  const req = richiestaMia();
  // una richiesta nuova porta alla scheda giusta
  if (!req || String(req.id) !== reqVista) {
    scelte = [];
    foglioRidotto = false;
    if (req) {
      if (req.tipo === 'azione') vista = 'azioni';
      else if (req.tipo === 'carte') vista = 'carte';
      else if (opzioniMappa(req)) vista = 'mappa';
      vibra(40);
    }
    reqVista = req ? String(req.id) : '';
  }
  for (const v of ['azioni', 'carte', 'mappa', 'scheda', 'diario']) $('v-' + v).classList.toggle('on', v === vista);
  disegnaTesta(p, S);
  aggiornaAvviso();
  disegnaSchede(req);
  disegnaAzioni(req, p);
  disegnaCarte(req, p);
  disegnaMappa(req, p);
  disegnaScheda(p, S);
  disegnaDiario(S);
  disegnaFoglio(req);
  if (vista === 'carte') mettiCarta(false);
}

function disegnaTesta(p, S) {
  $('testa').innerHTML = `<img class="volto" src="img/ritratti/ritratto_${esc(p.volto || p.id)}.webp" style="border-color:${esc(p.colore)}" alt="">
    <div class="info"><div class="nome" style="color:${esc(p.colore)}">${esc(p.nome.toUpperCase())}${STATI[p.stato] ? ' - ' + STATI[p.stato] : ''}</div>
    <div class="dati">Ossigeno ${p.oss}/7${p.soffoca ? ' <span class="avviso">SOFFOCA</span>' : ''} - ${esc(nomeStanza(p.pos))}${p.larva ? ' - <span class="avviso">LARVA</span>' : ''}</div>
    ${barraSalute(p, false)}</div>
    <div class="round">ROUND<b>${S.round}</b>di 14</div>`;
  $('testa').onclick = () => { vista = 'scheda'; disegna(); };
}

function aggiornaAvviso() {
  if (!stato || mio < 0) return;
  const S = stato.S;
  const req = richiestaMia();
  const av = $('avviso');
  let t;
  if (S.finita_partita && S.esito?.vivi) {
    const vivo = S.esito.vivi.includes(mio), vince = (S.esito.vincitori || []).includes(mio);
    t = `FINE DELLA MISSIONE - ${vivo ? 'sei sopravvissuto' : 'non ce l\'hai fatta'}${vince ? ' - HAI VINTO!' : ''}`;
  } else if (req) {
    const p = S.pg[mio];
    t = req.tipo === 'azione' ? `TOCCA A TE - azione ${Math.min(2, (p.azioni || 0) + 1)} di 2` : (req.dati?.testo || 'Tocca a te');
  } else {
    const altro = stato.req && stato.req.p !== mio ? S.pg[stato.req.p] : null;
    t = `${FASI[S.fase] || ''}${altro ? ' - tocca a ' + altro.nome : ''}`;
  }
  av.className = req ? 'mio' : '';
  av.innerHTML = esc(t) + (online ? '' : ' <span class="rete">- connessione persa, riprovo...</span>');
}

function disegnaSchede(req) {
  const punto = { azioni: req?.tipo === 'azione', carte: req?.tipo === 'carte' || (req?.tipo === 'azione' && (req.giocabili || []).length > 0), mappa: !!opzioniMappa(req) };
  $('schede').innerHTML = Object.keys(NOMI_SCHEDE).map((k) => `<button data-v="${k}" class="${k === vista ? 'on' : ''}">${ICONE[k]}${NOMI_SCHEDE[k]}${punto[k] ? '<span class="punto"></span>' : ''}</button>`).join('');
  $('schede').querySelectorAll('button').forEach((b) => b.addEventListener('click', () => { vista = b.dataset.v; disegna(); }));
}

// ---------------------------------------------------------------- azioni
function disegnaAzioni(req, p) {
  const box = $('v-azioni');
  let h = '<div class="lista">';
  if (req?.tipo === 'azione') {
    const d = req.dati || {};
    const ng = (req.giocabili || []).length;
    h += '<div class="azioni">';
    h += `<button class="carte" data-vai="carte" ${ng ? '' : 'disabled'}>Gioca una carta<small>${ng ? ng + (ng === 1 ? ' carta giocabile' : ' carte giocabili') : 'nessuna carta giocabile ora'}</small></button>`;
    (d.opzioni || []).forEach((a, k) => {
      if (a.id === 'passa') return;
      h += `<button data-a="${k}" ${a.ok ? '' : 'disabled'}>${esc(a.testo)}<small>${a.costo ? (a.costo === 1 ? '1 carta' : a.costo + ' carte') : 'gratis'}</small></button>`;
    });
    h += '</div>';
    const kp = (d.opzioni || []).findIndex((a) => a.id === 'passa');
    if (kp >= 0) h += `<button class="sec grande" data-a="${kp}">Passa</button>`;
    if (req.scegli_obiettivo && p.obiettivi?.length) {
      h += '<div class="nota" style="margin-top:6px">Puoi scegliere il tuo obiettivo (non conta come azione):</div>';
      p.obiettivi.forEach((o, k) => { h += `<button class="giallo" data-ob="${k}">Tengo l'obiettivo: ${esc(o.nome)}</button>`; });
    }
  } else {
    h += `<div class="vuoto">${req ? 'Rispondi alla domanda qui sotto.' : 'Non è il tuo turno.<br><br>Quando tocca a te, qui trovi tutte le azioni.'}</div>`;
  }
  box.innerHTML = h + '</div>';
  if (req?.tipo !== 'azione') return;
  const d = req.dati || {};
  box.querySelectorAll('[data-a]').forEach((b) => b.addEventListener('click', () => rispondi(req, { id: d.opzioni[Number(b.dataset.a)].id })));
  box.querySelectorAll('[data-ob]').forEach((b) => b.addEventListener('click', () => rispondi(req, { tipo: 'obiettivo', k: Number(b.dataset.ob) })));
  box.querySelector('[data-vai]')?.addEventListener('click', () => {
    vista = 'carte';
    const g = req.giocabili || [];
    if (g.length && !g.includes(cartaIdx)) cartaIdx = g[0];
    disegna();
  });
}

// ---------------------------------------------------------------- carte a tutto schermo
function disegnaCarte(req, p) {
  const box = $('v-carte');
  const tipo = req?.tipo || '';
  const filtro = tipo === 'carte' ? (req.dati.filtro || []) : [];
  const gioc = tipo === 'azione' ? (req.giocabili || []) : [];
  if (cartaIdx >= p.mano.length) cartaIdx = Math.max(0, p.mano.length - 1);
  if (!p.mano.length) {
    box.innerHTML = '<div class="vuoto">Nessuna carta in mano.</div>' + tastiCarte(req, p);
    collegaTastiCarte(req, p);
    return;
  }
  let h = '<div class="scorri">';
  p.mano.forEach((c, j) => {
    let cl = '';
    if (tipo === 'azione') cl = gioc.includes(j) ? 'ok' : 'no';
    if (tipo === 'carte') cl = scelte.includes(j) ? 'sel' : (filtro.includes(j) ? 'ok' : 'no');
    // il testo è già sulla carta: sotto solo l'avviso per le Contaminazioni
    const tx = c.k === 'azione' ? '' : '<div class="testo">Contaminazione: non si può scartare per pagare le azioni.</div>';
    h += `<div class="slide ${cl}" data-j="${j}"><div class="cimg"><img src="${img(c.img)}" alt=""><div class="cornice"></div>${scelte.includes(j) ? '<div class="bollo">SCARTATA</div>' : ''}</div>${tx}</div>`;
  });
  h += '</div><div class="punti">' + p.mano.map((c, j) => `<span class="${j === cartaIdx ? 'on' : ''}${gioc.includes(j) || filtro.includes(j) ? ' ok' : ''}"></span>`).join('') + '</div>';
  box.innerHTML = h + tastiCarte(req, p);
  const sc = box.querySelector('.scorri');
  let timer = 0;
  sc.addEventListener('scroll', () => {
    clearTimeout(timer);
    timer = setTimeout(() => {
      const j = Math.round(sc.scrollLeft / Math.max(1, sc.clientWidth));
      if (j !== cartaIdx) { cartaIdx = j; aggiornaTastiCarte(req, p); }
    }, 60);
  });
  box.querySelectorAll('.slide .cimg').forEach((im) => im.addEventListener('click', () => {
    const c = p.mano[cartaIdx];
    mostra(c.img, c.nome || 'Contaminazione', c.testo || '');
  }));
  collegaTastiCarte(req, p);
}

function tastiCarte(req, p) {
  const j = cartaIdx;
  const c = p.mano[j];
  if (req?.tipo === 'azione') {
    const ok = (req.giocabili || []).includes(j);
    return `<div class="tasti"><button class="grande" id="t-gioca" ${ok ? '' : 'disabled'}>${ok ? 'GIOCA QUESTA CARTA' : 'Non giocabile ora'}</button><button class="sec grande" id="t-azioni">Altre azioni</button></div>`;
  }
  if (req?.tipo === 'carte') {
    const d = req.dati || {};
    const n = d.n ?? 1, mn = d.min ?? n;
    const ok = (d.filtro || []).includes(j);
    const sel = scelte.includes(j);
    const conf = scelte.length >= mn && scelte.length <= n;
    return `<div class="tasti"><button class="grande ${sel ? 'sec' : 'giallo'}" id="t-scarta" ${ok && c ? '' : 'disabled'}>${sel ? 'NON SCARTARE' : 'SCARTA QUESTA'}</button>
      <button class="grande" id="t-conferma" ${conf ? '' : 'disabled'}>CONFERMA (${scelte.length}/${n})</button></div>
      <div class="tasti uno" style="padding-top:0">${mn === 0 ? '<button class="sec" id="t-nulla">Non scartare niente</button>' : '<button class="sec" id="t-annulla">Annulla</button>'}</div>`;
  }
  return '<div class="tasti uno"><button class="sec" id="t-zoom">Ingrandisci la carta</button></div>';
}
function aggiornaTastiCarte(req, p) {
  const box = $('v-carte');
  box.querySelector('.tasti')?.parentNode && box.querySelectorAll('.tasti').forEach((t) => t.remove());
  box.insertAdjacentHTML('beforeend', tastiCarte(req, p));
  box.querySelectorAll('.punti span').forEach((s, j) => s.classList.toggle('on', j === cartaIdx));
  collegaTastiCarte(req, p);
}
function collegaTastiCarte(req, p) {
  const c = p.mano[cartaIdx];
  $('t-gioca')?.addEventListener('click', () => rispondi(req, { tipo: 'carta', carta: cartaIdx }));
  $('t-azioni')?.addEventListener('click', () => { vista = 'azioni'; disegna(); });
  $('t-zoom')?.addEventListener('click', () => c && mostra(c.img, c.nome || 'Contaminazione', c.testo || ''));
  $('t-scarta')?.addEventListener('click', () => {
    const j = cartaIdx;
    if (scelte.includes(j)) scelte = scelte.filter((x) => x !== j);
    else {
      const n = req.dati.n ?? 1;
      if (scelte.length >= n) scelte.shift();
      scelte.push(j);
      // passa da solo alla prossima carta scartabile
      const f = req.dati.filtro || [];
      const prossima = f.find((x) => x > j && !scelte.includes(x)) ?? f.find((x) => !scelte.includes(x));
      if (prossima !== undefined && scelte.length < n) cartaIdx = prossima;
    }
    vibra(20);
    disegna();
  });
  $('t-conferma')?.addEventListener('click', () => rispondi(req, scelte.slice()));
  $('t-nulla')?.addEventListener('click', () => rispondi(req, []));
  $('t-annulla')?.addEventListener('click', () => rispondi(req, null));
}
// porta la striscia sulla carta cartaIdx (senza animazione quando si ridisegna)
function adattaCornici() {
  $('v-carte').querySelectorAll('.cimg').forEach((box) => {
    const im = box.querySelector('img'), co = box.querySelector('.cornice');
    if (!im || !co) return;
    const fai = () => {
      const W = box.clientWidth, H = box.clientHeight, r = (im.naturalWidth || 5) / (im.naturalHeight || 7);
      const w = Math.min(W, H * r), h = w / r;
      Object.assign(co.style, { width: w + 'px', height: h + 'px', left: (W - w) / 2 + 'px', top: (H - h) / 2 + 'px' });
    };
    if (im.complete) fai(); else im.addEventListener('load', fai, { once: true });
  });
}
function mettiCarta(liscio) {
  adattaCornici();
  const sc = $('v-carte').querySelector('.scorri');
  if (sc) sc.scrollTo({ left: cartaIdx * sc.clientWidth, behavior: liscio ? 'smooth' : 'instant' });
}

// ---------------------------------------------------------------- mappa
function disegnaMappa(req, p) {
  if (!mappa) {
    mappa = new MappaTel($('mappa'));
    $('mappa').insertAdjacentHTML('beforeend', '<button class="sec centra" id="centra">Centra</button><div class="leg" id="leg-mappa"></div>');
    $('centra').addEventListener('click', () => mappa.inquadra(mio, true));
  }
  const ev = opzioniMappa(req) || {};
  mappa.onTocca = (k) => { const o = req?.dati?.opzioni?.[k]; if (o) rispondi(req, o.id); };
  if (vista === 'mappa' || !mappa.t) mappa.disegna(stato.S, mio, ev);
  else mappa._daRifare = true;
  $('leg-mappa').textContent = opzioniMappa(req) ? 'Tocca un corridoio o una stanza che lampeggia' : 'Trascina per spostare, pizzica per ingrandire';
  const box = $('scelte-mappa');
  if (!opzioniMappa(req)) { box.style.display = 'none'; return; }
  const d = req.dati;
  let h = `<div class="domanda">${esc(d.testo)}</div>`;
  d.opzioni.forEach((o, k) => { h += `<button data-o="${k}">${o.corr || o.stanza ? `<b style="color:var(--giallo)">${k + 1}</b> - ` : ''}${esc(o.testo)}</button>`; });
  if (d.annulla) h += '<button class="sec" data-o="-1">Annulla</button>';
  box.innerHTML = h;
  box.style.display = 'flex';
  box.querySelectorAll('[data-o]').forEach((b) => b.addEventListener('click', () => {
    const k = Number(b.dataset.o);
    rispondi(req, k < 0 ? null : d.opzioni[k].id);
  }));
}

// ---------------------------------------------------------------- scheda del personaggio
function disegnaScheda(p, S) {
  let h = '<div class="lista">';
  h += `<div class="blocco"><h3>${esc(p.nome)} - Salute</h3>${barraSalute(p, true)}
    <div class="nota" style="text-align:left;margin-top:6px">Ossigeno ${p.oss}/7 - Mazzo ${p.mazzo.length} - Scarti ${p.scarti.length}${p.dati ? ' - Dati' : ''}${p.uova ? ' - Uova ' + p.uova : ''}${p.connessione ? ' - Connessione' : ''}</div></div>`;
  h += '<div class="blocco"><h3>Equipaggiamento</h3><div class="oggetti">';
  const ogg = oggetti(p);
  for (const o of ogg) {
    const m = munizioni(o);
    h += `<div class="o"><img src="${img(o.img)}" data-z="${esc(o.img)}" data-n="${esc(o.nome)}" data-t="${esc(o.testo)}" alt="">${o.guasto ? '<span class="et g">GUASTO</span>' : (m ? `<span class="et">${m}</span>` : '')}</div>`;
  }
  if (!ogg.length) h += '<div class="nota">Nessun oggetto.</div>';
  h += '</div><h3 style="margin-top:10px">Cintura tattica</h3><div class="cintura">';
  for (const g of p.cintura) {
    if (!g) { h += '<span></span>'; continue; }
    const n = g.t === 'M' && g.v === 1 ? 'munizioni_mezze' : NOMI_GETTONI[g.t];
    h += `<img src="img/${n}.webp" alt="">`;
  }
  h += '</div></div>';
  if (p.ferite.length) {
    h += '<div class="blocco"><h3>Ferite gravi</h3><div class="oggetti tre">';
    for (const f of p.ferite) h += `<div class="o"><img src="${img(f.img)}" data-z="${esc(f.img)}" data-n="${esc(f.nome)}" data-t="${esc(f.testo)}" alt=""></div>`;
    h += '</div></div>';
  }
  if (S.modo !== 'coop' && p.obiettivi?.length) {
    h += '<div class="blocco"><h3>Obiettivi</h3><div class="oggetti tre">';
    p.obiettivi.forEach((o, k) => { h += `<div class="o"><img style="${p.scelto >= 0 && p.scelto !== k ? 'opacity:.35' : ''}" src="${img(o.img)}" data-z="${esc(o.img)}" data-n="${esc(o.nome)}" data-t="${esc(o.testo)}" alt=""></div>`; });
    h += '</div></div>';
  }
  $('v-scheda').innerHTML = h + '</div>';
  $('v-scheda').querySelectorAll('[data-z]').forEach((e) => e.addEventListener('click', () => mostra(e.dataset.z, e.dataset.n, e.dataset.t)));
}

function disegnaDiario(S) {
  $('v-diario').innerHTML = '<div class="lista diario">' + (S.diario || []).slice(-40).reverse().map((r) => `<div>${esc(r.t)}</div>`).join('') + '</div>';
}

// ---------------------------------------------------------------- domande (opzioni, sì/no)
function disegnaFoglio(req) {
  const mostraF = req && (req.tipo === 'si_no' || (req.tipo === 'opzione' && !opzioniMappa(req)));
  foglio.classList.toggle('on', !!mostraF);
  foglio.classList.toggle('ridotto', foglioRidotto);
  if (!mostraF) { foglio.innerHTML = ''; return; }
  const d = req.dati || {};
  let h = `<button class="mini" id="f-riduci">${foglioRidotto ? 'Mostra la domanda' : 'Nascondi per guardare'}</button><div class="domanda">${esc(d.testo)}</div>`;
  if (req.tipo === 'si_no') h += '<div class="riga2"><button class="grande" data-sn="1">Sì</button><button class="sec grande" data-sn="0">No</button></div>';
  else {
    h += '<div class="opz">';
    (d.opzioni || []).forEach((o, k) => { h += `<button data-o="${k}">${esc(o.testo)}</button>`; });
    if (d.annulla) h += '<button class="sec" data-o="-1">Annulla</button>';
    h += '</div>';
  }
  foglio.innerHTML = h;
  $('f-riduci').addEventListener('click', () => { foglioRidotto = !foglioRidotto; disegnaFoglio(req); });
  foglio.querySelectorAll('[data-sn]').forEach((b) => b.addEventListener('click', () => rispondi(req, b.dataset.sn === '1')));
  foglio.querySelectorAll('[data-o]').forEach((b) => b.addEventListener('click', () => {
    const k = Number(b.dataset.o);
    rispondi(req, k < 0 ? null : d.opzioni[k].id);
  }));
}

function rispondi(req, v) {
  risposto = String(req.id);
  rete.push(`${RADICE}/${codice}/acts`, { s: mio, k: 'r', v: JSON.stringify({ id: String(req.id), v }) });
  vibra(30);
  disegna();
}

function mostra(n, nome, testo) {
  zoom.innerHTML = `<img src="${img(n)}" alt=""><div><b style="color:var(--giallo)">${esc(nome)}</b><br>${esc(testo)}</div><button>Chiudi</button>`;
  zoom.style.display = 'flex';
}
zoom.addEventListener('click', () => { zoom.style.display = 'none'; });
window.addEventListener('resize', () => { if (stato && mio >= 0) { disegna(); } });

import('./stanze_dati.js').then((m) => { window.__STANZE = m.STANZE; if (stato) disegna(); });
avvia();

// Pagina del telefono: il giocatore sceglie il suo personaggio e decide da qui (la mappa resta sulla TV).
// Legge lo stato che il tavolo pubblica su Firebase (nemesis/rooms/<codice>/game) e risponde con gli atti.
import { creaRete, RADICE } from './rete.js';

const q = new URLSearchParams(location.search);
const codice = String(q.get('s') || '').toUpperCase().replace(/[^A-Z]/g, '');
const app = document.getElementById('app');
const zoom = document.getElementById('zoom');
let rete = null;
let stato = null;      // ultimo stato del tavolo
let posti = {};        // slot -> {uid, name}
let mio = -1;          // il mio posto (indice del personaggio)
let risposto = '';     // id dell'ultima richiesta a cui ho risposto
let scelte = [];       // carte selezionate in una scelta di carte
let reqVista = '';

const NOMI_GETTONI = { M: 'munizioni', O: 'ossigeno', K: 'medikit', G: 'granata' };
const STATI = { attivo: '', morto: 'MORTO', lander: 'sul Lander', fuggito: 'FUGGITO', ibernato: 'IBERNATO' };

function esc(t) { return String(t ?? '').replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c])); }
function img(n) { return `img/carte/${n}.webp`; }

async function avvia() {
  if (!codice) { app.innerHTML = '<div class="pann">Manca il codice della stanza: inquadra di nuovo il QR sulla TV.</div>'; return; }
  try {
    rete = creaRete();
    await rete.init();
  } catch (e) {
    app.innerHTML = `<div class="pann avviso">Non riesco a collegarmi: ${esc(e?.message || e)}</div>`;
    return;
  }
  const host = await rete.get(`${RADICE}/${codice}/host`);
  if (!host) { app.innerHTML = `<div class="pann avviso">La stanza ${esc(codice)} non esiste (o la partita è finita).</div>`; return; }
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
  rete.onConnessione = (ok) => { const s = document.getElementById('rete'); if (s) s.textContent = ok ? '' : 'Connessione persa: riprovo...'; };
}

// ---------------------------------------------------------------- scelta del personaggio
function disegnaIngresso() {
  const S = stato.S;
  const liberi = (stato.remoti || []).map((i) => S.pg[i]);
  let h = `<div class="pann"><h2>Stanza ${esc(codice)}</h2><div>Il tuo nome:</div>
    <input id="nome" maxlength="20" value="${esc(localStorage.getItem('nemesis_nome') || '')}" placeholder="Marine">
    <h2 style="margin-top:14px">Scegli il tuo personaggio</h2>`;
  if (!liberi.length) h += '<div class="stato">Sulla TV nessun personaggio è impostato come «Telefono / online».</div>';
  for (const p of liberi) {
    const preso = posti[p.i];
    h += `<button class="posto${preso ? ' sec' : ''}" data-i="${p.i}" ${preso ? 'disabled' : ''}>
      <img src="img/ritratti/ritratto_${esc(p.volto || p.id)}.webp" alt=""><span><b>${esc(p.nome)}</b><br>
      <span class="stato">${preso ? 'preso da ' + esc(preso.name) : 'libero'}</span></span></button>`;
  }
  h += '</div>';
  app.innerHTML = h;
  app.querySelectorAll('.posto').forEach((b) => b.addEventListener('click', () => siedi(Number(b.dataset.i))));
}

async function siedi(i) {
  let nome = (document.getElementById('nome')?.value || '').trim() || 'Marine';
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

// ---------------------------------------------------------------- personaggio
function barraSalute(p) {
  let h = '<div class="salute">';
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

function munizioni(p, o) {
  if ((o.tratti || []).includes('senza_munizioni') || !(o.tratti || []).includes('distanza')) return '';
  let n = 0;
  for (const g of o.gettoni || []) if (g && g.t === 'M') n += g.v;
  return `Mun. ${n}`;
}

function cartaHtml(c, j, classe) {
  const tx = c.k === 'azione' ? `<b>${esc(c.nome)}</b>${esc(c.testo)}` : '<b>CONTAMINAZIONE</b>Non si può scartare per pagare.';
  return `<div class="carta ${classe}" data-j="${j}"><img src="${img(c.img)}" alt=""><div class="tx">${tx}</div></div>`;
}

function disegna() {
  if (!stato) return;
  if (mio < 0) { disegnaIngresso(); return; }
  const S = stato.S;
  const p = S.pg[mio];
  if (!p) { mio = -1; disegnaIngresso(); return; }
  const req = stato.req && stato.req.p === mio && String(stato.req.id) !== risposto ? stato.req : null;
  if (!req || String(req.id) !== reqVista) { scelte = []; reqVista = req ? String(req.id) : ''; }
  let h = '<div id="rete" class="avviso"></div>';

  // richiesta in corso
  if (req) h += richiestaHtml(req, p);
  else {
    const altro = stato.req && stato.req.p !== mio ? S.pg[stato.req.p] : null;
    const fasi = { giocatori: 'Fase dei giocatori', intrusi: 'Fase degli Intrusi', evento: 'Fase Evento', pulizia: 'Pulizia', preparazione: 'Preparazione', fine: 'Fine della partita' };
    h += `<div class="pann stato">Round ${S.round}/14 - ${esc(fasi[S.fase] || '')}${altro ? ' - tocca a ' + esc(altro.nome) : ''}</div>`;
  }
  if (S.finita_partita && S.esito && S.esito.vivi) {
    const vivo = S.esito.vivi.includes(mio);
    const vince = (S.esito.vincitori || []).includes(mio);
    h += `<div class="pann"><h2>FINE DELLA MISSIONE</h2>${vivo ? 'Sei sopravvissuto.' : 'Non ce l\'hai fatta.'} ${vince ? '<b style="color:var(--giallo)">HAI VINTO!</b>' : ''}</div>`;
  }

  // scheda
  h += `<div class="pann"><div class="testa"><img src="img/ritratti/ritratto_${esc(p.volto || p.id)}.webp" alt="" style="border-color:${esc(p.colore)}">
    <div><div class="nome" style="color:${esc(p.colore)}">${esc(p.nome.toUpperCase())} ${STATI[p.stato] ? '- ' + STATI[p.stato] : ''}</div>
    <div class="stato">Ossigeno ${p.oss}/7${p.soffoca ? ' <span class="avviso">SOFFOCA!</span>' : ''} - Mazzo ${p.mazzo.length} - Scarti ${p.scarti.length}
    ${p.larva ? ' - <span class="avviso">LARVA</span>' : ''}${p.dati ? ' - Dati' : ''}${p.connessione ? ' - Connessione' : ''}${p.uova ? ' - Uova ' + p.uova : ''}</div></div></div>
    ${barraSalute(p)}
    <div class="riga">`;
  for (const o of oggetti(p)) {
    const m = munizioni(p, o);
    h += `<span style="position:relative"><img class="ogg${o.tipo === 'pesante' ? '' : ' v'}" src="${img(o.img)}" data-z="${esc(o.img)}" data-n="${esc(o.nome)}" data-t="${esc(o.testo)}" alt="">
      ${m || o.guasto ? `<span style="position:absolute;left:3px;top:2px;font-size:12px;background:#000a;padding:1px 3px;color:${o.guasto ? 'var(--rosso)' : 'var(--giallo)'}">${o.guasto ? 'GUASTO' : m}</span>` : ''}</span>`;
  }
  for (const f of p.ferite) h += `<img class="ogg v" src="${img(f.img)}" data-z="${esc(f.img)}" data-n="${esc(f.nome)}" data-t="${esc(f.testo)}" alt="">`;
  h += '</div><div class="riga" style="margin-top:6px">Cintura:';
  for (const g of p.cintura) {
    if (!g) { h += '<span style="width:34px;height:34px;border:1px dashed #3a5a52;border-radius:50%;display:inline-block"></span>'; continue; }
    const n = g.t === 'M' && g.v === 1 ? 'munizioni_mezze' : NOMI_GETTONI[g.t];
    h += `<img src="img/${n}.webp" style="width:36px;height:36px" alt="">`;
  }
  h += '</div>';
  if (S.modo !== 'coop' && p.obiettivi?.length) {
    h += '<div class="riga" style="margin-top:6px">';
    p.obiettivi.forEach((o, k) => { h += `<img class="ogg v" style="${p.scelto >= 0 && p.scelto !== k ? 'opacity:.35' : ''}" src="${img(o.img)}" data-z="${esc(o.img)}" data-n="${esc(o.nome)}" data-t="${esc(o.testo)}" alt="">`; });
    h += '</div>';
  }
  h += '</div>';

  // mano
  const tipo = req?.tipo || '';
  const filtro = tipo === 'carte' ? (req.dati.filtro || []) : [];
  const gioc = tipo === 'azione' ? (req.giocabili || []) : [];
  h += '<div class="pann"><h2>La tua mano</h2><div class="mano">';
  p.mano.forEach((c, j) => {
    let cl = '';
    if (tipo === 'azione') cl = gioc.includes(j) ? 'ok' : 'no';
    if (tipo === 'carte') cl = scelte.includes(j) ? 'sel' : (filtro.includes(j) ? 'ok' : 'no');
    h += cartaHtml(c, j, cl);
  });
  if (!p.mano.length) h += '<div class="stato">Nessuna carta in mano.</div>';
  h += '</div></div>';

  // diario
  h += '<div class="pann diario">' + (S.diario || []).slice(-7).reverse().map((r) => `<div>${esc(r.t)}</div>`).join('') + '</div>';
  app.innerHTML = h;
  collega(req, p);
}

function richiestaHtml(req, p) {
  const d = req.dati || {};
  let h = '<div class="pann" id="richiesta">';
  if (req.tipo === 'azione') {
    h += `<div class="domanda">Tocca a te: tocca una carta verde o scegli un'azione (fatte ${p.azioni}/2).</div><div class="griglia">`;
    (d.opzioni || []).forEach((a, k) => {
      h += `<button data-a="${k}" ${a.ok ? '' : 'disabled'}>${esc(a.testo)}${a.costo ? ` <small>(${a.costo} carte)</small>` : ''}</button>`;
    });
    h += '</div>';
    if (req.scegli_obiettivo) {
      h += '<div class="opz" style="margin-top:8px">';
      p.obiettivi.forEach((o, k) => { h += `<button class="sec" data-ob="${k}">Scegli l'obiettivo: ${esc(o.nome)}</button>`; });
      h += '</div>';
    }
  } else if (req.tipo === 'opzione') {
    h += `<div class="domanda">${esc(d.testo)}</div><div class="opz">`;
    (d.opzioni || []).forEach((o, k) => { h += `<button data-o="${k}">${esc(o.testo)}</button>`; });
    if (d.annulla) h += '<button class="sec" data-o="-1">Annulla</button>';
    h += '</div>';
  } else if (req.tipo === 'si_no') {
    h += `<div class="domanda">${esc(d.testo)}</div><div class="griglia"><button data-sn="1">Sì</button><button class="sec" data-sn="0">No</button></div>`;
  } else if (req.tipo === 'carte') {
    const n = d.n ?? 1;
    const mn = d.min ?? n;
    h += `<div class="domanda">${esc(d.testo)}</div><div class="stato">Tocca le carte nella mano qui sotto.</div><div class="griglia" style="margin-top:8px">
      <button id="conferma" ${scelte.length < mn || scelte.length > n ? 'disabled' : ''}>Conferma (${scelte.length})</button>
      ${mn === 0 ? '<button class="sec" data-nulla="1">Non scartare niente</button>' : '<button class="sec" data-annulla="1">Annulla</button>'}</div>`;
  }
  return h + '</div>';
}

function rispondi(req, v) {
  risposto = String(req.id);
  rete.push(`${RADICE}/${codice}/acts`, { s: mio, k: 'r', v: JSON.stringify({ id: String(req.id), v }) });
  if (navigator.vibrate) navigator.vibrate(30);
  disegna();
}

function collega(req, p) {
  app.querySelectorAll('[data-z]').forEach((e) => e.addEventListener('click', () => mostra(e.dataset.z, e.dataset.n, e.dataset.t)));
  app.querySelectorAll('.carta').forEach((e) => e.addEventListener('click', () => {
    const j = Number(e.dataset.j);
    const c = p.mano[j];
    if (req?.tipo === 'azione' && (req.giocabili || []).includes(j)) { rispondi(req, { tipo: 'carta', carta: j }); return; }
    if (req?.tipo === 'carte' && (req.dati.filtro || []).includes(j)) {
      if (scelte.includes(j)) scelte = scelte.filter((x) => x !== j); else scelte.push(j);
      disegna();
      return;
    }
    mostra(c.img, c.nome || 'Contaminazione', c.testo || '');
  }));
  if (!req) return;
  const d = req.dati || {};
  app.querySelectorAll('[data-a]').forEach((b) => b.addEventListener('click', () => rispondi(req, { id: d.opzioni[Number(b.dataset.a)].id })));
  app.querySelectorAll('[data-ob]').forEach((b) => b.addEventListener('click', () => rispondi(req, { tipo: 'obiettivo', k: Number(b.dataset.ob) })));
  app.querySelectorAll('[data-o]').forEach((b) => b.addEventListener('click', () => {
    const k = Number(b.dataset.o);
    rispondi(req, k < 0 ? null : d.opzioni[k].id);
  }));
  app.querySelectorAll('[data-sn]').forEach((b) => b.addEventListener('click', () => rispondi(req, b.dataset.sn === '1')));
  document.getElementById('conferma')?.addEventListener('click', () => rispondi(req, scelte.slice()));
  app.querySelector('[data-nulla]')?.addEventListener('click', () => rispondi(req, []));
  app.querySelector('[data-annulla]')?.addEventListener('click', () => rispondi(req, null));
}

function mostra(n, nome, testo) {
  zoom.innerHTML = `<img src="${img(n)}" alt=""><div><b style="color:var(--giallo)">${esc(nome)}</b><br>${esc(testo)}</div><button>Chiudi</button>`;
  zoom.style.display = 'flex';
}
zoom.addEventListener('click', () => { zoom.style.display = 'none'; });

avvia();

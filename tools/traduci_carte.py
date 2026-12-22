#!/usr/bin/env python3
"""Ricompone le carte originali con il testo in italiano.

Per ogni carta: trova le scritte inglesi (pixel chiari) nelle zone di testo, le cancella con
l'inpainting di OpenCV e scrive al loro posto il nome e il testo italiani presi da dati/carte.json,
con il font Exo 2 del gioco. Le carte tradotte vanno in assets/carte_it/ (stesso nome file).

Uso: python3 tools/traduci_carte.py [prefisso ...]   (senza argomenti: tutte)
"""
import json, os, re, sys
import numpy as np
import cv2
from PIL import Image, ImageDraw, ImageFont

R = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(R, 'assets', 'carte')
DST = os.path.join(R, 'assets', 'carte_it')
FONT = os.path.join(R, 'assets', 'font', 'Exo2.ttf')
os.makedirs(DST, exist_ok=True)

_cache = {}
def font(dim, peso='Medium'):
    k = (int(dim), peso)
    if k not in _cache:
        f = ImageFont.truetype(FONT, int(dim))
        f.set_variation_by_name(peso)
        _cache[k] = f
    return _cache[k]

# ---------------------------------------------------------------- maschere

def maschera(arr, box, modo='bianco', soglia=175):
    """pixel di testo dentro box (x0,y0,x1,y1 in pixel). modo: bianco, giallo, chiaro, colore"""
    x0, y0, x1, y1 = [int(v) for v in box]
    h, w = arr.shape[:2]
    x0, y0, x1, y1 = max(0, x0), max(0, y0), min(w, x1), min(h, y1)
    sub = arr[y0:y1, x0:x1].astype(np.int16)
    mn = sub.min(axis=2); mx = sub.max(axis=2)
    r, g, b = sub[..., 0], sub[..., 1], sub[..., 2]
    if modo == 'bianco':
        m = (mn > soglia) & (mx - mn < 70)
    elif modo == 'giallo':
        m = (r > 170) & (g > 120) & (b < 140) & (r - b > 70)
    elif modo == 'chiaro':
        m = mx > soglia
    else:   # testo: bianco o giallo
        m = (mn > soglia) & (mx - mn < 70) | ((r > 170) & (g > 120) & (b < 140) & (r - b > 70))
    out = np.zeros((h, w), np.uint8)
    out[y0:y1, x0:x1] = m.astype(np.uint8) * 255
    return out

def cancella(arr, m, raggio=6, espandi=3):
    if m.max() == 0:
        return arr
    k = np.ones((espandi * 2 + 1, espandi * 2 + 1), np.uint8)
    m = cv2.dilate(m, k)
    bgr = cv2.cvtColor(arr, cv2.COLOR_RGB2BGR)
    bgr = cv2.inpaint(bgr, m, raggio, cv2.INPAINT_TELEA)
    return cv2.cvtColor(bgr, cv2.COLOR_BGR2RGB)

def scuro(arr, box, forza=0.55):
    """scurisce una zona (per rendere leggibile il testo sopra disegni chiari)"""
    x0, y0, x1, y1 = [int(v) for v in box]
    arr[y0:y1, x0:x1] = (arr[y0:y1, x0:x1].astype(np.float32) * (1 - forza)).astype(np.uint8)
    return arr

def righe_testo(m, box):
    """bande orizzontali (y0,y1) occupate da pixel di testo dentro box"""
    x0, y0, x1, y1 = [int(v) for v in box]
    prof = (m[y0:y1, x0:x1] > 0).sum(axis=1)
    bande = []
    dentro = False
    for i, v in enumerate(prof):
        if v > 1 and not dentro:
            dentro = True; s = i
        elif v <= 1 and dentro:
            dentro = False; bande.append((y0 + s, y0 + i))
    if dentro:
        bande.append((y0 + s, y1))
    return bande

def bbox(m, box=None):
    if box is not None:
        x0, y0, x1, y1 = [int(v) for v in box]
        mm = np.zeros_like(m); mm[y0:y1, x0:x1] = m[y0:y1, x0:x1]; m = mm
    ys, xs = np.nonzero(m)
    if len(xs) == 0:
        return None
    return (xs.min(), ys.min(), xs.max(), ys.max())

# ---------------------------------------------------------------- scrittura

PAROLE_FORTI = {'OPPURE', 'E', 'O'}

def a_capo(d, testo, f, larg):
    righe = []
    for par in testo.split('\n'):
        parole = par.split(' ')
        cur = ''
        for p in parole:
            prova = (cur + ' ' + p).strip()
            if d.textlength(prova, font=f) <= larg or cur == '':
                cur = prova
            else:
                righe.append(cur); cur = p
        righe.append(cur)
    return righe

def prepara_testo(t):
    t = t.replace('[!]', '(!)')
    # OPPURE su una riga a sé, come nelle carte originali ("OR")
    t = re.sub(r'\s*\bOPPURE\b[\s,]*', '\nOPPURE\n', t)
    return t.strip()

def scrivi(img, box, testo, dmax, dmin=11, col=(240, 240, 240), peso='Medium', allinea='c', interl=1.18,
           ombra=True, maiuscolo=False, verticale='c', spazio_lett=0):
    if not testo:
        return
    if maiuscolo:
        testo = testo.upper()
    d = ImageDraw.Draw(img)
    x0, y0, x1, y1 = box
    larg, alt = x1 - x0, y1 - y0
    dim = dmax
    while True:
        f = font(dim, peso)
        righe = a_capo(d, testo, f, larg)
        lh = dim * interl
        if (len(righe) * lh <= alt and all(d.textlength(r, font=f) <= larg for r in righe)) or dim <= dmin:
            break
        dim -= 1
    tot = len(righe) * lh
    y = y0 + ((alt - tot) / 2 if verticale == 'c' else (0 if verticale == 'a' else alt - tot))
    for r in righe:
        forte = r.strip() in PAROLE_FORTI
        ff = font(dim * (1.05 if forte else 1), 'Bold' if forte else peso)
        tw = d.textlength(r, font=ff)
        x = x0 + ((larg - tw) / 2 if allinea == 'c' else 0)
        if ombra:
            d.text((x + 1, y + 1 + dim * 0.05), r, font=ff, fill=(0, 0, 0))
            d.text((x + 2, y + 2 + dim * 0.05), r, font=ff, fill=(0, 0, 0))
        d.text((x, y + dim * 0.05), r, font=ff, fill=col)
        y += lh
    return dim

def scrivi_spaziato(img, centro, testo, dim, col, peso='SemiBold', spazio=0.25, larg_max=None):
    d = ImageDraw.Draw(img)
    while True:
        f = font(dim, peso)
        lw = [d.textlength(ch, font=f) for ch in testo]
        tot = sum(lw) + dim * spazio * (len(testo) - 1)
        if larg_max is None or tot <= larg_max or dim <= 10:
            break
        dim -= 1
    x = centro[0] - tot / 2
    y = centro[1] - dim * 0.62
    for ch, w in zip(testo, lw):
        d.text((x, y), ch, font=f, fill=col)
        x += w + dim * spazio

def colore_medio(arr, m):
    px = arr[m > 0]
    if len(px) == 0:
        return (200, 200, 200)
    # i pixel più luminosi danno il colore pieno della scritta
    lum = px.sum(axis=1)
    sel = px[lum >= np.percentile(lum, 60)]
    return tuple(int(v) for v in np.median(sel, axis=0))

# ---------------------------------------------------------------- dati

D = json.load(open(os.path.join(R, 'dati', 'carte.json'), encoding='utf-8'))
PERS = {p['id']: p['nome'] for p in D['personaggi']}
CARTE = {}
def raccogli(x):
    if isinstance(x, dict):
        if isinstance(x.get('img'), str) and ('testo' in x or 'nome' in x or 'princ' in x):
            CARTE.setdefault(x['img'], x)
        for v in x.values():
            raccogli(v)
    elif isinstance(x, list):
        for v in x:
            raccogli(v)
raccogli(D)
for k in range(40):
    CARTE.setdefault('contaminazione_%02d' % k, {'img': 'contaminazione_%02d' % k, 'nome': 'Contaminazione'})
for a in D['attacchi']:
    b = int(a['img'].split('_')[1])
    for k in range(a.get('n', 1)):
        CARTE.setdefault('attacco_%02d' % (b + k), a)
for o in D['obiettivi_missione'] + D['obiettivi_privati']:
    for im in o.get('imgs', []):
        CARTE.setdefault(im, o)
ORIG = {o['id']: o['nome'] for o in D.get('origini_appaltatore', [])}

# ---------------------------------------------------------------- tipi di carta

def pannello_reazione(arr):
    """riquadro bianco della Reazione: (bbox, maschera piena del riquadro+linguetta) o None"""
    h, w = arr.shape[:2]
    y0 = int(0.5 * h); y1 = int(0.95 * h)
    sub = arr[y0:y1].astype(np.int16)
    bianco = ((sub.min(axis=2) > 205)).astype(np.uint8)
    chiuso = cv2.morphologyEx(bianco, cv2.MORPH_CLOSE, np.ones((25, 25), np.uint8))
    n, lab, st, _ = cv2.connectedComponentsWithStats(chiuso)
    if n < 2:
        return None
    k = 1 + int(np.argmax(st[1:, cv2.CC_STAT_AREA]))
    if st[k, cv2.CC_STAT_AREA] < 0.05 * w * h:
        return None
    reg = (lab == k).astype(np.uint8)
    # riempi i buchi (le lettere)
    cnt, _ = cv2.findContours(reg, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)
    piena = np.zeros_like(reg)
    cv2.drawContours(piena, cnt, -1, 1, -1)
    piena = cv2.erode(piena, np.ones((7, 7), np.uint8))
    m = np.zeros((h, w), np.uint8); m[y0:y1] = piena
    # rettangolo del testo: le colonne a destra della linguetta, righe dove è pieno
    righe = np.nonzero(m.sum(axis=1) > 0.5 * w)[0]
    if len(righe) == 0:
        return None
    cols = np.nonzero(m[righe].mean(axis=0) > 0.6)[0]
    if len(cols) == 0:
        return None
    return (int(cols.min()), int(righe.min()), int(cols.max()), int(righe.max())), m

def titolo_azione(arr):
    h, w = arr.shape[:2]
    box = (0.16 * w, 0.28 * h, 0.84 * w, 0.76 * h)
    mt = maschera(arr, box, 'bianco', 190)
    bande = []
    for b in righe_testo(mt, box):
        if b[1] - b[0] < 0.026 * h:
            continue
        bb = bbox(mt, (0.16 * w, b[0], 0.84 * w, b[1]))
        if bb is None or abs((bb[0] + bb[2]) / 2 - w / 2) > 0.08 * w:
            continue
        bande.append(b)
    if not bande:
        return None
    t0, t1 = bande[0]
    for b in bande[1:]:
        if b[0] - t1 < 0.03 * h:
            t1 = b[1]
        else:
            break
    return t0, t1

def colore_cornice(arr, box):
    x0, y0, x1, y1 = [int(v) for v in box]
    sub = arr[y0:y1, x0:x1].reshape(-1, 3).astype(np.int16)
    mx = sub.max(axis=1); mn = sub.min(axis=1)
    sel = sub[(mx > 150) & (mx - mn > 80)]
    if len(sel) < 50:
        return (200, 200, 210)
    return tuple(int(v) for v in np.median(sel, axis=0))

def bagliore(img, disegna, raggio=6, forza=1.0):
    """disegna forme luminose con alone (disegna riceve un ImageDraw su un livello RGBA)"""
    from PIL import ImageFilter
    liv = Image.new('RGBA', img.size, (0, 0, 0, 0))
    disegna(ImageDraw.Draw(liv))
    alone = liv.filter(ImageFilter.GaussianBlur(raggio))
    img.alpha_composite(alone)
    if forza > 1:
        img.alpha_composite(alone)
    img.alpha_composite(liv)

def sfuma_basso(img, y0, y_pieno, alfa=235):
    """scurisce la carta dal punto y0 in giù (sfumato fino a y_pieno, poi pieno)"""
    w, h = img.size
    a = np.zeros((h, w), np.uint8)
    for y in range(int(y0), h):
        t = max(0.0, min(1.0, (y - y0) / max(1, (y_pieno - y0))))
        a[y, :] = int(alfa * (t ** 1.2))
    liv = Image.new('RGBA', (w, h), (6, 8, 12, 0))
    liv.putalpha(Image.fromarray(a))
    img.alpha_composite(liv)

def banner(d, x0, y0, x1, y1, col, riemp=(10, 12, 18, 235)):
    sm = (y1 - y0) * 0.45
    pts = [(x0 + sm, y0), (x1 - sm, y0), (x1, y0 + sm), (x1, y1 - sm), (x1 - sm, y1), (x0 + sm, y1), (x0, y1 - sm), (x0, y0 + sm)]
    d.polygon(pts, fill=riemp)
    return pts

def misura(testo, larg, dim, peso='Medium', interl=1.18):
    d = ImageDraw.Draw(Image.new('RGB', (4, 4)))
    righe = a_capo(d, testo, font(dim, peso), larg)
    return len(righe) * dim * interl

def carta_azione(nome, arr, c):
    h, w = arr.shape[:2]
    col = colore_cornice(arr, (0, 0.55 * h, w, 0.9 * h))
    tt = titolo_azione(arr)
    orig0 = tt[0] if tt else 0.55 * h
    # cancella tutte le scritte chiare della parte bassa della carta originale
    m = maschera(arr, (0.02 * w, orig0 - 6, 0.98 * w, 0.97 * h), 'bianco', 160)
    arr = cancella(arr, m, 5, 3)
    img = Image.fromarray(arr).convert('RGBA')
    testo = prepara_testo(c.get('testo', ''))
    reaz = c.get('testo_reazione', '')
    if reaz:
        reaz = re.sub(r'^REAZIONE:\s*', '', reaz); reaz = reaz[0].upper() + reaz[1:]
    lt = 0.84 * w
    # spazio necessario: titolo + testo (+ reazione) + nome
    dim = 27
    while dim > 15:
        alt_t = misura(testo, lt, dim)
        alt_r = misura(reaz, 0.68 * w, dim - 3, 'Bold') + 24 if reaz else 0
        if alt_t + alt_r <= 0.40 * h:
            break
        dim -= 1
    alt_t = misura(testo, lt, dim); alt_r = misura(reaz, 0.68 * w, dim - 3, 'Bold') + 24 if reaz else 0
    fondo = 0.885 * h
    corpo0 = fondo - alt_t - alt_r - (14 if reaz else 0) - 8
    tit_h = 0.068 * h
    tit0 = min(0.60 * h, corpo0 - 10 - tit_h); tit1 = tit0 + tit_h
    corpo0 = tit1 + 10
    alt_t = (fondo - alt_r - (14 if reaz else 0) - 8) - corpo0
    # tutta la parte bassa sostituita: sfumatura scura sopra il vecchio testo
    sfuma_basso(img, tit0 - 0.09 * h, tit0 + 0.02 * h, 238)
    d = ImageDraw.Draw(img)
    # banner del titolo
    bx0, bx1 = 0.11 * w, 0.89 * w
    pts = banner(d, bx0, tit0, bx1, tit1, col)
    def cornici(dd):
        cc = col + (255,)
        dd.line(pts + [pts[0]], fill=cc, width=3)
        # linee laterali che proseguono verso i bordi, come le carte originali
        ym = (tit0 + tit1) / 2
        dd.line([(0, ym + tit_h * 0.15), (bx0 - 6, ym + tit_h * 0.15)], fill=cc, width=3)
        dd.line([(bx1 + 6, ym + tit_h * 0.15), (w, ym + tit_h * 0.15)], fill=cc, width=3)
        dd.line([(0.06 * w, fondo + 4), (0.94 * w, fondo + 4)], fill=cc + (0,) if False else cc, width=2)
    bagliore(img, cornici, 5)
    scrivi(img, (bx0 + 20, tit0 + 4, bx1 - 20, tit1 - 2), c['nome'], int(tit_h * 0.62), 14, (250, 250, 250), 'Bold', maiuscolo=True, interl=1.0)
    scrivi(img, (0.08 * w, corpo0, 0.92 * w, corpo0 + alt_t + 4), testo, dim, 12, (240, 240, 240), 'Medium')
    if reaz:
        ry1 = fondo - 6; ry0 = ry1 - alt_r
        d = ImageDraw.Draw(img)
        tab = 0.12 * w
        d.polygon([(0.03 * w, ry0 - 6), (0.03 * w + tab, ry0 - 6), (0.03 * w + tab + 10, ry0 + 4), (0.95 * w, ry0 + 4),
                   (0.95 * w, ry1 - 10), (0.93 * w, ry1), (0.03 * w + tab, ry1), (0.03 * w + tab, ry1 + 6), (0.03 * w, ry1 + 6)],
                  fill=(236, 236, 236, 255))
        scrivi(img, (0.03 * w + tab + 12, ry0 + 8, 0.93 * w, ry1 - 4), reaz, dim - 3, 11, (18, 18, 22), 'Bold', ombra=False)
        lab = Image.new('RGBA', (int(ry1 - ry0 + 10), int(tab)), (0, 0, 0, 0))
        scrivi_spaziato(lab, (lab.size[0] / 2, lab.size[1] / 2 + 2), 'REAZIONE', 20, (18, 18, 22), 'Bold', 0.06, lab.size[0] - 10)
        lab = lab.rotate(90, expand=True)
        img.alpha_composite(lab, (int(0.03 * w), int(ry0 - 4)))
    pers = c.get('pers') or nome.split('_', 1)[1].rsplit('_', 1)[0]
    pn = PERS.get(pers, ORIG.get(pers, pers)).upper()
    chiaro = tuple(min(255, int(v * 0.8 + 50)) for v in col)
    scrivi_spaziato(img, (w / 2, 0.935 * h), pn, 21, chiaro, larg_max=0.8 * w)
    return img.convert('RGB')

# ---------------------------------------------------------------- rilevatore generico di righe di testo

def linee_testo(arr, zona=None, soglia=170, min_comp=3):
    """trova le righe di testo chiaro (bianco o giallo): lista di dict {box, h, col, comps}"""
    H, W = arr.shape[:2]
    m = maschera(arr, (0, 0, W, H), 'testo', soglia)
    if zona is not None:
        z = np.zeros_like(m); x0, y0, x1, y1 = [int(v) for v in zona]; z[y0:y1, x0:x1] = 1; m = m * z
    n, lab, st, cen = cv2.connectedComponentsWithStats((m > 0).astype(np.uint8), 8)
    comps = []
    for k in range(1, n):
        x, y, w, h, a = st[k]
        if h < 5 or h > 0.085 * H or w > 0.25 * W or a < 6:
            continue
        if w > 4 * h and h < 8:   # linee sottili decorative
            continue
        comps.append([x, y, x + w, y + h, k])
    comps.sort(key=lambda c: c[0])
    linee = []
    for c in comps:
        cy = (c[1] + c[3]) / 2; ch = c[3] - c[1]
        best = None
        for L in linee:
            lx0, ly0, lx1, ly1 = L['box']
            lh = ly1 - ly0
            if c[0] - lx1 > 1.6 * max(lh, ch) + 4:
                continue
            ov = min(ly1, c[3]) - max(ly0, c[1])
            if ov > 0.45 * min(lh, ch) and 0.4 < ch / max(1, lh) < 2.5:
                best = L; break
        if best is None:
            linee.append({'box': [c[0], c[1], c[2], c[3]], 'comps': [c]})
        else:
            b = best['box']; b[0] = min(b[0], c[0]); b[1] = min(b[1], c[1]); b[2] = max(b[2], c[2]); b[3] = max(b[3], c[3])
            best['comps'].append(c)
    out = []
    for L in linee:
        if len(L['comps']) < min_comp or L['box'][2] - L['box'][0] < 0.05 * W:
            continue
        x0, y0, x1, y1 = L['box']
        sub = arr[y0:y1, x0:x1].reshape(-1, 3).astype(np.int16)
        mm = m[y0:y1, x0:x1].reshape(-1) > 0
        px = sub[mm]
        giallo = len(px) and np.median(px[:, 0] - px[:, 2]) > 60
        hs = sorted(c[3] - c[1] for c in L['comps'])
        out.append({'box': L['box'], 'h': hs[len(hs) // 2], 'col': 'giallo' if giallo else 'bianco',
                    'mask_ids': [c[4] for c in L['comps']]})
    out.sort(key=lambda L: L['box'][1])
    return out, lab

def maschera_linee(shape, lab, linee):
    m = np.zeros(shape[:2], np.uint8)
    for L in linee:
        x0, y0, x1, y1 = L['box']
        sub = lab[y0:y1, x0:x1]
        m[y0:y1, x0:x1] |= (np.isin(sub, L['mask_ids'])).astype(np.uint8) * 255
    return m

def unisci(boxes):
    return [min(b[0] for b in boxes), min(b[1] for b in boxes), max(b[2] for b in boxes), max(b[3] for b in boxes)]

TRATTI = {'uso_singolo': 'USO SINGOLO', 'arma_speciale': 'ARMA SPECIALE', 'distanza': 'ARMA A DISTANZA', 'fucile': 'FUCILE',
          'mischia': 'ARMA DA MISCHIA', 'senza_munizioni': 'SENZA MUNIZIONI', 'passivo': 'PASSIVO'}

def sottotitolo(c):
    parti = [TRATTI[t] for t in c.get('tratti', []) if t in TRATTI]
    if c.get('tipo') == 'armatura':
        parti.insert(0, 'ARMATURA')
    if c.get('tipo') == 'pesante' and (not parti or 'mischia' in c.get('tratti', [])):
        parti.append('PESANTE')
    return ', '.join(parti)

def carta_oggetto(nome, arr, c):
    H, W = arr.shape[:2]
    linee, lab = linee_testo(arr)
    if not linee:
        print('  nessun testo', nome); return None
    bianche = [L for L in linee if L['col'] == 'bianco']
    if not bianche:
        print('  nessun titolo', nome); return None
    coppie = []
    for t in bianche:
        for g in linee:
            if g['col'] == 'giallo' and -8 <= g['box'][1] - t['box'][3] < 0.035 * H and g['h'] < t['h'] * 1.05:
                coppie.append((t, g)); break
    if coppie:
        tit, sg = max(coppie, key=lambda tg: tg[0]['h'])
        sotto = [g for g in linee if g['col'] == 'giallo' and min(g['box'][3], sg['box'][3]) - max(g['box'][1], sg['box'][1]) > 0.5 * sg['h']]
    else:
        tit = max(bianche, key=lambda L: (L['h'], -L['box'][1])); sotto = []
    titoli = [tit]
    for L in reversed([L for L in bianche if L['box'][3] <= tit['box'][1]]):
        if titoli[0]['box'][1] - L['box'][3] < 0.045 * H and abs(L['h'] - tit['h']) <= 6:
            titoli.insert(0, L)
        else:
            break
    fondo_int = sotto[0]['box'][3] if sotto else tit['box'][3]
    sotto_y = [L for L in linee if L['box'][1] > fondo_int - 2 and L not in sotto]
    gratis = 'gratis' in c.get('tratti', []) and 'gratis' not in c.get('testo', '').lower()[:60]
    intest = [L for L in sotto_y if gratis and L['box'][1] - fondo_int < 0.05 * H][:1]
    corpo = [L for L in sotto_y if L not in intest]
    tb0 = unisci([L['box'] for L in titoli])
    tit = {'box': tb0, 'h': tit['h']}
    lab_tit = titoli
    m = maschera_linee(arr.shape, lab, lab_tit + sotto + intest)
    cb = None
    if corpo:
        cb = unisci([L['box'] for L in corpo])
        mc = maschera(arr, (0.02 * W, cb[1] - 6, 0.98 * W, cb[3] + 6), 'chiaro', 95)
        m |= mc
    arr = cancella(arr, m, 6, 3)
    img = Image.fromarray(arr)
    # titolo
    tb = tit['box']; tcx = (tb[0] + tb[2]) / 2; th = tit['h']
    lt = max(tb[2] - tb[0], 0.62 * W) if W > H else max(tb[2] - tb[0], 0.7 * W)
    scrivi(img, (tcx - lt / 2, tb[1] - th * 0.35, tcx + lt / 2, tb[3] + th * 0.35), c['nome'], int(th * 1.35) if len(lab_tit) == 1 else int(th * 1.25), 12, (246, 246, 246), 'SemiBold', maiuscolo=True, interl=1.0)
    st = sottotitolo(c)
    if sotto:
        sb = unisci([L['box'] for L in sotto]); sh = sotto[0]['h']
        scrivi(img, (tcx - lt / 2, sb[1] - 3, tcx + lt / 2, sb[3] + 3), st, int(sh * 1.4), 10, (238, 196, 60), 'Bold', interl=1.0)
        yi = sb[3]
    else:
        yi = tb[3]
    if intest:
        ib = unisci([L['box'] for L in intest])
        scrivi(img, (tcx - lt / 2, ib[1] - 2, tcx + lt / 2, ib[3] + 2), 'Puoi usare questo Oggetto gratis', int(intest[0]['h'] * 1.4), 10, (235, 235, 235), 'Regular', interl=1.0)
    if cb:
        cx = (cb[0] + cb[2]) / 2
        larg = max(cb[2] - cb[0], 0.8 * W if W > H else 0.86 * W)
        larg = min(larg, 0.9 * W)
        cx = min(max(cx, larg / 2 + 0.04 * W), W - larg / 2 - 0.04 * W)
        alt = cb[3] - cb[1]
        scrivi(img, (cx - larg / 2, cb[1] - alt * 0.15 - 6, cx + larg / 2, cb[3] + alt * 0.15 + 6), prepara_testo(c.get('testo', '')), 30, 11, (242, 242, 242), 'Medium')
    return img

# ---------------------------------------------------------------- altri tipi

def gruppi(linee, salto):
    out = []
    for L in sorted(linee, key=lambda L: L['box'][1]):
        if out and L['box'][1] - out[-1][-1]['box'][3] < salto:
            out[-1].append(L)
        else:
            out.append([L])
    return out

def cancella_zone(arr, lab, linee, zone=(), soglia_chiaro=100):
    m = maschera_linee(arr.shape, lab, linee)
    for z in zone:
        m |= maschera(arr, z, 'chiaro', soglia_chiaro)
    return cancella(arr, m, 6, 3)

def prepara_e(t):
    t = prepara_testo(t)
    return re.sub(r'\s+\bE\b\s+', '\nE\n', t)

def titolo_e_corpo(nome, arr, c, zona_tit=(0, 0, 1, 1), testo=None, larg_corpo=0.82, dmax_corpo=28, peso_tit='SemiBold',
                   col_corpo=(240, 240, 240)):
    H, W = arr.shape[:2]
    z = (zona_tit[0] * W, zona_tit[1] * H, zona_tit[2] * W, zona_tit[3] * H)
    linee, lab = linee_testo(arr)
    cand = [L for L in linee if L['col'] == 'bianco' and z[1] <= L['box'][1] <= z[3] and z[0] <= L['box'][0] <= z[2]]
    if not cand:
        print('  titolo non trovato', nome); return None
    tit = max(cand, key=lambda L: L['h'])
    corpo = [L for L in linee if L['box'][1] > tit['box'][3] + 2]
    zone = []
    cb = None
    if corpo:
        cb = unisci([L['box'] for L in corpo])
        zone.append((0.03 * W, cb[1] - 4, 0.97 * W, cb[3] + 4))
    arr = cancella_zone(arr, lab, [tit] + corpo, zone)
    img = Image.fromarray(arr)
    tb = tit['box']; tcx = (tb[0] + tb[2]) / 2
    lt = max(tb[2] - tb[0], 0.6 * W)
    scrivi(img, (tcx - lt / 2, tb[1] - tit['h'] * 0.3, tcx + lt / 2, tb[3] + tit['h'] * 0.3), c['nome'], int(tit['h'] * 1.4), 11, (246, 246, 246), peso_tit, maiuscolo=True, interl=1.0)
    if cb is not None:
        larg = larg_corpo * W
        scrivi(img, (W / 2 - larg / 2, cb[1] - 6, W / 2 + larg / 2, cb[3] + 6), prepara_e(testo if testo is not None else c.get('testo', '')), dmax_corpo, 10, col_corpo, 'Medium')
    return img

def carta_ferita(nome, arr, c):
    return titolo_e_corpo(nome, arr, c, (0, 0.5, 1, 1), larg_corpo=0.72, dmax_corpo=24)

def carta_contaminazione(nome, arr, c):
    H, W = arr.shape[:2]
    linee, lab = linee_testo(arr, (0, 0.3 * H, W, 0.75 * H))
    linee = [L for L in linee if L['col'] == 'bianco' and L['box'][2] - L['box'][0] > 0.25 * W and abs((L['box'][0] + L['box'][2]) / 2 - W / 2) < 0.08 * W]
    if not linee:
        print('  contaminazione?', nome); return None
    tit = min(linee, key=lambda L: L['box'][1])
    arr = cancella_zone(arr, lab, [tit])
    img = Image.fromarray(arr)
    tb = tit['box']
    scrivi(img, (0.2 * W, tb[1] - 6, 0.8 * W, tb[3] + 6), 'INFETTO' if c.get('infetta_vis') else 'CONTAMINAZIONE', int(tit['h'] * 1.35), 10, (246, 246, 246), 'Medium', interl=1.0)
    return img

INTEST = {
    'obiettivo_privato': "Togli dal gioco l'altro Obiettivo per far avanzare di 1 il tracciato della Scelta dell'Obiettivo e pescare carte Azione di conseguenza.",
    'obiettivo_missione': "Se hai 2 carte Obiettivo, durante il tuo Turno puoi sceglierne 1 e togliere l'altra dal gioco. Poi pesca carte secondo il tracciato della Scelta dell'Obiettivo e avanza il segnalino di 1.",
}
PIEDE = {'obiettivo_privato': 'OBIETTIVO PRIVATO', 'obiettivo_missione': 'OBIETTIVO DI MISSIONE', 'coop': 'SOLO / COOP', 'compito': 'COMPITO DI MISSIONE'}

def carta_obiettivo(nome, arr, c):
    H, W = arr.shape[:2]
    tipo = re.sub(r'_\d+$', '', nome)
    linee, lab = linee_testo(arr)
    testa = [L for L in linee if L['box'][1] < 0.29 * H]
    basse = [L for L in linee if L['box'][1] > 0.5 * H and L['col'] == 'bianco']
    if not basse:
        print('  niente testo', nome); return None
    tit = max(basse, key=lambda L: L['h'])
    corpo = [L for L in linee if L['box'][1] > tit['box'][3] + 2]
    # il piede (OBIETTIVO PRIVATO...) è l'ultima riga, colorata: si cerca con la maschera «chiaro»
    cb = unisci([L['box'] for L in corpo if L['col'] == 'bianco']) if any(L['col'] == 'bianco' for L in corpo) else None
    y_piede0 = (cb[3] + 3) if cb else tit['box'][3] + 3
    zp = (0.22 * W, y_piede0, 0.78 * W, min(H - 2, y_piede0 + 0.075 * H))
    mp = maschera(arr, zp, 'chiaro', 120)
    col_piede = colore_medio(arr, mp)
    bp = bbox(mp)
    zone = [zp]
    if cb:
        zone.append((0.06 * W, cb[1] - 4, 0.94 * W, cb[3] + 3))
    if testa:
        hb = unisci([L['box'] for L in testa]); zone.append((0.03 * W, hb[1] - 3, 0.97 * W, hb[3] + 3))
    arr = cancella_zone(arr, lab, [tit] + corpo + testa, zone, 110)
    img = Image.fromarray(arr)
    tb = tit['box']
    scrivi(img, (0.18 * W, tb[1] - tit['h'] * 0.3, 0.82 * W, tb[3] + tit['h'] * 0.3), c['nome'], int(tit['h'] * 1.4), 11, (246, 246, 246), 'SemiBold', maiuscolo=True, interl=1.0)
    if cb:
        scrivi(img, (0.12 * W, cb[1] - 4, 0.88 * W, cb[3] + 4), prepara_e(c.get('testo', '')), 24, 10, (238, 238, 238), 'Medium', interl=1.12)
    if bp:
        cyp = (bp[1] + bp[3]) / 2
        scrivi_spaziato(img, (W / 2, cyp + 2), PIEDE.get(tipo, ''), max(12, int((bp[3] - bp[1]) * 1.15)), col_piede, 'Bold', 0.08, 0.55 * W)
    if testa and tipo in INTEST:
        hb = unisci([L['box'] for L in testa])
        scrivi(img, (0.05 * W, hb[1] - 4, 0.95 * W, hb[3] + 6), INTEST[tipo], 20, 9, (240, 240, 240), 'SemiBold', interl=1.12)
    return img

def carta_robot(nome, arr, c):
    return titolo_e_corpo(nome, arr, c, (0, 0, 1, 0.3), larg_corpo=0.86, dmax_corpo=32, col_corpo=(250, 236, 200))

ORIENT = {'/': 'obliqui ( / )', '\\': 'obliqui ( \\ )', '-': 'orizzontali ( — )'}

def testo_movimento(c):
    mov = c.get('mov', [])
    if not mov:
        t = 'Nessun Intruso si muove.'
    elif len(mov) >= 3:
        t = 'Tutti gli Intrusi in ogni Corridoio si muovono.'
    else:
        t = 'Tutti gli Intrusi nei Corridoi ' + ' e '.join(ORIENT.get(o, o) for o in mov) + ' si muovono.'
    if c.get('stanze') and mov:
        t += ' Poi tutti quelli nelle Stanze si muovono.'
    elif c.get('stanze'):
        t = 'Tutti gli Intrusi nelle Stanze si muovono.'
    return t

def carta_evento(nome, arr, c, tit_max=0.25, corpo_min=0.45):
    H, W = arr.shape[:2]
    linee, lab = linee_testo(arr)
    alte = [L for L in linee if L['box'][3] < tit_max * H and L['col'] == 'bianco']
    corpo = [L for L in linee if L['box'][1] > corpo_min * H]
    if not alte:
        mt = maschera(arr, (0.2 * W, 0.06 * H, 0.8 * W, 0.18 * H), 'bianco', 190)
        bt = bbox(mt)
        if bt:
            lab = lab.copy(); nid = lab.max() + 1; lab[mt > 0] = nid
            alte = [{'box': [int(v) for v in bt], 'h': int(bt[3] - bt[1]), 'col': 'bianco', 'mask_ids': [nid]}]
    if not alte or not corpo:
        print('  evento non riconosciuto', nome); return None
    tit = max(alte, key=lambda L: L['h'])
    gs = gruppi(corpo, 0.028 * H)
    testi = [testo_movimento(c), c.get('princ', ''), c.get('sec', '')]
    zone = [(0.04 * W, g[0]['box'][1] - 4, 0.96 * W, max(L['box'][3] for L in g) + 4) for g in gs]
    arr = cancella_zone(arr, lab, [tit] + corpo, zone, 110)
    img = Image.fromarray(arr)
    tb = tit['box']
    scrivi(img, (0.12 * W, tb[1] - 6, 0.88 * W, tb[3] + 6), c['nome'], int(tit['h'] * 1.35), 11, (246, 246, 246), 'SemiBold', maiuscolo=True, interl=1.0)
    if len(gs) > 3 and nome.startswith('sang_'):
        gs = [gs[0], sum(gs[1:-1], []), gs[-1]]
    if len(gs) != 3:
        print('  evento: gruppi', nome, len(gs))
        # disposizione inattesa: tutto il testo nella zona del corpo
        cb = unisci([L['box'] for L in corpo])
        scrivi(img, (0.08 * W, cb[1], 0.92 * W, cb[3]), '\n'.join(t for t in testi if t), 24, 10, (240, 240, 240))
        return img
    for i, g in enumerate(gs):
        gb = unisci([L['box'] for L in g])
        sopra = gs[i - 1][-1]['box'][3] if i > 0 else gb[1] - 20
        sotto = gs[i + 1][0]['box'][1] if i < 2 else min(H - 8, gb[3] + 20)
        y0 = max(gb[1] - 8, (sopra + gb[1]) / 2 + 6)
        y1 = min(gb[3] + 8, (gb[3] + sotto) / 2 - 6)
        scrivi(img, (0.08 * W, y0, 0.92 * W, y1), testi[i], 23, 10, (240, 240, 240), 'Medium', interl=1.12)
    return img

EFFETTI = {
    'morso': 'Se sei Ferito gravemente, muori. Altrimenti prendi 1 Ferita grave e 1 carta Contaminazione.',
    'perdi1': 'Perdi 1 Salute.', 'perdi2': 'Perdi 2 Salute.', 'perdi3': 'Perdi 3 Salute.',
    'perdi1_contam': 'Perdi 1 Salute. Prendi 1 Contaminazione.', 'perdi2_contam': 'Perdi 2 Salute. Prendi 1 Contaminazione.',
    'contam': 'Prendi 1 Contaminazione.',
    'fiuto': "Perdi 2 Salute. Se ti stai Muovendo, metti l'Intruso che attacca nella Stanza dove finisce il tuo Movimento (non attacca di nuovo).",
    'artigli': 'Se sei Ferito gravemente, muori. Altrimenti prendi 1 Ferita grave su ogni casella Ferita grave vuota a destra del segnalino Salute. Poi prendi 1 Ferita grave in più.',
    'furia': 'Tutti i Personaggi Feriti gravemente muoiono. Tutti i sopravvissuti prendono 1 Ferita grave e 1 carta Contaminazione.',
    'contagio': 'Prendi 1 carta Contaminazione. Se non hai una Larva sulla tua plancia, mettine una.',
    'mancato': 'Non succede nulla. Rimescola il mazzo degli Attacchi degli Intrusi.',
    'coda': 'Se sei Ferito o Ferito gravemente, muori. Altrimenti prendi 1 Ferita grave e 1 carta Contaminazione.',
}

def carta_attacco(nome, arr, c):
    H, W = arr.shape[:2]
    linee, lab = linee_testo(arr)
    alte = [L for L in linee if L['box'][3] < 0.22 * H and L['col'] == 'bianco']
    corpo = [L for L in linee if L['box'][1] > 0.4 * H and L['box'][0] > 0.25 * W]
    if not alte or not corpo:
        print('  attacco non riconosciuto', nome); return None
    tit = max(alte, key=lambda L: L['h'])
    seq = []
    for k in ('adulto', 'drone', 'regina'):
        e = c.get(k)
        if not seq or seq[-1] != e:
            seq.append(e)
    gs = gruppi(corpo, 0.045 * H)
    zone = [(0.3 * W, g[0]['box'][1] - 4, 0.97 * W, max(L['box'][3] for L in g) + 4) for g in gs]
    arr = cancella_zone(arr, lab, [tit] + corpo, zone, 110)
    img = Image.fromarray(arr)
    tb = tit['box']
    scrivi(img, (0.15 * W, tb[1] - 6, 0.85 * W, tb[3] + 6), c['nome'], int(tit['h'] * 1.3), 11, (246, 246, 246), 'SemiBold', maiuscolo=True, interl=1.0)
    if len(gs) != len(seq):
        gs = [corpo]; seq = [' '.join(EFFETTI.get(e, '') for e in seq)]
    for g, e in zip(gs, seq):
        gb = unisci([L['box'] for L in g])
        alt = gb[3] - gb[1]
        scrivi(img, (0.34 * W, gb[1] - max(10, alt * 0.25), 0.95 * W, gb[3] + max(10, alt * 0.25)), EFFETTI.get(e, ''), 25, 10, (242, 242, 242), 'Medium', interl=1.12)
    return img

def carta_regina(nome, arr, c):
    H, W = arr.shape[:2]
    linee, lab = linee_testo(arr)
    sopra = [L for L in linee if L['box'][3] < 0.16 * H]
    agg = [L for L in linee if 0.4 * H < L['box'][1] < 0.6 * H]
    corpo = [L for L in linee if L['box'][1] > 0.6 * H]
    zone = []
    if corpo:
        cb = unisci([L['box'] for L in corpo]); zone.append((0.04 * W, cb[1] - 4, 0.96 * W, cb[3] + 4))
    arr = cancella_zone(arr, lab, sopra + agg + corpo, zone, 110)
    img = Image.fromarray(arr)
    for L, t in ((sopra, 'Scarta'), (agg, 'carte aggiuntive.')):
        if L:
            b = unisci([x['box'] for x in L]); cx = (b[0] + b[2]) / 2
            scrivi(img, (cx - 0.25 * W, b[1] - 6, cx + 0.25 * W, b[3] + 6), t, int(L[0]['h'] * 1.45), 10, (246, 246, 246), 'Medium', interl=1.0)
    if corpo:
        gs = gruppi(corpo, 0.04 * H)
        testo = c.get('testo', '')
        if len(gs) >= 2:
            b0 = unisci([x['box'] for x in gs[0]]); b1 = unisci([x['box'] for x in sum(gs[1:], [])])
            scrivi(img, (0.08 * W, b0[1] - 8, 0.92 * W, b0[3] + 8), 'Se la carta è stata pescata da un Personaggio:', 30, 10, (240, 240, 240), 'Medium')
            scrivi(img, (0.08 * W, b1[1] - 8, 0.92 * W, b1[3] + 8), testo, 30, 10, (240, 240, 240), 'Medium')
        else:
            scrivi(img, (0.08 * W, cb[1] - 8, 0.92 * W, cb[3] + 8), testo, 30, 10, (240, 240, 240), 'Medium')
    return img

def carta_esplorazione(nome, arr, c):
    H, W = arr.shape[:2]
    linee, lab = linee_testo(arr, soglia=150, min_comp=2)
    alte = [L for L in linee if L['box'][3] < 0.2 * H]
    basse = [L for L in linee if L['box'][1] > 0.66 * H]
    zone = []
    if alte:
        ab = unisci([L['box'] for L in alte]); zone.append((0.05 * W, ab[1] - 3, 0.95 * W, ab[3] + 3))
    if basse:
        bb = unisci([L['box'] for L in basse]); zone.append((0.05 * W, bb[1] - 3, 0.95 * W, bb[3] + 3))
    arr = cancella_zone(arr, lab, alte + basse, zone, 120)
    img = Image.fromarray(arr)
    if alte:
        t = 'Piazza una tessera Stanza «?».' if c.get('tipo') == '?' else 'Piazza una Stanza A/B/C secondo la tua Sezione.'
        scrivi(img, (0.1 * W, ab[1] - 6, 0.9 * W, ab[3] + 6), t, 30, 10, (246, 246, 246), 'SemiBold', interl=1.1)
    if basse:
        gs = [[L for L in basse if L['box'][1] < 0.765 * H], [L for L in basse if L['box'][1] >= 0.765 * H]]
        gs = [g for g in gs if g]
        prom = 'Promemoria:\nmetti 1 segnalino Sicurezza se ti muovi con cautela.'
        eff = "Effetto d'ingresso:\n" + c.get('testo', '')
        if len(gs) >= 2:
            b0 = unisci([x['box'] for x in gs[0]]); b1 = unisci([x['box'] for x in sum(gs[1:], [])])
            scrivi(img, (0.08 * W, b0[1] - 3, 0.92 * W, b0[3] + 3), prom, 20, 9, (240, 240, 240), 'SemiBold', interl=1.1)
            scrivi(img, (0.06 * W, b1[1] - 3, 0.94 * W, max(b1[3] + 6, 0.9 * H)), eff, 21, 9, (240, 240, 240), 'SemiBold', interl=1.1)
        else:
            scrivi(img, (0.08 * W, bb[1], 0.92 * W, bb[3]), prom + '\n' + eff, 18, 9, (240, 240, 240), 'SemiBold', interl=1.1)
    return img

# ---------------------------------------------------------------- Neoflesh

N = D.get('neoflesh', {})
for k in ('attacchi', 'eventi', 'regina', 'esplorazione', 'abilita'):
    for c in N.get(k, []):
        CARTE[c['img']] = dict(c, _neo=k)

EFF_NEO = dict(EFFETTI)
EFF_NEO.update({
    'boom': 'Ogni Personaggio nella tua Stanza perde 3 Salute. Rimetti questa Mina strisciante nella riserva.',
    'muori': 'Muori.', 'pesca_altra': "Pesca e risolvi un'altra carta.",
    'artiglio2': 'Se sei Ferito gravemente, muori. Se sei Ferito, prendi 1 Ferita grave. Altrimenti prendi 2 Ferite gravi.',
    'ferita': 'Se sei Ferito gravemente, muori. Altrimenti prendi 1 Ferita grave.',
    'snatch': 'Perdi 1 Salute e 1 in più per ogni Corpo assorbito. Se hai 2 Ferite gravi o meno, prendi 1 Ferita grave.',
    'ratatat': 'Perdi 1 Salute e sposta lo Sputafuoco nel Corridoio adiacente con il numero più alto.',
    'clank': 'Perdi 1 Salute. Scarta 1 carta Azione o perdi altre 2 Salute.',
    'morso': 'Se sei Ferito gravemente, muori. Altrimenti prendi 1 Ferita grave e 1 Contaminazione.',
    'mancato': 'Non succede nulla. Rimescola il mazzo degli Attacchi Neoflesh (anche se pescata per una Mina strisciante).',
})
TIPO_NOME = {'B': 'Squartatore', 'C': 'Corazzato', 'D': 'Sputafuoco', 'E': 'Mina strisciante', 'Q': 'Cervello madre'}

def neo_attacco(nome, arr, c):
    H, W = arr.shape[:2]
    linee, lab = linee_testo(arr)
    alte = [L for L in linee if L['box'][3] < 0.12 * H and L['col'] == 'bianco']
    corpo = [L for L in linee if L['box'][1] > 0.38 * H and L['col'] == 'bianco']
    if not alte or not corpo:
        print('  attacco neo?', nome); return None
    tit = max(alte, key=lambda L: L['h'])
    if c['e3'] != 'mancato':
        # righe che uniscono «Otherwise» al testo accanto: si dividono
        nuove = []
        for L in corpo:
            if L['box'][0] < 0.3 * W < L['box'][2] - 0.1 * W:
                sx, dx = [], []
                for mid in L['mask_ids']:
                    ys, xs = np.nonzero(lab == mid)
                    (sx if xs.max() < 0.3 * W else dx).append((mid, xs.min(), ys.min(), xs.max(), ys.max()))
                for parte in (sx, dx):
                    if parte:
                        bb = [min(q[1] for q in parte), min(q[2] for q in parte), max(q[3] for q in parte), max(q[4] for q in parte)]
                        nuove.append({'box': bb, 'h': L['h'], 'col': L['col'], 'mask_ids': [q[0] for q in parte]})
            else:
                nuove.append(L)
        corpo = nuove
    sinistra = [L for L in corpo if L['box'][2] < 0.3 * W]
    if c['e3'] == 'mancato':
        etich, icone, testo = [], [], corpo
    else:
        piccole = [L for L in sinistra if L['h'] < 20 and L['box'][2] - L['box'][0] > 0.1 * W]
        etich = [max(piccole, key=lambda L: L['box'][1])] if piccole else []
        icone = [L for L in sinistra if L not in etich]
        testo = [L for L in corpo if L not in sinistra]
    corpo = etich + testo
    if c['e3'] == 'mancato':
        righe = ['mancato']
    elif c['comb']:
        righe = [c['e1'], c['e3']]
    elif c['tipo']:
        righe = [c['e1'], c['e2'], c['e3']]
    else:
        righe = [c['e2'], c['e3']]
    # righe della carta: una per ogni icona a sinistra (le icone vicine sono la stessa riga) più «Altrimenti»
    anc = []
    for L in sorted(icone, key=lambda L: L['box'][1]):
        cy = (L['box'][1] + L['box'][3]) / 2
        if anc and cy - anc[-1] < 0.07 * H:
            anc[-1] = (anc[-1] + cy) / 2
        else:
            anc.append(cy)
    for L in etich:
        anc.append((L['box'][1] + L['box'][3]) / 2)
    if c['e3'] == 'mancato' or len(anc) != len(righe):
        gs = gruppi(testo, 0.02 * H)
    else:
        gs = [[] for _ in anc]
        for L in testo:
            cy = (L['box'][1] + L['box'][3]) / 2
            k = min(range(len(anc)), key=lambda j: abs(anc[j] - cy))
            gs[k].append(L)
        gs = [g for g in gs if g]
    x0t = (min(L['box'][0] for L in testo) - 6) if testo else 0.3 * W
    zone = [(x0t, min(L['box'][1] for L in g) - 4, 0.97 * W, max(L['box'][3] for L in g) + 4) for g in gs]
    zone += [(L['box'][0] - 4, L['box'][1] - 3, L['box'][2] + 4, L['box'][3] + 3) for L in etich]
    arr = cancella_zone(arr, lab, [tit] + corpo, zone, 110)
    img = Image.fromarray(arr)
    tb = tit['box']
    scrivi(img, (0.12 * W, tb[1] - 6, 0.88 * W, tb[3] + 6), c['nome'], int(tit['h'] * 1.3), 11, (246, 246, 246), 'SemiBold', maiuscolo=True, interl=1.0)
    for L in etich:
        b = L['box']
        scrivi(img, (0.02 * W, b[1] - 6, 0.3 * W, b[3] + 6), 'Altrimenti', max(15, int(L['h'] * 1.6)), 9, (240, 240, 240), 'SemiBold', interl=1.0)
    if len(gs) != len(righe):
        if not testo:
            return img
        gs = [testo]; righe = ['\n'.join(EFF_NEO.get(e, '') for e in righe)]
    for g, e in zip(gs, righe):
        gb = unisci([L['box'] for L in g])
        alt = gb[3] - gb[1]
        xa = 0.06 * W if c['e3'] == 'mancato' else x0t
        scrivi(img, (xa, gb[1] - max(6, alt * 0.2), 0.96 * W, gb[3] + max(6, alt * 0.2)), EFF_NEO.get(e, e), 24, 9, (242, 242, 242), 'SemiBold', interl=1.1)
    return img

def mov_neo(c):
    if not c['mov'] and not c['stanze']:
        return 'Nessun Intruso si muove.'
    t = 'Nessun Guizzante si muove in questa fase. '
    tipi = ' e '.join(TIPO_NOME[x] for x in c['mov'])
    if c['mov'] == ['Q']:
        t += 'Tutti gli Intrusi in un Corridoio con il Cervello madre si muovono.'
    elif c['mov']:
        t += 'Tutti gli Intrusi nei Corridoi con uno %s si muovono.' % tipi if tipi.startswith(('S',)) else 'Tutti gli Intrusi nei Corridoi con un %s si muovono.' % tipi
    if c['stanze']:
        t += ' Poi tutti quelli nelle Stanze si muovono.'
    return t

def neo_evento(nome, arr, c):
    H, W = arr.shape[:2]
    linee, lab = linee_testo(arr)
    alte = [L for L in linee if L['box'][3] < 0.2 * H and L['col'] == 'bianco']
    corpo = [L for L in linee if L['box'][1] > 0.33 * H]
    if not alte or not corpo:
        print('  evento neo?', nome); return None
    tit = unisci([L['box'] for L in alte if L['h'] >= max(x['h'] for x in alte) - 3])
    th = max(x['h'] for x in alte)
    gs = gruppi(corpo, 0.03 * H)
    sez = [('mov', mov_neo(c))]
    if c['ep']:
        sez.append(('ep', c['princ']))
    if c['ec']:
        sez.append(('ec', c['sec']))
    if c['fondo']:
        sez.append(('fondo', c['fondo']))
    zone = [(0.04 * W, g[0]['box'][1] - 4, 0.96 * W, max(L['box'][3] for L in g) + 4) for g in gs]
    zone.append((tit[0] - 10, tit[1] - 4, tit[2] + 10, tit[3] + 4))
    arr = cancella_zone(arr, lab, alte + corpo, zone, 110)
    img = Image.fromarray(arr)
    scrivi(img, (0.12 * W, tit[1] - 6, 0.88 * W, tit[3] + 6), c['nome'], int(th * 1.3), 11, (246, 246, 246), 'SemiBold', maiuscolo=True, interl=1.05)
    if len(gs) != len(sez):
        cb = unisci([L['box'] for L in corpo])
        scrivi(img, (0.07 * W, cb[1], 0.93 * W, cb[3]), '\n'.join(t for _, t in sez), 22, 9, (240, 240, 240), 'Medium')
        return img
    for i, (g, (k, t)) in enumerate(zip(gs, sez)):
        gb = unisci([L['box'] for L in g])
        sopra = gs[i - 1][-1]['box'][3] if i > 0 else gb[1] - 16
        sotto = gs[i + 1][0]['box'][1] if i < len(gs) - 1 else min(H - 8, gb[3] + 16)
        y0 = max(gb[1] - 8, (sopra + gb[1]) / 2 + 5)
        y1 = min(gb[3] + 8, (gb[3] + sotto) / 2 - 5)
        if k == 'ec':
            hh = (y1 - y0) * 0.26
            scrivi(img, (0.07 * W, y0, 0.93 * W, y0 + hh), 'Se ci sono ancora almeno %d Cultisti vivi:' % c['n'], 22, 9, (244, 196, 70), 'Bold', interl=1.0)
            scrivi(img, (0.07 * W, y0 + hh, 0.93 * W, y1), t, 22, 9, (240, 240, 240), 'Medium', interl=1.1)
        else:
            scrivi(img, (0.07 * W, y0, 0.93 * W, y1), t, 22, 9, (240, 240, 240), 'Medium', interl=1.1)
    return img

def neo_regina(nome, arr, c):
    H, W = arr.shape[:2]
    linee, lab = linee_testo(arr)
    sopra = [L for L in linee if L['box'][3] < 0.16 * H]
    agg = [L for L in linee if 0.3 * H < L['box'][1] < 0.52 * H]
    alto = [L for L in linee if 0.55 * H < L['box'][1] < 0.8 * H]
    basso = [L for L in linee if L['box'][1] >= 0.8 * H and L['box'][2] > 0.35 * W]
    zone = []
    for g in (alto, basso):
        if g:
            b = unisci([L['box'] for L in g]); zone.append((0.24 * W if g is basso else 0.04 * W, b[1] - 4, 0.98 * W, b[3] + 4))
    arr = cancella_zone(arr, lab, sopra + agg + alto + basso, zone, 110)
    img = Image.fromarray(arr)
    for L, t in ((sopra, 'Scarta'), (agg, 'carte aggiuntive.')):
        if L:
            b = unisci([x['box'] for x in L]); cx = (b[0] + b[2]) / 2
            scrivi(img, (cx - 0.25 * W, b[1] - 6, cx + 0.25 * W, b[3] + 6), t, int(L[0]['h'] * 1.4), 10, (246, 246, 246), 'Medium', interl=1.0)
    if alto:
        b = unisci([x['box'] for x in alto])
        scrivi(img, (0.06 * W, b[1] - 8, 0.94 * W, b[3] + 8), c['testo'], 26, 9, (240, 240, 240), 'SemiBold')
    if basso:
        b = unisci([x['box'] for x in basso])
        scrivi(img, (0.25 * W, b[1] - 8, 0.97 * W, b[3] + 8), c['testo2'], 26, 9, (240, 240, 240), 'SemiBold')
    return img

def neo_esplorazione(nome, arr, c):
    H, W = arr.shape[:2]
    linee, lab = linee_testo(arr, soglia=150, min_comp=2)
    alte = [L for L in linee if L['box'][3] < 0.2 * H]
    basse = [L for L in linee if L['box'][1] > 0.62 * H]
    zone = []
    if alte:
        ab = unisci([L['box'] for L in alte]); zone.append((0.05 * W, ab[1] - 3, 0.95 * W, ab[3] + 3))
    if basse:
        bb = unisci([L['box'] for L in basse]); zone.append((0.03 * W, bb[1] - 3, 0.88 * W, bb[3] + 3))
    arr = cancella_zone(arr, lab, alte + basse, zone, 120)
    img = Image.fromarray(arr)
    if alte:
        t = 'Piazza una tessera Stanza «?».' if c['tipo'] == '?' else 'Piazza una Stanza A/B/C secondo la tua Sezione.'
        scrivi(img, (0.1 * W, ab[1] - 6, 0.9 * W, ab[3] + 6), t, 30, 10, (246, 246, 246), 'SemiBold', interl=1.1)
    if basse:
        testo = 'Promemoria: metti 1 segnalino Sicurezza se ti muovi con cautela.'
        if c.get('cultista'):
            testo += '\nSe è una Stanza con Computer, mettici 1 Cultista.'
        testo += "\nEffetto d'ingresso:\n" + c['testo']
        scrivi(img, (0.06 * W, bb[1] - 2, 0.86 * W, max(bb[3] + 6, 0.9 * H)), testo, 21, 9, (240, 240, 240), 'SemiBold', interl=1.12)
    return img

def neo_abilita(nome, arr, c):
    H, W = arr.shape[:2]
    linee, lab = linee_testo(arr, (0, 0.4 * H, W, H))
    bianche = [L for L in linee if L['col'] == 'bianco']
    if not bianche:
        print('  abilita?', nome); return None
    tit = max(bianche, key=lambda L: L['h'])
    corpo = [L for L in linee if L['box'][1] > tit['box'][3]]
    zone = [(0.02 * W, tit['box'][1] - 6, 0.98 * W, (max(L['box'][3] for L in corpo) if corpo else tit['box'][3]) + 6)]
    arr = cancella_zone(arr, lab, [tit] + corpo, zone, 150)
    img = Image.fromarray(arr)
    tb = tit['box']
    scrivi(img, (0.04 * W, tb[1] - 4, 0.9 * W, tb[3] + 4), c['nome'], int(tit['h'] * 1.3), 12, (250, 250, 250), 'Bold', allinea='s', maiuscolo=True, interl=1.0)
    if corpo:
        cb = unisci([L['box'] for L in corpo])
        scrivi(img, (0.04 * W, cb[1] - 4, 0.95 * W, cb[3] + 6), c['testo'], int(corpo[0]['h'] * 1.5), 10, (245, 245, 245), 'SemiBold', allinea='s', interl=1.15)
    return img

def carta_neo(nome, arr, c):
    return {'attacchi': neo_attacco, 'eventi': neo_evento, 'regina': neo_regina, 'esplorazione': neo_esplorazione,
            'abilita': neo_abilita}[c['_neo']](nome, arr, c)

# ---------------------------------------------------------------- Xyrian

XD = D.get('xyrian', {})
for k in ('esplorazione', 'eventi', 'attivazioni', 'stati', 'oggetti'):
    for c in XD.get(k, []):
        CARTE[c['img']] = dict(c, _xyr=k)

def inizio_bianco(arr, da=0.3):
    H, W = arr.shape[:2]
    m = arr[:, int(0.3 * W):int(0.7 * W)].mean(axis=(1, 2))
    for y in range(int(da * H), H):
        if m[y] > 200:
            return y
    return H

def xyr_attivazione(nome, arr, c):
    H, W = arr.shape[:2]
    yb = inizio_bianco(arr)
    linee, lab = linee_testo(arr, (0, 0, W, yb - 4), soglia=165)
    inv = np.ascontiguousarray(255 - arr)
    lb, labb = linee_testo(inv, (0, yb + 4, W, H), soglia=150, min_comp=2)
    alte = [L for L in linee if L['box'][1] > 0.1 * H]
    zone = []
    if alte:
        ab = unisci([L['box'] for L in alte]); zone.append((0.04 * W, ab[1] - 4, 0.96 * W, ab[3] + 4))
    arr = cancella_zone(arr, lab, alte, zone, 140)
    # testo scuro sul bianco: si ridipinge di bianco
    if lb:
        bb = unisci([L['box'] for L in lb])
        sub = arr[bb[1] - 3:bb[3] + 4, int(0.03 * W):int(0.97 * W)].astype(np.int16)
        scuro = sub.max(axis=2) < 150
        m = np.zeros(arr.shape[:2], np.uint8)
        m[bb[1] - 3:bb[3] + 4, int(0.03 * W):int(0.97 * W)] = scuro.astype(np.uint8) * 255
        arr = cancella(arr, m, 5, 2)
    img = Image.fromarray(arr)
    if alte:
        tit = alte[0]; tb = tit['box']
        scrivi(img, (0.06 * W, tb[1] - 4, 0.94 * W, tb[3] + 4), 'XYRIAN IN UNA STANZA CON PERSONAGGI:', int(tit['h'] * 1.4), 10, (246, 246, 246), 'Bold', interl=1.0)
        corpo = [L for L in alte[1:]]
        if corpo:
            cb = unisci([L['box'] for L in corpo])
            scrivi(img, (0.06 * W, cb[1] - 4, 0.94 * W, max(cb[3] + 4, yb - 0.06 * H)), c['t_sopra'], 22, 9, (240, 240, 240), 'SemiBold', interl=1.12)
    if lb:
        tit = lb[0]; tb = tit['box']
        scrivi(img, (0.2 * W, tb[1] - 4, 0.8 * W, tb[3] + 4), 'ALTRI XYRIAN:', int(tit['h'] * 1.4), 10, (20, 20, 24), 'Bold', ombra=False, interl=1.0)
        resto = lb[1:]
        gs = gruppi(resto, 0.022 * H)
        testi = list(c['t_altri'])
        if len(gs) != len(testi) and resto:
            gs = [resto]; testi = ['\n'.join(testi)]
        for g, t in zip(gs, testi):
            gb = unisci([L['box'] for L in g])
            scrivi(img, (0.06 * W, gb[1] - 5, 0.94 * W, gb[3] + 5), t, 21, 8, (20, 20, 24), 'SemiBold', ombra=False, interl=1.1)
    return img

def xyr_esplorazione(nome, arr, c):
    H, W = arr.shape[:2]
    linee, lab = linee_testo(arr, soglia=170)
    alte = [L for L in linee if L['box'][3] < 0.15 * H]
    basse = [L for L in linee if L['box'][1] > 0.6 * H]
    zone = []
    if alte:
        ab = unisci([L['box'] for L in alte]); zone.append((0.05 * W, ab[1] - 4, 0.95 * W, ab[3] + 4))
    if basse:
        bb = unisci([L['box'] for L in basse]); zone.append((0.05 * W, bb[1] - 4, 0.95 * W, bb[3] + 4))
    arr = cancella_zone(arr, lab, alte + basse, zone, 150)
    img = Image.fromarray(arr)
    if alte:
        scrivi(img, (0.08 * W, ab[1] - 6, 0.92 * W, ab[3] + 6), c['nome'], int(alte[0]['h'] * 1.35), 10, (240, 240, 250), 'SemiBold', maiuscolo=True, interl=1.0)
    if basse:
        scrivi(img, (0.08 * W, bb[1] - 6, 0.92 * W, bb[3] + 6), c['testo'], 22, 9, (240, 240, 250), 'SemiBold', interl=1.15)
    return img

def xyr_evento(nome, arr, c):
    H, W = arr.shape[:2]
    yb = inizio_bianco(arr, 0.0)
    # parte alta (chiara, testo scuro) e parte bassa (scura, testo chiaro)
    inv = np.ascontiguousarray(255 - arr)
    if c['id'] == 'new_commands':
        lin, lab = linee_testo(arr, soglia=170)
        alte = [L for L in lin if L['box'][3] < 0.32 * H]
        basse = [L for L in lin if L['box'][1] > 0.7 * H]
        zone = []
        for g in (alte, basse):
            if g:
                b = unisci([L['box'] for L in g]); zone.append((0.04 * W, b[1] - 4, 0.96 * W, b[3] + (0.06 * H if g is basse else 4)))
        arr = cancella_zone(arr, lab, alte + basse, zone, 110)
        img = Image.fromarray(arr)
        if alte:
            b = unisci([L['box'] for L in alte])
            scrivi(img, (0.05 * W, b[1] - 4, 0.95 * W, b[3] + 4), 'Quando la peschi: ' + c['quando'], 21, 8, (245, 245, 245), 'SemiBold', interl=1.1)
        if basse:
            b = unisci([L['box'] for L in basse])
            scrivi(img, (0.1 * W, b[1] - 6, 0.9 * W, b[3] + 6), 'NUOVI ORDINI\n' + c['fase'] + '\nCOMPITO DI MISSIONE', 21, 8, (245, 245, 245), 'SemiBold', interl=1.1)
        return img
    la, laba = linee_testo(inv, (0, 0, W, 0.5 * H), soglia=150, min_comp=2)
    lin, lab = linee_testo(arr, (0, 0.5 * H, W, H), soglia=170)
    if la:
        b = unisci([L['box'] for L in la])
        sub = arr[b[1] - 3:b[3] + 4, int(0.04 * W):int(0.96 * W)].astype(np.int16)
        m = np.zeros(arr.shape[:2], np.uint8)
        m[b[1] - 3:b[3] + 4, int(0.04 * W):int(0.96 * W)] = (sub.max(axis=2) < 150).astype(np.uint8) * 255
        arr = cancella(arr, m, 5, 2)
    if lin:
        bb = unisci([L['box'] for L in lin])
        arr = cancella_zone(arr, lab, lin, [(0.04 * W, bb[1] - 0.06 * H, 0.96 * W, bb[3] + 4)], 110)
    img = Image.fromarray(arr)
    if la:
        b = unisci([L['box'] for L in la])
        scrivi(img, (0.06 * W, b[1] - 4, 0.94 * W, b[3] + 4), 'Quando la peschi:\n' + c['quando'], 20, 8, (20, 20, 24), 'SemiBold', ombra=False, interl=1.1)
    if lin:
        bb = unisci([L['box'] for L in lin])
        scrivi(img, (0.06 * W, bb[1] - 4, 0.94 * W, bb[3] + 4), 'FASE XYRIAN\n' + c['nome'].upper() + '\n' + c['fase'], 24, 9, (245, 245, 245), 'SemiBold', interl=1.12)
    return img

def xyr_stato(nome, arr, c):
    H, W = arr.shape[:2]
    lin, lab = linee_testo(arr, soglia=170)
    alte = [L for L in lin if L['box'][3] < 0.16 * H]
    basse = [L for L in lin if L['box'][1] > 0.6 * H]
    inv = np.ascontiguousarray(255 - arr)
    lb, _ = linee_testo(inv, (0, 0.4 * H, W, H), soglia=150, min_comp=2)
    zone = []
    for g in (alte, basse):
        if g:
            b = unisci([L['box'] for L in g]); zone.append((0.03 * W, b[1] - 4, 0.97 * W, b[3] + 4))
    arr = cancella_zone(arr, lab, alte + basse, zone, 150)
    if lb:
        b = unisci([L['box'] for L in lb])
        sub = arr[b[1] - 3:b[3] + 4, int(0.04 * W):int(0.96 * W)].astype(np.int16)
        m = np.zeros(arr.shape[:2], np.uint8)
        m[b[1] - 3:b[3] + 4, int(0.04 * W):int(0.96 * W)] = (sub.max(axis=2) < 150).astype(np.uint8) * 255
        arr = cancella(arr, m, 5, 2)
    img = Image.fromarray(arr)
    parti = c['testo'].split('. ', 1)
    if alte:
        b = unisci([L['box'] for L in alte])
        scrivi(img, (0.05 * W, b[1] - 4, 0.95 * W, b[3] + 4), c['nome'].upper() + '\nMetti questa carta accanto alla tua plancia.', 24, 9, (245, 245, 245), 'SemiBold', interl=1.1)
    if lb:
        b = unisci([L['box'] for L in lb])
        scrivi(img, (0.06 * W, b[1] - 4, 0.94 * W, b[3] + 4), parti[0] + '.', 24, 9, (20, 20, 24), 'SemiBold', ombra=False, interl=1.1)
    if basse and len(parti) > 1:
        b = unisci([L['box'] for L in basse])
        scrivi(img, (0.05 * W, b[1] - 4, 0.95 * W, b[3] + 4), parti[1], 24, 9, (245, 245, 245), 'SemiBold', interl=1.1)
    return img

def carta_xyr(nome, arr, c):
    k = c['_xyr']
    if k == 'oggetti':
        return carta_oggetto(nome, arr, c)
    return {'attivazioni': xyr_attivazione, 'esplorazione': xyr_esplorazione, 'eventi': xyr_evento, 'stati': xyr_stato}[k](nome, arr, c)

RUOTATE = {'supporto_11', 'supporto_12', 'supporto_22'}
# ---------------------------------------------------------------- Sangrevores

EFF_SANG = dict(EFFETTI)
EFF_SANG.update({
    's_infez': 'Prendi 1 Infezione.', 's_infez2': 'Prendi 2 Infezioni.',
    's_infez_riserva': 'Prendi 1 Infezione. Rimetti lo Spettro nella riserva.',
    's_perdi2_sangue': 'Perdi 2 Salute e prendi 1 Sangue contaminato.',
    's_sangue_infez': 'Prendi 1 Sangue contaminato e 1 Infezione.',
    's_sangue_infez_riserva': 'Prendi 1 Sangue contaminato e 1 Infezione. Rimetti lo Spettro nella riserva.',
    's_dono_re': 'Pesca 2 Sangue contaminato e tienine 1. Prendi 2 Infezioni.',
    's_sangue_o_2': 'Scarta 1 Sangue contaminato oppure perdi 2 Salute.',
    's_morso_infez': 'Se sei Ferito gravemente, muori. Altrimenti prendi 1 Ferita grave e 1 Infezione.',
    's_morso': 'Se sei Ferito gravemente, muori. Altrimenti prendi 1 Ferita grave.',
    's_morso_riserva': 'Se sei Ferito gravemente, muori. Altrimenti prendi 1 Ferita grave. Rimetti lo Spettro nella riserva.',
    's_sete': 'Perdi 1 Salute. Se non sei Sano e senza Ferite gravi, prendi 1 Ferita grave.',
    's_perdi1_riserva': 'Perdi 1 Salute. Rimetti il Ghoul nella riserva.',
    'mancato': 'Non succede nulla. Rimescola il mazzo degli Attacchi.',
})
EFF_OMBRA = {'perdi1': 'Perdi 1 Salute.', 'pericolo': 'Risolvi un Pericolo.', 'ferita': 'Prendi 1 Ferita grave.',
    'onda_stanza': 'Metti 1 Ghoul in ogni Corridoio con Ombre adiacente alla tua Stanza.',
    'onda_sezione': 'Metti 1 Ghoul in ogni Corridoio con Ombre della tua Sezione.',
    'onda_tutto': 'Metti 1 Ghoul in ogni Corridoio con Ombre della Struttura.',
    'sviluppo': 'Risolvi uno Sviluppo della sacca.', 'carta_o_oss': 'Scarta 1 carta Azione o spendi 1 Ossigeno.',
    'ogg_o_1': 'Scarta 1 Oggetto o perdi 1 Salute.', 'colpo_adiacenti': 'Infliggi 1 Colpo in ogni Corridoio adiacente.',
    'porta': 'Apri o chiudi 1 Porta nella Struttura.', 'gettone': 'Prendi 1 Equipaggiamento tattico a scelta.',
    'pesca1': 'Pesca 1 carta Azione.', 'infez': 'Prendi 1 Infezione.', 'rimescola': 'Rimescola il mazzo Ombra.'}

def testo_ombra(lst):
    out = []
    for e in lst:
        if e.startswith('ghoul'):
            out.append('Metti %s Ghoul nel Corridoio.' % e[5:])
        else:
            out.append(EFF_OMBRA.get(e, ''))
    return ' '.join(out)

def sang_attacco(nome, arr, c):
    H, W = arr.shape[:2]
    linee, lab = linee_testo(arr)
    alte = [L for L in linee if L['box'][3] < 0.22 * H and L['col'] == 'bianco']
    corpo = [L for L in linee if L['box'][1] > 0.48 * H and L['box'][0] > 0.27 * W and L['col'] == 'bianco']
    if not alte or not corpo:
        print('  attacco non riconosciuto', nome); return None
    tit = max(alte, key=lambda L: L['h'])
    seq = [c['adulto'], c['drone'], c['regina']]
    if len(set(seq)) == 1:
        corpo = [L for L in linee if L['box'][1] > 0.6 * H]
        cb = unisci([L['box'] for L in corpo])
        arr = cancella_zone(arr, lab, [tit] + corpo, [(0.05 * W, cb[1] - 6, 0.95 * W, cb[3] + 6)], 100)
        img = Image.fromarray(arr)
        tb = tit['box']
        scrivi(img, (0.12 * W, tb[1] - 6, 0.88 * W, tb[3] + 6), c['nome'], int(tit['h'] * 1.3), 11, (246, 246, 246), 'SemiBold', maiuscolo=True, interl=1.0)
        scrivi(img, (0.1 * W, cb[1] - 30, 0.9 * W, cb[3] + 30), EFF_SANG.get(seq[0], ''), 26, 10, (242, 242, 242), 'Medium', interl=1.1)
        return img
    gs = gruppi(corpo, 0.035 * H)
    if len(gs) != 3:
        seq2 = []
        for e in seq:
            if not seq2 or seq2[-1] != e:
                seq2.append(e)
        seq = seq2
    zone = [(0.28 * W, g[0]['box'][1] - 4, 0.985 * W, max(L['box'][3] for L in g) + 4) for g in gs]
    arr = cancella_zone(arr, lab, [tit] + corpo, zone, 110)
    img = Image.fromarray(arr)
    tb = tit['box']
    scrivi(img, (0.12 * W, tb[1] - 6, 0.88 * W, tb[3] + 6), c['nome'], int(tit['h'] * 1.3), 11, (246, 246, 246), 'SemiBold', maiuscolo=True, interl=1.0)
    if len(gs) != len(seq):
        print('  righe attacco', nome, len(gs), len(seq))
        gs = [corpo]; seq = [' '.join(EFF_SANG.get(e, '') for e in seq)]
        testi = seq
    else:
        testi = [EFF_SANG.get(e, '') for e in seq]
    for i, (g, t) in enumerate(zip(gs, testi)):
        gb = unisci([L['box'] for L in g])
        sopra = gs[i - 1][-1]['box'][3] if i > 0 else gb[1] - 30
        sotto = gs[i + 1][0]['box'][1] if i < len(gs) - 1 else H - 6
        y0 = max(gb[1] - 26, (sopra + gb[1]) / 2 + 3)
        y1 = min(gb[3] + 26, (gb[3] + sotto) / 2 - 3)
        scrivi(img, (0.3 * W, y0, 0.975 * W, y1), t, 24, 10, (242, 242, 242), 'Medium', interl=1.1)
    return img

def sang_ombra(nome, arr, c):
    H, W = arr.shape[:2]
    linee, lab = linee_testo(arr)
    alte = [L for L in linee if L['box'][3] < 0.2 * H and L['col'] == 'bianco']
    corpo = [L for L in linee if L['box'][1] > 0.55 * H and L['box'][0] > 0.22 * W]
    if not alte or not corpo:
        print('  ombra non riconosciuta', nome); return None
    tit = max(alte, key=lambda L: L['h'])
    gs = gruppi(corpo, 0.035 * H)
    if len(gs) == 3:
        fondo = [L for L in linee if L not in corpo and L['box'][1] > max(x['box'][3] for x in corpo) and L['box'][2] - L['box'][0] > 0.3 * W]
        if fondo:
            gs.append(fondo); corpo = corpo + fondo
    testi = [testo_ombra(e) for e in c['e']]
    extra = testo_ombra(c.get('sempre', []))
    if c.get('rimuovi'):
        extra = (extra + ' Rimuovi questa carta dal gioco.').strip()
    if len(gs) == 4:
        testi.append(extra)
    elif len(gs) == 3 and extra:
        testi[2] += ' ' + extra
    elif len(gs) != 3:
        print('  righe ombra', nome, len(gs))
        testi = ['  '.join('%d: %s' % (i + 1, t) for i, t in enumerate(testi)) + ' ' + extra]; gs = [corpo]
    zone = [(0.23 * W if i < 3 else 0.06 * W, g[0]['box'][1] - 4, 0.985 * W, max(L['box'][3] for L in g) + 4) for i, g in enumerate(gs)]
    arr = cancella_zone(arr, lab, [tit] + corpo, zone, 110)
    img = Image.fromarray(arr)
    tb = tit['box']
    scrivi(img, (0.08 * W, tb[1] - 8, 0.92 * W, tb[3] + 8), c['nome'], int(tit['h'] * 1.25), 11, (246, 246, 246), 'SemiBold', maiuscolo=True, interl=1.0)
    for i, (g, t) in enumerate(zip(gs, testi)):
        gb = unisci([L['box'] for L in g])
        sopra = gs[i - 1][-1]['box'][3] if i > 0 else gb[1] - 30
        sotto = gs[i + 1][0]['box'][1] if i < len(gs) - 1 else H - 6
        y0 = max(gb[1] - 26, (sopra + gb[1]) / 2 + 3)
        y1 = min(gb[3] + 26, (gb[3] + sotto) / 2 - 3)
        x0 = 0.26 * W if not (len(gs) == 4 and i == 3) else 0.08 * W
        scrivi(img, (x0, y0, 0.965 * W, y1), t, 23, 10, (242, 242, 242), 'Medium', interl=1.1)
    return img

def sang_infezione(nome, arr, c):
    H, W = arr.shape[:2]
    linee, lab = linee_testo(arr)
    alte = [L for L in linee if L['box'][3] < 0.19 * H]
    medie = [L for L in linee if 0.45 * H < L['box'][1] < 0.72 * H and L['col'] == 'bianco']
    if not medie:
        print('  infezione non riconosciuta', nome); return None
    tit = max(medie, key=lambda L: L['h'])
    sotto = [L for L in linee if L['box'][1] > tit['box'][3] + 2]
    zone = []
    if alte:
        ab = unisci([L['box'] for L in alte]); zone.append((0.06 * W, ab[1] - 3, 0.94 * W, ab[3] + 3))
    if sotto:
        sb = unisci([L['box'] for L in sotto]); zone.append((0.04 * W, tit['box'][3] + 22, 0.96 * W, min(H - 10, sb[3] + 4)))
    # il motto in rosso sotto il titolo sparisce: lo si copre scurendo la zona
    arr = cancella_zone(arr, lab, alte + [tit] + sotto, zone, 95)
    y_s = int(tit['box'][3] + 26)
    arr[y_s:int(0.975 * H), int(0.03 * W):int(0.97 * W)] = (arr[y_s:int(0.975 * H), int(0.03 * W):int(0.97 * W)] * 0.55).astype(arr.dtype)
    img = Image.fromarray(arr)
    if alte:
        scrivi(img, (0.08 * W, ab[1] - 8, 0.92 * W, ab[3] + 8), 'Quando Passi: puoi perdere 1 Salute per scartare tutte le Infezioni che hai in mano.', 26, 10, (246, 246, 246), 'SemiBold', interl=1.1)
    tb = tit['box']
    scrivi(img, (0.17 * W, tb[1] - 8, 0.83 * W, tb[3] + 8), c['nome'], int(tit['h'] * 1.2), 11, (250, 250, 250), 'Bold', maiuscolo=True, interl=0.95)
    scrivi(img, (0.07 * W, tb[3] + 34, 0.93 * W, 0.965 * H), c.get('testo', '') + '\nPoi rimetti questa carta nel mazzo Infezioni.', 27, 10, (244, 244, 244), 'Medium', interl=1.12)
    return img

def sang_sangue(nome, arr, c):
    H, W = arr.shape[:2]
    linee, lab = linee_testo(arr)
    alte = [L for L in linee if L['box'][3] < 0.11 * H and L['col'] == 'bianco']
    corpo = [L for L in linee if 0.6 * H < L['box'][1] < 0.885 * H]
    piede = [L for L in linee if L['box'][1] >= 0.885 * H]
    if not alte or not corpo:
        print('  sangue non riconosciuto', nome); return None
    tit = max(alte, key=lambda L: L['h'])
    motto = [L for L in linee if tit['box'][3] < L['box'][1] < 0.3 * H]
    cb = unisci([L['box'] for L in corpo])
    zone = [(0.04 * W, cb[1] - 4, 0.96 * W, cb[3] + 4)]
    if piede:
        pb = unisci([L['box'] for L in piede]); zone.append((0.1 * W, pb[1] - 3, 0.9 * W, pb[3] + 3))
    arr = cancella_zone(arr, lab, [tit] + corpo + piede, zone, 105)
    y0, y1 = int(tit['box'][3] + 10), int(0.215 * H)
    fascia = cv2.GaussianBlur(arr[y0:y1], (0, 0), 16).astype(float)
    sf = np.minimum(1.0, np.minimum(np.arange(y1 - y0), np.arange(y1 - y0)[::-1]) / 14.0)[:, None, None]
    arr[y0:y1] = (arr[y0:y1] * (1 - sf) + fascia * 0.75 * sf).astype(arr.dtype)
    img = Image.fromarray(arr)
    tb = tit['box']
    scrivi(img, (0.06 * W, tb[1] - 8, 0.94 * W, tb[3] + 8), c['nome'], int(tit['h'] * 1.25), 11, (250, 250, 250), 'SemiBold', maiuscolo=True, interl=0.95)
    scrivi(img, (0.07 * W, cb[1] - 16, 0.93 * W, cb[3] + 12), 'Azione (scarta 1 carta), una volta per Round:\n' + c.get('testo', ''), 26, 10, (244, 244, 244), 'Medium', interl=1.12)
    if piede:
        scrivi(img, (0.1 * W, pb[1] - 6, 0.9 * W, pb[3] + 6), 'SANGUE CONTAMINATO', int((pb[3] - pb[1]) * 1.15), 10, (250, 250, 250), 'Bold', interl=1.0)
    return img

def sang_re(nome, arr, c):
    H, W = arr.shape[:2]
    linee, lab = linee_testo(arr)
    sopra = [L for L in linee if L['box'][3] < 0.2 * H]
    agg = [L for L in linee if 0.4 * H < L['box'][1] < 0.6 * H]
    corpo = [L for L in linee if L['box'][1] > 0.62 * H]
    zone = []
    for g in (sopra, agg):
        if g:
            b = unisci([x['box'] for x in g]); zone.append((b[0] - 14, b[1] - 16, b[2] + 14, b[3] + 12))
    if corpo:
        cb = unisci([L['box'] for L in corpo]); zone.append((0.04 * W, cb[1] - 6, 0.96 * W, cb[3] + 6))
    arr = cancella_zone(arr, lab, sopra + agg + corpo, zone, 100)
    img = Image.fromarray(arr)
    for L, t in ((sopra, 'Scarta'), (agg, 'carte in più.')):
        if L:
            b = unisci([x['box'] for x in L]); cx = (b[0] + b[2]) / 2
            scrivi(img, (cx - 0.25 * W, b[1] - 6, cx + 0.25 * W, b[3] + 6), t, int(L[0]['h'] * 1.45), 10, (246, 246, 246), 'Medium', interl=1.0)
    if corpo:
        scrivi(img, (0.08 * W, cb[1] - 14, 0.92 * W, cb[3] + 14), c.get('testo', ''), 34, 10, (240, 240, 240), 'Medium')
    return img

def carta_sang(nome, arr, c):
    if nome.startswith('sang_attacco'):
        return sang_attacco(nome, arr, c)
    if nome.startswith('sang_evento'):
        return carta_evento(nome, arr, c, 0.14, 0.4 if nome == 'sang_evento_03' else 0.45)
    if nome.startswith('sang_re_'):
        return sang_re(nome, arr, c)
    if nome.startswith('sang_esplorazione'):
        return carta_esplorazione(nome, arr, c)
    if nome.startswith('sang_ombra'):
        return sang_ombra(nome, arr, c)
    if nome.startswith('sang_infezione'):
        return sang_infezione(nome, arr, c)
    if nome.startswith('sang_sangue'):
        return sang_sangue(nome, arr, c)
    return None

TIPI = [
    (re.compile(r'^sang_'), carta_sang),
    (re.compile(r'^xyr_'), carta_xyr),
    (re.compile(r'^neo_'), carta_neo),
    (re.compile(r'^azioni_|^contr_[a-z_]+_\d+$'), carta_azione),
    (re.compile(r'^oggetto_|^supporto_|^pers_|^contr_[a-z_]+_ogg'), carta_oggetto),
    (re.compile(r'^ferita_\d'), carta_ferita),
    (re.compile(r'^contaminazione_\d'), carta_contaminazione),
    (re.compile(r'^obiettivo_|^coop_\d|^compito_\d'), carta_obiettivo),
    (re.compile(r'^robot_\d'), carta_robot),
    (re.compile(r'^evento_\d'), carta_evento),
    (re.compile(r'^attacco_\d'), carta_attacco),
    (re.compile(r'^regina_\d'), carta_regina),
    (re.compile(r'^esplorazione_\d'), carta_esplorazione),
]

def traduci(nome):
    src = os.path.join(SRC, nome + '.webp')
    c = CARTE.get(nome)
    if c is None:
        return False
    for rx, f in TIPI:
        if rx.search(nome):
            arr = np.array(Image.open(src).convert('RGB'))
            ruotata = f is carta_oggetto and nome in RUOTATE
            if ruotata:
                arr = np.ascontiguousarray(np.rot90(arr, 1))
            img = f(nome, arr, c)
            if ruotata and img is not None:
                img = img.rotate(-90, expand=True)
            if img is not None:
                img.save(os.path.join(DST, nome + '.webp'), quality=88)
                return True
    return False

def stanza(nome, rgba, c):
    arr = np.ascontiguousarray(rgba[..., :3])
    H, W = arr.shape[:2]
    linee, lab = linee_testo(arr, (0.1 * W, 0.45 * H, 0.9 * W, 0.95 * H), soglia=165, min_comp=2)
    bianche = [L for L in linee if L['col'] == 'bianco' and len(L['mask_ids']) >= 4 and L['h'] >= 12]
    if not bianche:
        print('  stanza senza testo', nome); return None
    hm = max(L['h'] for L in bianche)
    tit = [L for L in bianche if L['h'] >= hm - 2][0]
    corpo = [L for L in linee if L['box'][1] > tit['box'][3] + 1 and L['box'][1] < tit['box'][3] + 0.33 * H and len(L['mask_ids']) >= 2]
    zone = []
    cb = None
    if corpo:
        cb = unisci([L['box'] for L in corpo]); zone.append((cb[0] - 30, cb[1] - 4, cb[2] + 30, cb[3] + 4))
    arr = cancella_zone(arr, lab, [tit] + corpo, zone, 120)
    img = Image.fromarray(arr)
    tb = tit['box']; cx = W / 2
    scrivi(img, (cx - 0.33 * W, tb[1] - 4, cx + 0.33 * W, tb[3] + 4), c['nome'], int(tit['h'] * 1.35), 10, (246, 246, 246), 'SemiBold', maiuscolo=True, interl=1.0)
    if cb is not None:
        lg = max(cb[2] - cb[0], 0.5 * W)
        scrivi(img, (cx - lg / 2, cb[1] - 4, cx + lg / 2, cb[3] + 8), prepara_testo(c.get('testo', '')), int(min(L['h'] for L in corpo) * 1.75), 8, (240, 240, 240), 'SemiBold', interl=1.1)
    out = np.dstack([np.array(img), rgba[..., 3]])
    return Image.fromarray(out, 'RGBA')

def zona_atterraggio(rgba, c):
    arr = np.ascontiguousarray(rgba[..., :3]).copy()
    box = (130, 262, 395, 440)
    sub = arr[box[1]:box[3], box[0]:box[2]].astype(np.int16)
    m = np.zeros(arr.shape[:2], np.uint8)
    m[box[1]:box[3], box[0]:box[2]] = (sub.max(axis=2) < 110).astype(np.uint8) * 255
    arr = cancella(arr, m, 7, 2)
    img = Image.fromarray(arr)
    scrivi(img, (135, 262, 390, 292), 'ZONA D\'ATTERRAGGIO', 22, 10, (20, 22, 24), 'Bold', ombra=False, interl=1.0)
    scrivi(img, (128, 300, 397, 440), 'Riempi la tua Cintura tattica con i segnalini delle caselle collegate\nOPPURE\ntira per il Rumore e sali sul Lander.', 19, 9, (20, 22, 24), 'SemiBold', ombra=False, interl=1.12)
    return Image.fromarray(np.dstack([np.array(img), rgba[..., 3]]), 'RGBA')

def traduci_stanze():
    src = os.path.join(R, 'assets', 'stanze'); dst = os.path.join(R, 'assets', 'stanze_it')
    os.makedirs(dst, exist_ok=True)
    per_img = {s['img']: s for s in D['stanze']}
    n = 0
    for f in sorted(os.listdir(src)):
        if not f.endswith('.webp'):
            continue
        k = f[:-5]
        c = per_img.get(k)
        if c is None:
            continue
        rgba = np.array(Image.open(os.path.join(src, f)).convert('RGBA'))
        img = zona_atterraggio(rgba, c) if c['id'] == 'landing_zone' else stanza(k, rgba, c)
        if img is not None:
            img.save(os.path.join(dst, f), quality=90); n += 1
    print('stanze tradotte:', n)

def aggiorna_esclusioni():
    """nell'esportazione si lasciano fuori le carte originali che hanno la versione italiana"""
    base = ['tests/*', 'build/*', 'ludoteca/*', 'tools/*', 'web/*']
    for cart, it in (('carte', 'carte_it'), ('stanze', 'stanze_it')):
        d = os.path.join(R, 'assets', it)
        for f in sorted(os.listdir(d)):
            if f.endswith('.webp'):
                base.append('assets/%s/%s' % (cart, f))
    p = os.path.join(R, 'export_presets.cfg')
    s = open(p).read()
    s = re.sub(r'exclude_filter="[^"]*"', 'exclude_filter="' + ', '.join(base) + '"', s, count=1)
    open(p, 'w').write(s)

if __name__ == '__main__':
    pref = sys.argv[1:]
    if not pref or 'stanze' in pref:
        traduci_stanze()
        if pref == ['stanze']:
            sys.exit(0)
    nomi = sorted(f[:-5] for f in os.listdir(SRC) if f.endswith('.webp'))
    if pref:
        nomi = [n for n in nomi if any(n.startswith(p) for p in pref)]
    fatte = 0
    for n in nomi:
        if traduci(n):
            fatte += 1
    print('carte tradotte:', fatte)
    aggiorna_esclusioni()

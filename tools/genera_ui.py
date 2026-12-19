#!/usr/bin/env python3
"""Grafica dell'interfaccia di Nemesis disegnata a mano (niente simboli dei font):
cornici a 9 fette con angoli smussati e bagliore, icone delle azioni, texture delle pareti 3D.
Uscita: assets/ui/*.png"""
import os, math
from PIL import Image, ImageDraw, ImageFilter

R = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(R, 'assets', 'ui')
os.makedirs(OUT, exist_ok=True)

S = 4  # sovracampionamento

def smussato(w, h, sm):
    return [(sm, 0), (w - sm, 0), (w, sm), (w, h - sm), (w - sm, h), (sm, h), (0, h - sm), (0, sm)]

def cornice(nome, w, h, sm, fondo, bordo, spess=2, alone=0, tacche=True, fondo2=None):
    W, H = w * S, h * S
    pad = alone * S
    img = Image.new('RGBA', (W + 2 * pad, H + 2 * pad), (0, 0, 0, 0))
    pts = [(x + pad, y + pad) for x, y in smussato(W - 1, H - 1, sm * S)]
    d = ImageDraw.Draw(img)
    d.polygon(pts, fill=fondo)
    if fondo2:
        # sfumatura verticale leggera
        g = Image.new('RGBA', img.size, (0, 0, 0, 0))
        gd = ImageDraw.Draw(g)
        for y in range(img.size[1]):
            t = y / img.size[1]
            c = tuple(int(fondo[i] * (1 - t) + fondo2[i] * t) for i in range(4))
            gd.line([(0, y), (img.size[0], y)], fill=c)
        m = Image.new('L', img.size, 0)
        ImageDraw.Draw(m).polygon(pts, fill=255)
        img.paste(g, (0, 0), m)
    if alone:
        lv = Image.new('RGBA', img.size, (0, 0, 0, 0))
        ImageDraw.Draw(lv).line(pts + [pts[0]], fill=bordo, width=spess * S * 2)
        lv = lv.filter(ImageFilter.GaussianBlur(alone * S * 0.6))
        img = Image.alpha_composite(lv, img)
        d = ImageDraw.Draw(img)
    d.line(pts + [pts[0]], fill=bordo, width=spess * S)
    if tacche:
        # tacche decorative sugli angoli smussati
        c2 = tuple(min(255, int(v * 1.25)) for v in bordo[:3]) + (255,)
        L = sm * S * 1.6
        x0, y0 = pad, pad
        d.line([(x0 + sm * S + 6 * S, y0 + 4 * S), (x0 + sm * S + 6 * S + L, y0 + 4 * S)], fill=c2, width=S * 2)
        x1, y1 = pad + W - 1, pad + H - 1
        d.line([(x1 - sm * S - 6 * S - L, y1 - 4 * S), (x1 - sm * S - 6 * S, y1 - 4 * S)], fill=c2, width=S * 2)
    img = img.resize((img.size[0] // S, img.size[1] // S), Image.LANCZOS)
    img.save(os.path.join(OUT, nome + '.png'))

TEAL = (70, 210, 180, 255)
# pannelli
cornice('pannello', 96, 96, 14, (6, 16, 18, 236), (48, 140, 122, 255), 2, 0, True, (4, 10, 12, 240))
cornice('pannello_chiaro', 96, 96, 14, (10, 26, 28, 245), (80, 200, 170, 255), 2, 0, True, (6, 16, 18, 245))
cornice('richiesta', 120, 96, 18, (8, 20, 22, 245), (240, 200, 70, 255), 3, 6, True, (5, 12, 14, 248))
# bottoni
cornice('bottone', 64, 48, 10, (10, 34, 32, 255), (60, 170, 145, 255), 2, 0, False, (6, 20, 20, 255))
cornice('bottone_su', 64, 48, 10, (16, 60, 54, 255), (120, 240, 205, 255), 2, 0, False, (10, 36, 34, 255))
cornice('bottone_giu', 64, 48, 10, (30, 96, 82, 255), (200, 255, 235, 255), 3, 0, False, (18, 60, 52, 255))
cornice('bottone_off', 64, 48, 10, (10, 16, 18, 230), (40, 64, 62, 255), 2, 0, False, (8, 12, 14, 230))
cornice('bottone_rosso', 64, 48, 10, (50, 12, 14, 255), (230, 80, 80, 255), 2, 0, False, (30, 8, 10, 255))

# ---------------------------------------------------------------- icone delle azioni (96x96, bianche: si colorano in Godot)
N = 96 * S
def nuova():
    im = Image.new('RGBA', (N, N), (0, 0, 0, 0))
    return im, ImageDraw.Draw(im)

def salva(im, nome):
    im = im.resize((96, 96), Image.LANCZOS)
    im.save(os.path.join(OUT, 'az_' + nome + '.png'))

def P(x, y):
    return (x * S, y * S)

def freccia(d, x0, y, x1, sp=7, punta=16, col=(255, 255, 255, 255)):
    d.line([P(x0, y), P(x1 - punta * 0.6, y)], fill=col, width=sp * S)
    d.polygon([P(x1, y), P(x1 - punta, y - punta * 0.75), P(x1 - punta, y + punta * 0.75)], fill=col)

B = (255, 255, 255, 255)

# muovi: due impronte e freccia
im, d = nuova()
freccia(d, 14, 48, 84, 8, 22)
d.ellipse([P(18, 20), P(34, 36)], fill=B); d.ellipse([P(40, 60), P(56, 76)], fill=B)
salva(im, 'muovi')
# movimento cauto: freccia + scudo
im, d = nuova()
freccia(d, 8, 30, 62, 7, 18)
d.polygon([P(50, 46), P(86, 46), P(86, 66), P(68, 88), P(50, 66)], outline=B, width=6 * S)
salva(im, 'cauto')
# sparo: mirino
im, d = nuova()
d.ellipse([P(18, 18), P(78, 78)], outline=B, width=6 * S)
for a, b in [((48, 6), (48, 30)), ((48, 66), (48, 90)), ((6, 48), (30, 48)), ((66, 48), (90, 48))]:
    d.line([P(*a), P(*b)], fill=B, width=6 * S)
d.ellipse([P(43, 43), P(53, 53)], fill=B)
salva(im, 'sparo')
# raffica: tre proiettili verso un corridoio
im, d = nuova()
for k, y in enumerate((26, 48, 70)):
    d.rounded_rectangle([P(10 + k * 6, y - 6), P(52 + k * 6, y + 6)], 6 * S, fill=B)
    d.polygon([P(52 + k * 6, y - 6), P(66 + k * 6, y), P(52 + k * 6, y + 6)], fill=B)
d.line([P(82, 12), P(82, 84)], fill=B, width=5 * S)
salva(im, 'raffica')
# corpo a corpo: pugno stilizzato (rettangoli)
im, d = nuova()
d.rounded_rectangle([P(22, 30), P(74, 70)], 10 * S, fill=B)
for k in range(4):
    d.line([P(34 + k * 12, 30), P(34 + k * 12, 50)], fill=(0, 0, 0, 0), width=3 * S)
d.rounded_rectangle([P(30, 66), P(64, 88)], 6 * S, fill=B)
d.polygon([P(8, 40), P(20, 34), P(20, 58), P(8, 52)], fill=B)
salva(im, 'corpo')
# raccogli / usa oggetto: cassa
im, d = nuova()
d.rectangle([P(16, 34), P(80, 82)], outline=B, width=6 * S)
d.line([P(16, 50), P(80, 50)], fill=B, width=5 * S)
d.rectangle([P(40, 44), P(56, 58)], fill=B)
d.polygon([P(48, 8), P(62, 24), P(34, 24)], fill=B)
salva(im, 'oggetto')
# usa stanza: esagono con punto
im, d = nuova()
pts = [P(48 + 38 * math.cos(math.radians(90 + 60 * k)), 48 + 38 * math.sin(math.radians(90 + 60 * k))) for k in range(6)]
d.line(pts + [pts[0]], fill=B, width=6 * S)
d.rectangle([P(38, 38), P(58, 58)], fill=B)
salva(im, 'stanza')
# scambio: due frecce opposte
im, d = nuova()
freccia(d, 12, 34, 84, 7, 18)
d.line([P(84 - 0, 62), P(12 + 11, 62)], fill=B, width=7 * S)
d.polygon([P(12, 62), P(28, 50), P(28, 74)], fill=B)
salva(im, 'scambio')
# sicurezza: scudo pieno
im, d = nuova()
d.polygon([P(20, 14), P(76, 14), P(76, 48), P(48, 86), P(20, 48)], fill=B)
d.polygon([P(32, 26), P(64, 26), P(64, 46), P(48, 68), P(32, 46)], fill=(0, 0, 0, 0))
salva(im, 'sicurezza')
# cintura tattica: tre caselle
im, d = nuova()
d.rounded_rectangle([P(8, 36), P(88, 62)], 8 * S, outline=B, width=5 * S)
for k in range(3):
    d.rectangle([P(18 + k * 24, 30), P(34 + k * 24, 68)], fill=B)
salva(im, 'tattico')
# robot
im, d = nuova()
d.rounded_rectangle([P(24, 26), P(72, 64)], 8 * S, outline=B, width=6 * S)
d.ellipse([P(36, 38), P(46, 48)], fill=B); d.ellipse([P(52, 38), P(62, 48)], fill=B)
d.line([P(48, 26), P(48, 12)], fill=B, width=5 * S); d.ellipse([P(43, 6), P(53, 16)], fill=B)
d.rectangle([P(30, 66), P(40, 86)], fill=B); d.rectangle([P(56, 66), P(66, 86)], fill=B)
salva(im, 'robot')
# passa: due barre (pausa)
im, d = nuova()
d.rectangle([P(28, 20), P(42, 76)], fill=B); d.rectangle([P(54, 20), P(68, 76)], fill=B)
salva(im, 'passa')
# generica: rombo
im, d = nuova()
d.polygon([P(48, 10), P(86, 48), P(48, 86), P(10, 48)], outline=B, width=6 * S)
salva(im, 'altro')
# diario: righe
im, d = nuova()
for k in range(4):
    d.rectangle([P(18, 20 + k * 16), P(78 - (k % 2) * 16, 28 + k * 16)], fill=B)
salva(im, 'diario')

# ---------------------------------------------------------------- texture delle pareti 3D: pannelli metallici scuri
import random
random.seed(7)
W, H = 512, 256
im = Image.new('RGB', (W, H), (48, 58, 62))
d = ImageDraw.Draw(im)
for x0 in range(0, W, 128):
    d.rectangle([x0 + 3, 6, x0 + 124, H - 7], fill=(70, 82, 86), outline=(30, 36, 39), width=3)
    d.rectangle([x0 + 14, 22, x0 + 113, 98], fill=(60, 71, 75), outline=(92, 108, 112), width=2)
    d.rectangle([x0 + 14, 118, x0 + 113, H - 22], fill=(56, 66, 70), outline=(88, 102, 106), width=2)
    for k in range(5):
        d.line([(x0 + 24, 132 + k * 18), (x0 + 103, 132 + k * 18)], fill=(36, 42, 45), width=4)
    # spia
    d.rectangle([x0 + 100, 30, x0 + 108, 38], fill=(110, 220, 190))
    for k in range(4):
        d.ellipse([x0 + 8 + (k % 2) * 108, 10 + (k // 2) * (H - 26), x0 + 14 + (k % 2) * 108, 16 + (k // 2) * (H - 26)], fill=(110, 124, 128))
# fascia bassa scura e striscia di pericolo sottile
d.rectangle([0, H - 7, W, H], fill=(22, 26, 28))
for x in range(-H, W, 24):
    d.polygon([(x, 0), (x + 12, 0), (x + 18, 6), (x + 6, 6)], fill=(150, 122, 40))
# rumore
px = im.load()
for _ in range(9000):
    x, y = random.randrange(W), random.randrange(H)
    v = random.randint(-10, 10)
    r, g, b = px[x, y]
    px[x, y] = (max(0, r + v), max(0, g + v), max(0, b + v))
im.save(os.path.join(OUT, 'parete.png'))
print('grafica UI in', OUT)

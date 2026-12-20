class_name VistaMappa
extends Control
## Disegno 2D della Struttura con le tessere originali: stanze, corridoi, porte, segnalini, Intrusi e personaggi.
## Pan, zoom e rotazione con mouse/rotella e con le dita (ToccoMappa).

signal cliccato(cosa: String, chiave: String)

var r = null
var evidenzia = {}          # chiave stanza/corridoio -> true (opzioni cliccabili)
var zoom = 0.6
var offset = Vector2(40, 30)
var angolo = 0.0
var tocco = ToccoMappa.new()
var tex = {}
var font: Font
var font_titoli: Font
var trascina = false
var ultimo = Vector2.ZERO
var tempo = 0.0

const R_STANZA := Mappa.R_STANZA
const COL_SEZ := {"A": Color(0.25, 0.85, 0.6), "B": Color(0.35, 0.55, 1.0), "C": Color(0.95, 0.3, 0.45)}
const COL_INTRUSO := Color(0.55, 0.9, 0.75)

func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	font = load("res://assets/font/Exo2.ttf")
	font_titoli = load("res://assets/font/Oxanium.ttf")
	resized.connect(func():
		if not mossa_utente and size.x > 50 and size.y > 50:
			adatta())

var _adattata := false
var mossa_utente := false   # dopo un pan/zoom a mano la mappa non si reinquadra da sola

func _process(d: float) -> void:
	tempo += d
	if not evidenzia.is_empty():
		queue_redraw()

func t(path: String) -> Texture2D:
	if path == "":
		return null
	if not tex.has(path):
		tex[path] = Testi.carica_tradotta(path)
	return tex[path]

func trasf() -> Transform2D:
	var c = size * 0.5
	var m = Transform2D.IDENTITY
	m = m.translated(-c).rotated(angolo).translated(c)
	return m * Transform2D(0.0, Vector2(zoom, zoom), 0.0, offset)

func adatta() -> void:
	# inquadra le stanze scoperte e le caselle vicine (tutta la Struttura all'inizio è troppo piccola)
	var rect := Rect2()
	var primo := true
	var dove: Array = []
	if r != null:
		for s in r.stanze:
			dove.append(s)
			for d in ["NE", "E", "SE", "SW", "W", "NW"]:
				var v = Mappa.vicina(s, d)
				if v != "" and r.corridoi.has(Mappa.chiave_corr(s, v)):
					dove.append(v)
	if dove.is_empty():
		var dim: Vector2 = Mappa.dimensione()
		rect = Rect2(Vector2.ZERO, dim)
	else:
		for s in dove:
			var c: Vector2 = Mappa.centro(s)
			var rr: float = Mappa.raggio(s) * 1.1
			var q := Rect2(c - Vector2(rr, rr), Vector2(rr, rr) * 2)
			rect = q if primo else rect.merge(q)
			primo = false
	rect = rect.grow(60)
	zoom = minf(size.x / rect.size.x, size.y / rect.size.y)
	zoom = clampf(zoom, 0.15, 1.15)
	offset = size * 0.5 - rect.get_center() * zoom
	angolo = 0.0
	_adattata = size.x > 50
	mossa_utente = false
	queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.03, 0.05, 0.06))
	if r == null:
		return
	draw_set_transform_matrix(trasf())
	_disegna_griglia()
	for k in r.corridoi:
		_disegna_corridoio(k)
	for s in r.stanze:
		_disegna_stanza(s)
	for k in r.corridoi:
		_disegna_contenuto_corridoio(k)
	for s in r.stanze:
		_disegna_contenuto_stanza(s)
	_disegna_evidenze()
	draw_set_transform_matrix(Transform2D.IDENTITY)

func hex_punti(c: Vector2, rr: float) -> PackedVector2Array:
	var p = PackedVector2Array()
	for k in 6:
		var a = deg_to_rad(90.0 + 60.0 * k)
		p.append(c + Vector2(cos(a), sin(a)) * rr)
	return p

func _disegna_griglia() -> void:
	for s in Mappa.tutte():
		if r.stanze.has(s):
			continue
		var c = Mappa.centro(s)
		var col: Color = COL_SEZ[Mappa.sezione(s)]
		col.a = 0.18
		var pts = hex_punti(c, Mappa.raggio(s) * 0.95)
		pts.append(pts[0])
		draw_polyline(pts, col, 3.0, true)

func _disegna_corridoio(k: String) -> void:
	var c: Dictionary = r.corridoi[k]
	var tr = Mappa.tratto_corr(k)
	var a: Vector2 = tr[0]
	var b: Vector2 = tr[1]
	var ang = (b - a).angle()
	var lung = a.distance_to(b)
	var m = (a + b) * 0.5
	var tx: Texture2D = t("res://assets/corridoi/rinforzato.webp" if c.rinf else ("res://assets/corridoi/%s.webp" % c.img if c.img != "" else ""))
	# la tessera ha il corridoio in orizzontale: copre il tratto fra le due stanze, con le punte di lato
	draw_set_transform_matrix(trasf() * Transform2D(ang, m))
	var alto = lung * Mappa.ASPETTO_CORR
	if tx:
		draw_texture_rect(tx, Rect2(-lung * 0.5, -alto * 0.5, lung, alto), false)
	else:
		draw_rect(Rect2(-lung * 0.5, -alto * 0.3, lung, alto * 0.6), Color(0.12, 0.16, 0.18))
	draw_set_transform_matrix(trasf())
	# valore di Rumore (il corridoio rinforzato vale 0)
	if c.rinf:
		_targhetta(m, "0", Color(0.98, 0.82, 0.15), Color(0.05, 0.05, 0.05))

func _targhetta(p: Vector2, txt: String, fondo: Color, testo: Color, rr := 18.0) -> void:
	draw_circle(p, rr, fondo)
	draw_arc(p, rr, 0, TAU, 24, Color(0, 0, 0, 0.6), 2.0)
	var sz = font_titoli.get_string_size(txt, HORIZONTAL_ALIGNMENT_CENTER, -1, 24)
	draw_string(font_titoli, p + Vector2(-sz.x * 0.5, 9), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, testo)

func _disegna_stanza(s: String) -> void:
	var c = Mappa.centro(s)
	var st: Dictionary = r.stanze[s]
	var def: Dictionary = r.def_stanza(st.def)
	var col: Color = COL_SEZ[Mappa.sezione(s)]
	var rr = Mappa.raggio(s)
	var pts = hex_punti(c, rr)
	if st.def == "hibernatorium" and not r.hib_scoperto:
		draw_colored_polygon(pts, Color(0.06, 0.1, 0.16))
		var p2 = pts.duplicate()
		p2.append(pts[0])
		draw_polyline(p2, col, 4.0, true)
		_testo_centrato(c + Vector2(0, -10), "IBERNATORIO", 26, Color(0.7, 0.85, 1.0))
		_testo_centrato(c + Vector2(0, 24), "non scoperto", 20, Color(0.6, 0.7, 0.8))
		return
	var tx: Texture2D = t("res://assets/stanze/%s.webp" % def.get("img", "")) if def.get("img", "") != "" else null
	if tx:
		draw_texture_rect(tx, Rect2(c - Vector2(R_STANZA, R_STANZA) * 1.02, Vector2(R_STANZA, R_STANZA) * 2.04), false)
	else:
		draw_colored_polygon(pts, Color(0.08, 0.13, 0.2))
		_testo_centrato(c + Vector2(0, -40), def.nome.to_upper(), 24, Color(0.75, 0.9, 1.0))
		_testo_centrato(c + Vector2(0, -8), "Tira per il Rumore e ibernati", 17, Color(0.7, 0.8, 0.9))
		_testo_centrato(c + Vector2(0, 18), "ATTIVO" if r.hib_attivo else "SPENTO", 22, Color(0.4, 1, 0.6) if r.hib_attivo else Color(1, 0.4, 0.4))
	var p2 = pts.duplicate()
	p2.append(pts[0])
	draw_polyline(p2, col.darkened(0.2), 3.0, true)

func _testo_centrato(p: Vector2, txt: String, dim: int, col: Color, f: Font = null) -> void:
	var ff = f if f else font_titoli
	var sz = ff.get_string_size(txt, HORIZONTAL_ALIGNMENT_CENTER, -1, dim)
	draw_string_outline(ff, p + Vector2(-sz.x * 0.5, dim * 0.35), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, dim, 6, Color(0, 0, 0, 0.85))
	draw_string(ff, p + Vector2(-sz.x * 0.5, dim * 0.35), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, dim, col)

func _disegna_contenuto_corridoio(k: String) -> void:
	var c: Dictionary = r.corridoi[k]
	var e = Mappa.estremi(k)
	var a = Mappa.centro(e[0])
	var b = Mappa.centro(e[1])
	var m = Mappa.centro_tunnel(k)
	var dirv = (b - a).normalized()
	# porta
	if c.porta_slot:
		var lato: String = c.porta_lato
		var pp: Vector2 = Mappa.centro(lato) + (m - Mappa.centro(lato)).normalized() * (Mappa.raggio(lato) * 0.88)
		var col = Color(0.4, 0.8, 1.0)
		if c.porta == "chiusa":
			col = Color(1.0, 0.55, 0.15)
		elif c.porta == "distrutta":
			col = Color(0.45, 0.45, 0.45)
		var nrm = dirv.orthogonal() * 40.0
		draw_line(pp - nrm, pp + nrm, Color(0, 0, 0), 16.0)
		draw_line(pp - nrm, pp + nrm, col, 10.0 if c.porta == "chiusa" else 4.0)
	# segnalino Rumore
	if c.seg:
		var q = m + dirv.orthogonal() * 62.0
		_icona_rumore(q)
	# intrusi
	var lst: Array = r.intrusi_corr(k)
	for j in lst.size():
		var x: Dictionary = lst[j]
		var off = dirv * ((j - (lst.size() - 1) * 0.5) * 46.0) - dirv.orthogonal() * 6.0
		_disegna_intruso(m + off, x, 0.7)

func _icona_rumore(q: Vector2) -> void:
	var tri = PackedVector2Array([q + Vector2(0, -24), q + Vector2(22, 16), q + Vector2(-22, 16)])
	draw_colored_polygon(tri, Color(0.98, 0.8, 0.12))
	var t2 = tri.duplicate()
	t2.append(tri[0])
	draw_polyline(t2, Color(0.1, 0.08, 0), 3.0, true)
	for k in 3:
		draw_arc(q + Vector2(0, 8), 5.0 + k * 5.0, deg_to_rad(200), deg_to_rad(340), 8, Color(0.1, 0.08, 0), 2.0)

const FIG_NEO := {"A": "larvae", "B": "slasher", "C": "ironclad", "D": "firespitter", "E": "crawlmine", "X": "breeder", "Q": "queen"}

func _disegna_intruso(p: Vector2, x: Dictionary, sc := 0.8) -> void:
	if x.get("tipo", "") == "Y":
		var ty: Texture2D = t("res://assets/segnalini/xyr_fig_%d.webp" % (x.id % 3))
		var dy: float = 100.0 * sc / 0.8
		draw_circle(p + Vector2(0, dy * 0.1), dy * 0.44, Color(0, 0, 0, 0.6))
		draw_circle(p, dy * 0.42, Color(0.04, 0.12, 0.25, 0.85))
		draw_arc(p, dy * 0.42, 0, TAU, 32, Color(0.95, 0.3, 0.3) if x.get("ferito", false) else Color(0.35, 0.75, 1.0), 3.5)
		if ty:
			var tsy = ty.get_size()
			var ry = tsy * (dy / maxf(tsy.x, tsy.y))
			draw_texture_rect(ty, Rect2(p - ry * 0.5, ry), false)
		if x.colpi > 0:
			_targhetta(p + Vector2(dy * 0.38, -dy * 0.38), str(x.colpi), Color(0.85, 0.1, 0.1), Color(1, 1, 1), 14.0)
		return
	if x.has("tipo"):
		var txn: Texture2D = t("res://assets/segnalini/neo_fig_%s.webp" % FIG_NEO.get(x.tipo, "slasher"))
		var dn: float = {"A": 62.0, "X": 80.0, "Q": 130.0}.get(x.tipo, 88.0) * sc / 0.8
		draw_circle(p + Vector2(0, dn * 0.1), dn * 0.44, Color(0, 0, 0, 0.6))
		draw_circle(p, dn * 0.42, Color(0.32, 0.08, 0.06, 0.85))
		draw_arc(p, dn * 0.42, 0, TAU, 32, Color(0.95, 0.45, 0.2) if x.tipo != "X" else Color(0.85, 0.75, 0.4), 3.0)
		if txn:
			var tsn = txn.get_size()
			var rn = tsn * (dn / maxf(tsn.x, tsn.y))
			draw_texture_rect(txn, Rect2(p - rn * 0.5, rn), false)
		if x.colpi > 0:
			_targhetta(p + Vector2(dn * 0.38, -dn * 0.38), str(x.colpi), Color(0.85, 0.1, 0.1), Color(1, 1, 1), 14.0)
		return
	var nomi = {"larva": "fig_larva", "adulto": "fig_adulto", "drone": "fig_drone", "regina": "fig_regina"}
	var tx: Texture2D = t("res://assets/segnalini/%s.webp" % nomi[x.t])
	var dim = {"larva": 60.0, "adulto": 86.0, "drone": 100.0, "regina": 130.0}[x.t] * sc / 0.8
	draw_circle(p + Vector2(0, dim * 0.08), dim * 0.42, Color(0, 0, 0, 0.55))
	if tx:
		var ts = tx.get_size()
		var rr = ts * (dim / maxf(ts.x, ts.y))
		draw_texture_rect(tx, Rect2(p - rr * 0.5, rr), false)
	if x.colpi > 0:
		_targhetta(p + Vector2(dim * 0.38, -dim * 0.38), str(x.colpi), Color(0.85, 0.1, 0.1), Color(1, 1, 1), 14.0)

func _disegna_contenuto_stanza(s: String) -> void:
	var c = Mappa.centro(s)
	var st: Dictionary = r.stanze[s]
	# segnalini di stato a sinistra
	var y = -60.0
	if st.fuoco:
		_icona_fuoco(c + Vector2(-R_STANZA * 0.62, y))
		y += 48
	if st.guasto:
		_icona_guasto(c + Vector2(-R_STANZA * 0.62, y))
		y += 48
	for k in st.sic:
		_icona_scudo(c + Vector2(R_STANZA * 0.62, -60 + k * 42))
	if st.def == "nest":
		for k in r.uova:
			var tx: Texture2D = t("res://assets/segnalini/uovo.webp")
			if tx:
				draw_texture_rect(tx, Rect2(c + Vector2(-70 + k * 30, 40), Vector2(36, 36)), false)
	# Xyrian: Tracce, Oggetti lasciati, segnalino Alleanza
	if r.xyr:
		var xs: Array = []
		if s in r.tracce:
			xs.append("xyr_traccia")
		for k in r.xyr_oggetti.get(s, 0):
			xs.append("xyr_oggetto_tok")
		if r.alleanza_stanza == s:
			xs.append("xyr_alleanza_tok")
		for k in xs.size():
			var tx2: Texture2D = t("res://assets/segnalini/%s.webp" % xs[k])
			if tx2:
				draw_texture_rect(tx2, Rect2(c + Vector2(-R_STANZA * 0.25 + k * 48.0, R_STANZA * 0.5) - Vector2(22, 22), Vector2(44, 44)), false)
	# UAV dell'Operatrice
	if not r.uav.is_empty() and r.uav.get("pos", "") == s:
		_icona_uav(c + Vector2(-R_STANZA * 0.5, R_STANZA * 0.45))
	# robot
	if r.robot.rivelato and r.robot.pos == s:
		_icona_robot(c + Vector2(R_STANZA * 0.55, R_STANZA * 0.45))
	# personaggi
	var pres: Array = []
	for p in r.pg:
		if p.stato == "attivo" and p.pos == s:
			pres.append(p)
		elif p.stato == "morto" and p.get("corpo", "") == s and r.modo == "coop":
			pres.append(p)
	for j in pres.size():
		var p: Dictionary = pres[j]
		var pos = c + Vector2((j - (pres.size() - 1) * 0.5) * 70.0, 30.0)
		_disegna_pg(pos, p)
	# intrusi
	var lst: Array = r.intrusi_in(s)
	for j in lst.size():
		var pos = c + Vector2((j - (lst.size() - 1) * 0.5) * 62.0, -40.0)
		_disegna_intruso(pos, lst[j], 0.8)

func _disegna_pg(pos: Vector2, p: Dictionary) -> void:
	var col = Color(p.colore)
	var morto: bool = p.stato == "morto"
	draw_circle(pos, 34, Color(0, 0, 0, 0.7))
	var tx: Texture2D = t("res://assets/segnalini/ritratto_%s.webp" % p.get("volto", p.id))
	if tx:
		var ts = tx.get_size()
		var lato = minf(ts.x, ts.y)
		var src = Rect2((ts.x - lato) * 0.5, 0, lato, lato)
		draw_texture_rect_region(tx, Rect2(pos - Vector2(30, 30), Vector2(60, 60)), src, Color(0.45, 0.45, 0.45) if morto else Color.WHITE)
	draw_arc(pos, 32, 0, TAU, 32, col, 6.0, true)
	if r.corrente == p.i:
		draw_arc(pos, 40 + sin(tempo * 5.0) * 3.0, 0, TAU, 32, Color(1, 1, 1, 0.9), 3.0, true)
	if morto:
		draw_line(pos + Vector2(-26, -26), pos + Vector2(26, 26), Color(0.9, 0.1, 0.1), 6)
		draw_line(pos + Vector2(26, -26), pos + Vector2(-26, 26), Color(0.9, 0.1, 0.1), 6)

func _icona_fuoco(p: Vector2) -> void:
	var pts = PackedVector2Array()
	for k in 24:
		var a = TAU * k / 24.0
		var rr = 18.0 + (8.0 if k % 4 == 0 else 0.0)
		pts.append(p + Vector2(sin(a), -cos(a)) * rr * Vector2(0.8, 1.1))
	draw_colored_polygon(pts, Color(1.0, 0.45, 0.05))
	draw_circle(p + Vector2(0, 6), 9, Color(1, 0.85, 0.2))

func _icona_guasto(p: Vector2) -> void:
	for k in 8:
		var a = TAU * k / 8.0
		draw_line(p, p + Vector2(cos(a), sin(a)) * 22, Color(0.75, 0.75, 0.78), 9)
	draw_circle(p, 15, Color(0.7, 0.7, 0.73))
	draw_circle(p, 7, Color(0.15, 0.15, 0.17))

func _icona_scudo(p: Vector2) -> void:
	var pts = PackedVector2Array([p + Vector2(-17, -18), p + Vector2(17, -18), p + Vector2(17, 2), p + Vector2(0, 20), p + Vector2(-17, 2)])
	draw_colored_polygon(pts, Color(0.85, 0.92, 1.0))
	var p2 = pts.duplicate()
	p2.append(pts[0])
	draw_polyline(p2, Color(0.1, 0.3, 0.6), 3.0, true)

func _icona_uav(p: Vector2) -> void:
	var col = Color(0.85, 0.78, 0.25)
	for d in [Vector2(-16, -12), Vector2(16, -12), Vector2(-16, 12), Vector2(16, 12)]:
		draw_line(p, p + d, Color(0.15, 0.15, 0.15), 5)
		draw_arc(p + d, 9, 0, TAU, 16, col, 3.0, true)
	draw_circle(p, 9, Color(0.2, 0.22, 0.25))
	draw_circle(p, 4, Color(1.0, 0.35, 0.2))

func _icona_robot(p: Vector2) -> void:
	draw_rect(Rect2(p - Vector2(22, 14), Vector2(44, 26)), Color(0.9, 0.9, 0.95))
	draw_circle(p + Vector2(-9, 0), 5, Color(0.1, 0.2, 0.3))
	draw_circle(p + Vector2(9, 0), 5, Color(0.1, 0.2, 0.3))
	draw_line(p + Vector2(0, -14), p + Vector2(0, -24), Color(0.9, 0.9, 0.95), 4)
	if r.robot.guasto:
		_icona_guasto(p + Vector2(22, -18))

func _disegna_evidenze() -> void:
	var a = 0.55 + 0.35 * sin(tempo * 4.0)
	for k in evidenzia:
		if r.stanze.has(k) or Mappa.cr(k) != Vector2i.ZERO and not k.contains("|"):
			if k.contains("|"):
				continue
			var pts = hex_punti(Mappa.centro(k), Mappa.raggio(k) * 1.04)
			pts.append(pts[0])
			draw_polyline(pts, Color(1, 0.95, 0.3, a), 10.0, true)
		if k.contains("|"):
			var e = Mappa.estremi(k)
			var p0 = Mappa.centro(e[0])
			var p1 = Mappa.centro(e[1])
			var m = Mappa.centro_tunnel(k)
			var dirv = (p1 - p0).normalized()
			draw_line(m - dirv * 60, m + dirv * 60, Color(1, 0.95, 0.3, a), 18.0)

# ---------------------------------------------------------------------
#  Input
# ---------------------------------------------------------------------

func _gui_input(e: InputEvent) -> void:
	var g = tocco.evento(e)
	if not g.is_empty():
		if g.dita >= 2 or g.sposta != Vector2.ZERO:
			_adattata = true
			mossa_utente = true
			offset += _ruota_inv(g.sposta)
			if g.zoom != 1.0:
				_zoom_su(g.centro, g.zoom)
			if g.ruota != 0.0:
				angolo += g.ruota
			queue_redraw()
		if g.clic:
			_clic(g.centro)
		accept_event()
		return
	if ToccoMappa.mouse_finto(e):
		return
	if e is InputEventMouseButton:
		if e.button_index == MOUSE_BUTTON_WHEEL_UP and e.pressed:
			_zoom_su(e.position, 1.1)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN and e.pressed:
			_zoom_su(e.position, 1.0 / 1.1)
		elif e.button_index == MOUSE_BUTTON_LEFT:
			if e.pressed:
				trascina = true
				ultimo = e.position
				_premuto = e.position
			else:
				trascina = false
				if e.position.distance_to(_premuto) < 8:
					_clic(e.position)
		elif e.button_index == MOUSE_BUTTON_RIGHT and e.pressed:
			adatta()
		accept_event()
	elif e is InputEventMouseMotion and trascina:
		mossa_utente = true
		offset += _ruota_inv(e.position - ultimo)
		ultimo = e.position
		queue_redraw()
		accept_event()

var _premuto = Vector2.ZERO

func _ruota_inv(v: Vector2) -> Vector2:
	return v.rotated(-angolo)

func _zoom_su(p: Vector2, f: float) -> void:
	_adattata = true
	mossa_utente = true
	var prima = trasf().affine_inverse() * p
	zoom = clampf(zoom * f, 0.2, 3.0)
	var dopo = trasf().affine_inverse() * p
	offset += (dopo - prima) * zoom
	queue_redraw()

func _clic(p: Vector2) -> void:
	var q = trasf().affine_inverse() * p
	# prima i corridoi (più piccoli), poi le stanze
	var best = ""
	var bd = 1e9
	for k in r.corridoi:
		var d = q.distance_to(Mappa.centro_tunnel(k))
		if d < 90 and d < bd:
			bd = d
			best = k
	if best != "":
		cliccato.emit("corr", best)
		return
	for s in Mappa.tutte():
		if q.distance_to(Mappa.centro(s)) < Mappa.raggio(s):
			cliccato.emit("stanza", s)
			return

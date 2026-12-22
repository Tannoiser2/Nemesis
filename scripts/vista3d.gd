class_name Vista3D
extends Node3D
## Vista 3D della Struttura, generata dallo stato della partita: stanze esagonali con la tessera originale
## come pavimento e pareti ricavate dai bordi della tessera, corridoi a tunnel con le Porte del modulo,
## Intrusi con i modelli 3D del modulo TTS, personaggi come sagome ferme sul tavolo (niente billboard).
## Pan, zoom, rotazione e inclinazione con mouse e con le dita (ToccoMappa).

signal cliccato(cosa: String, chiave: String)

const SCALA := 0.01                 # pixel della mappa logica -> metri
const R_BASE := Mappa.R_STANZA * SCALA   # raggio di una stanza normale
const H_MURO := 0.42
const APERTURA := 0.62              # parte del lato della stanza lasciata aperta verso il corridoio
const COL_SEZ := {"A": Color(0.25, 0.85, 0.6), "B": Color(0.35, 0.55, 1.0), "C": Color(0.95, 0.3, 0.45)}
const SCALA_INTRUSO := {"larva": 0.42, "adulto": 0.45, "drone": 0.42, "regina": 0.36}

var r = null                        # Regole (o copia per l'ospite)
var evidenzia = {}
var camera: Camera3D
var bersaglio := Vector3.ZERO
var yaw := 0.0
var pitch := deg_to_rad(58.0)
var dist := 16.0
var tocco := ToccoMappa.new()
var font: Font
var struttura: Node3D
var pedine: Node3D
var evid: Node3D
var _firma := ""
var _tex := {}
var _mesh := {}
var _mat := {}
var _fuochi := []
# animazioni delle pedine ed effetti
var nodi := {}             # chiave pedina ("pg0", "x12") -> Node3D
var luoghi := {}           # chiave -> stanza/corridoio
var anim := {}             # chiave -> {da, via, a, t0, dur}
var ultimo_bers := {}
var ultimo_luogo := {}
var pos_vista := {}
var effetti3d: Node3D
var aria: Node3D
var _tex_punto: Texture2D
var tempo := 0.0
var _premuto := Vector2.ZERO
var _trascina := false
var _tasto := -1
var toccata := false                # l'utente ha mosso la vista: non la si ricentra da sola

func _ready() -> void:
	font = load("res://assets/font/Oxanium.ttf")
	var amb := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#020607")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#3d5a57")
	env.ambient_light_energy = 0.75
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.9
	env.glow_enabled = true
	env.glow_intensity = 0.4
	env.glow_bloom = 0.02
	env.glow_hdr_threshold = 1.0
	amb.environment = env
	add_child(amb)
	# luce morbida dall'alto, leggermente fredda: niente bianchi bruciati
	var sole := DirectionalLight3D.new()
	sole.light_color = Color("#cfe6ff")
	sole.light_energy = 0.55
	sole.rotation_degrees = Vector3(-62, 28, 0)
	sole.shadow_enabled = true
	sole.shadow_opacity = 0.6
	add_child(sole)
	var riempi := DirectionalLight3D.new()
	riempi.light_color = Color("#5fd8b8")
	riempi.light_energy = 0.18
	riempi.rotation_degrees = Vector3(-35, -150, 0)
	add_child(riempi)
	camera = Camera3D.new()
	camera.fov = 45
	camera.far = 200
	add_child(camera)
	# pavimento del ponte, scuro
	var base := MeshInstance3D.new()
	var bm := PlaneMesh.new()
	bm.size = Vector2(80, 80)
	base.mesh = bm
	base.position = Vector3(Mappa.dimensione().x * SCALA * 0.5, -0.03, Mappa.dimensione().y * SCALA * 0.5)
	base.material_override = mat(Color("#0a1312"), 0.0, 0.5, 0.8)
	add_child(base)
	struttura = Node3D.new()
	add_child(struttura)
	pedine = Node3D.new()
	add_child(pedine)
	evid = Node3D.new()
	add_child(evid)
	effetti3d = Node3D.new()
	add_child(effetti3d)
	aria = Node3D.new()
	add_child(aria)
	centra()

# ------------------------------------------------------------------ utilità

static func w(p: Vector2) -> Vector3:
	return Vector3(p.x * SCALA, 0.0, p.y * SCALA)

static func centro(s: String) -> Vector3:
	return w(Mappa.centro(s))

static func raggio(s: String) -> float:
	return Mappa.raggio(s) * SCALA

func tex(path: String) -> Texture2D:
	if not _tex.has(path):
		_tex[path] = Testi.carica_tradotta(path)
	return _tex[path]

func mat(col: Color, emissione := 0.0, metallo := 0.3, rugosita := 0.6, t: Texture2D = null, alfa := false) -> StandardMaterial3D:
	var k := "%s|%s|%s|%s|%s|%s" % [col.to_html(), emissione, metallo, rugosita, t.resource_path if t else "", alfa]
	if _mat.has(k):
		return _mat[k]
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.metallic = metallo
	m.roughness = rugosita
	if t:
		m.albedo_texture = t
	if emissione > 0.0:
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = emissione
	if alfa:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		m.alpha_scissor_threshold = 0.5
	if col.a < 1.0 and not alfa:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat[k] = m
	return m

func box(dim: Vector3, pos: Vector3, m: Material, padre: Node3D, rot_y := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = dim
	mi.mesh = b
	mi.position = pos
	mi.rotation.y = rot_y
	mi.material_override = m
	padre.add_child(mi)
	return mi

func scritta(testo: String, pos: Vector3, dim: int, col: Color, padre: Node3D, rot_y := 0.0) -> Label3D:
	var l := Label3D.new()
	l.text = testo
	l.font = font
	l.font_size = dim
	l.pixel_size = 0.004
	l.modulate = col
	l.outline_size = 8
	l.outline_modulate = Color(0, 0, 0, 0.85)
	l.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	l.rotation = Vector3(-PI * 0.5, rot_y, 0)
	l.position = pos
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	padre.add_child(l)
	return l

## vertici della stanza (esagono a punta in alto, come in VistaMappa.hex_punti)
static func vertici(c: Vector3, rr: float) -> Array:
	var l := []
	for k in 6:
		var a := deg_to_rad(90.0 + 60.0 * k)
		l.append(c + Vector3(cos(a), 0, sin(a)) * rr)
	return l

## direzione di uscita (verso la stanza vicina) che passa per il lato fra i vertici k e k+1
const LATO_DIR := {0: "SW", 1: "W", 2: "NW", 3: "NE", 4: "E", 5: "SE"}

# ------------------------------------------------------------------ costruzione

func aggiorna(regole, ev: Dictionary) -> void:
	r = regole
	evidenzia = ev
	if r == null:
		return
	var f := _firma_struttura()
	if f != _firma:
		var prima: bool = _firma == ""
		_firma = f
		_costruisci_struttura()
		if prima or not toccata:
			centra()
	_costruisci_pedine()
	_costruisci_evidenze()

func _firma_struttura() -> String:
	var parti := [r.hib_scoperto, r.hib_attivo, r.uova, r.nido_distrutto, r.supporto, r.supporto_rimosso]
	for s in r.stanze:
		var st: Dictionary = r.stanze[s]
		parti.append([s, st.def, st.fuoco, st.guasto, st.sic])
	for k in r.corridoi:
		var c: Dictionary = r.corridoi[k]
		parti.append([k, c.porta, c.rinf, c.seg, c.get("ombre", 0)])
	return str(parti)

func _costruisci_struttura() -> void:
	for c in struttura.get_children():
		c.queue_free()
	_fuochi.clear()
	# caselle vuote: solo il contorno sul pavimento
	for s in Mappa.tutte():
		if r.stanze.has(s):
			continue
		var col: Color = COL_SEZ[Mappa.sezione(s)]
		col.a = 0.35
		var v := vertici(centro(s), raggio(s) * 0.95)
		for k in 6:
			_listello(v[k], v[(k + 1) % 6], mat(col, 0.4), 0.04, 0.01)
	for k in r.corridoi:
		_corridoio(k)
	for s in r.stanze:
		_stanza(s)
	_costruisci_aria()

func _listello(a: Vector3, b: Vector3, m: Material, larg: float, alt: float, quota := 0.0) -> MeshInstance3D:
	var mi := box(Vector3(a.distance_to(b), alt, larg), (a + b) * 0.5 + Vector3(0, quota + alt * 0.5, 0), m, struttura)
	mi.rotation.y = -atan2(b.z - a.z, b.x - a.x)
	return mi

func _stanza(s: String) -> void:
	var c := centro(s)
	var st: Dictionary = r.stanze[s]
	var d: Dictionary = r.def_stanza(st.def)
	var col: Color = COL_SEZ[Mappa.sezione(s)]
	var nodo := Node3D.new()
	struttura.add_child(nodo)
	var R := raggio(s)
	var t: Texture2D = null
	if not (st.def == "hibernatorium" and not r.hib_scoperto):
		t = tex("res://assets/stanze/%s.webp" % d.get("img", "")) if d.get("img", "") != "" else null
	# pavimento con la tessera originale (l'immagine è già ritagliata a esagono)
	var pav := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(R * 2.04, R * 2.04)
	pav.mesh = pm
	pav.position = c + Vector3(0, 0.02, 0)
	if t:
		pav.material_override = mat(Color(0.8, 0.83, 0.83), 0.0, 0.1, 0.8, t, true)
	else:
		var cil := CylinderMesh.new()
		cil.top_radius = R
		cil.bottom_radius = R
		cil.height = 0.02
		cil.radial_segments = 6
		pav.mesh = cil
		pav.rotation.y = deg_to_rad(30)
		pav.material_override = mat(Color("#0d1a26"), 0.0, 0.4, 0.5)
		var titolo = "IBERNATORIO" if st.def == "hibernatorium" else d.get("nome", "").to_upper()
		scritta(titolo, c + Vector3(0, 0.05, -0.25), 40, Color(0.75, 0.9, 1.0), nodo)
		if st.def == "hibernatorium":
			scritta("non scoperto" if not r.hib_scoperto else ("ATTIVO" if r.hib_attivo else "SPENTO"), c + Vector3(0, 0.05, 0.2), 32,
				Color(0.4, 1, 0.6) if r.hib_attivo else Color(0.75, 0.8, 0.9), nodo)
	nodo.add_child(pav)
	# pareti: un tratto per lato, aperto dove c'è un corridoio; l'immagine è la striscia della tessera vicina al lato
	var v := vertici(c, R)
	for k in 6:
		var a: Vector3 = v[k]
		var b: Vector3 = v[(k + 1) % 6]
		var vicina := Mappa.vicina(s, LATO_DIR[k])
		var aperto: bool = vicina != "" and r.corridoi.has(Mappa.chiave_corr(s, vicina))
		if aperto:
			var m := (a + b) * 0.5
			var u := (b - a).normalized()
			var mezzo := a.distance_to(b) * APERTURA * 0.5
			_parete(a, m - u * mezzo, c, t, col, R)
			_parete(m + u * mezzo, b, c, t, col, R)
		else:
			_parete(a, b, c, t, col, R)
	# segnalini della stanza
	if st.fuoco:
		_fuoco(c, raggio(s))
	if st.guasto:
		_guasto(c + Vector3(-0.62, 0.0, 0.25))
	for j in st.sic:
		var sc := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.13
		cm.bottom_radius = 0.13
		cm.height = 0.05
		cm.radial_segments = 6
		sc.mesh = cm
		sc.position = c + Vector3(0.7, 0.05 + j * 0.055, -0.3)
		sc.material_override = mat(Color(0.55, 0.75, 1.0), 0.35, 0.5, 0.4)
		nodo.add_child(sc)
	if st.def == "nest" and not r.nido_distrutto:
		for j in r.uova:
			var u := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = 0.09
			sm.height = 0.24
			u.mesh = sm
			u.position = c + Vector3(-0.45 + j * 0.22, 0.12, 0.55)
			u.material_override = mat(Color(0.55, 0.62, 0.45), 0.15, 0.1, 0.3)
			nodo.add_child(u)

## un tratto di parete da a a b; c = centro della stanza (la faccia con l'immagine guarda dentro)
func _parete(a: Vector3, b: Vector3, c: Vector3, t: Texture2D, col: Color, R: float) -> void:
	if a.distance_to(b) < 0.02:
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := ((a + b) * 0.5 - c)
	n.y = 0
	n = n.normalized()
	var spess := 0.07
	var ai := a
	var bi := b
	var ao := a + n * spess
	var bo := b + n * spess
	var up := Vector3(0, H_MURO, 0)
	# pannelli metallici scuri (assets/ui/parete.png) ripetuti lungo il muro
	var lung := a.distance_to(b)
	var off := fmod(a.x * 0.37 + a.z * 0.61, 1.0)
	var verso := -n
	for tri in [[ai, bi, bi + up], [ai, bi + up, ai + up]]:
		for p in tri:
			st.set_normal(verso)
			var uu: float = off + (lung / 1.4 if (p == bi or p == bi + up) else 0.0)
			st.set_uv(Vector2(uu, 0.0 if p.y > H_MURO * 0.5 else 1.0))
			st.add_vertex(p)
	# faccia esterna e sommità: scure
	var st2 := SurfaceTool.new()
	st2.begin(Mesh.PRIMITIVE_TRIANGLES)
	for tri in [[bo, ao, ao + up], [bo, ao + up, bo + up], [ai + up, bi + up, bo + up], [ai + up, bo + up, ao + up]]:
		for p in tri:
			st2.set_normal(n if p.y < H_MURO * 0.5 else Vector3.UP)
			st2.set_uv(Vector2.ZERO)
			st2.add_vertex(p)
	var mi := MeshInstance3D.new()
	var mesh := st.commit()
	st2.commit(mesh)
	mi.mesh = mesh
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex("res://assets/ui/parete.png")
	m.texture_repeat = true
	m.albedo_color = col.lerp(Color(0.55, 0.6, 0.62), 0.6)
	m.roughness = 0.55
	m.metallic = 0.45
	# le pareti verticali prendono poca luce dall'alto: un filo di luce propria (la texture è scura, non brucia)
	m.emission_enabled = true
	m.emission_texture = m.albedo_texture
	m.emission = m.albedo_color
	m.emission_energy_multiplier = 0.16
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.set_surface_override_material(0, m)
	mi.set_surface_override_material(1, mat(Color("#141c1d"), 0.0, 0.6, 0.45))
	struttura.add_child(mi)
	# listello luminoso del colore della Sezione in cima
	var li := _listello(a + n * 0.035, b + n * 0.035, mat(col, 0.9), 0.025, 0.02, H_MURO)
	li.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _corridoio(k: String) -> void:
	var c: Dictionary = r.corridoi[k]
	var tr = Mappa.tratto_corr(k)
	var p0 := w(tr[0])
	var p1 := w(tr[1])
	var dirv := (p1 - p0).normalized()
	var lung := p0.distance_to(p1)
	var m := (p0 + p1) * 0.5
	var ang := -atan2(dirv.z, dirv.x)
	var lat := Vector3(-dirv.z, 0, dirv.x)
	var alto := lung * Mappa.ASPETTO_CORR
	var nodo := Node3D.new()
	struttura.add_child(nodo)
	# pavimento: la tessera originale, con il corridoio in orizzontale e le punte del Rumore di lato
	var t: Texture2D = tex("res://assets/corridoi/rinforzato.webp" if c.rinf else ("res://assets/corridoi/%s.webp" % c.img if c.img != "" else ""))
	var pav := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(lung + 0.04, alto)
	pav.mesh = pm
	pav.position = m + Vector3(0, 0.008, 0)
	pav.rotation.y = ang
	pav.material_override = mat(Color(0.9, 0.92, 0.92), 0.0, 0.2, 0.7, t) if t else mat(Color("#1c2628"))
	nodo.add_child(pav)
	# pareti basse del tunnel, sui bordi del corridoio disegnato sulla tessera
	var meta := alto * 0.3
	for sgn in [-1.0, 1.0]:
		var off: Vector3 = lat * (meta + 0.03) * sgn
		box(Vector3(lung, H_MURO * 0.6, 0.06), m + off + Vector3(0, H_MURO * 0.3, 0), mat(Color("#33474a"), 0.0, 0.5, 0.45), nodo, ang)
		var li := box(Vector3(lung, 0.02, 0.025), m + off + Vector3(0, H_MURO * 0.61, 0), mat(Color(1.0, 0.75, 0.2), 0.7), nodo, ang)
		li.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# il corridoio rinforzato vale 0 (le altre tessere hanno il valore stampato sulle punte)
	if c.rinf:
		var tg := MeshInstance3D.new()
		var tc := CylinderMesh.new()
		tc.top_radius = 0.14
		tc.bottom_radius = 0.14
		tc.height = 0.02
		tg.mesh = tc
		tg.position = m + Vector3(0, 0.02, 0)
		tg.material_override = mat(Color(0.98, 0.82, 0.15), 0.25, 0.2, 0.5)
		nodo.add_child(tg)
		scritta("0", m + Vector3(0, 0.035, 0), 64, Color(0.05, 0.05, 0.05), nodo).outline_size = 0
	# segnalino Rumore
	if c.seg and int(c.get("ombre", 0)) > 0:
		# Sangrevores: da 1 a 3 Ombre, piramidi scure dal bordo rosso sangue
		var no: int = c.ombre
		for j in no:
			var so := MeshInstance3D.new()
			var po := CylinderMesh.new()
			po.top_radius = 0.0
			po.bottom_radius = 0.13
			po.height = 0.2
			po.radial_segments = 4
			so.mesh = po
			so.position = m + lat * meta * 0.6 + dirv * (float(j) - float(no - 1) * 0.5) * 0.3 + Vector3(0, 0.1, 0)
			so.material_override = mat(Color(0.28, 0.02, 0.05), 0.9, 0.2, 0.5)
			nodo.add_child(so)
	elif c.seg:
		var sg := MeshInstance3D.new()
		var pr := CylinderMesh.new()
		pr.top_radius = 0.0
		pr.bottom_radius = 0.16
		pr.height = 0.22
		pr.radial_segments = 3
		sg.mesh = pr
		sg.position = m + lat * meta * 0.6 + Vector3(0, 0.11, 0)
		sg.material_override = mat(Color(1.0, 0.8, 0.1), 0.6, 0.2, 0.4)
		nodo.add_child(sg)
	# porta (modello del modulo) sul bordo della stanza: chiusa sbarra il passaggio, aperta è sollevata, distrutta è a terra
	if c.porta_slot:
		var lato: String = c.porta_lato
		var lc := centro(lato)
		var verso := (m - lc).normalized()
		var pp := lc + verso * (raggio(lato) * 0.866 + 0.05)
		var mesh: Mesh = _modello("porta")
		if mesh:
			var pi := MeshInstance3D.new()
			pi.mesh = mesh
			pi.material_override = mat(Color(0.85, 0.85, 0.85) if c.porta != "distrutta" else Color(0.35, 0.33, 0.3), 0.0, 0.5, 0.5, tex("res://assets/modelli/porta.webp"))
			var larg := raggio(lato) * APERTURA / 0.94
			pi.scale = Vector3(larg, 0.38, 1.0)
			pi.position = pp
			pi.rotation.y = -atan2(verso.z, verso.x) + PI * 0.5
			if c.porta == "aperta":
				pi.position.y = H_MURO * 0.82
				pi.scale.y = 0.08
			elif c.porta == "distrutta":
				pi.rotation = Vector3(-PI * 0.5, pi.rotation.y, 0)
				pi.position += verso * 0.2 + Vector3(0, 0.03, 0)
			nodo.add_child(pi)

func _modello(n: String) -> Mesh:
	if not _mesh.has(n):
		var p := "res://assets/modelli/%s.obj" % n
		_mesh[n] = load(p) if ResourceLoader.exists(p) else null
	return _mesh[n]

func _guasto(p: Vector3) -> void:
	var g := Node3D.new()
	g.position = p
	struttura.add_child(g)
	var ru := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.13
	cm.bottom_radius = 0.13
	cm.height = 0.05
	cm.radial_segments = 8
	ru.mesh = cm
	ru.position = Vector3(0, 0.03, 0)
	ru.material_override = mat(Color(0.7, 0.7, 0.74), 0.0, 0.9, 0.3)
	g.add_child(ru)
	for j in 8:
		var de := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.06, 0.05, 0.06)
		de.mesh = bm
		de.position = Vector3(cos(j * TAU / 8) * 0.15, 0.03, sin(j * TAU / 8) * 0.15)
		de.material_override = ru.material_override
		g.add_child(de)
	var sc := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.04
	sm.height = 0.08
	sc.mesh = sm
	sc.position = Vector3(0, 0.12, 0)
	sc.material_override = mat(Color(1.0, 0.85, 0.3), 2.5)
	g.add_child(sc)
	scritta("GUASTO", p + Vector3(0, 0.07, 0.24), 40, Color(1.0, 0.45, 0.4), struttura)

# ------------------------------------------------------------------ pedine

func _costruisci_pedine() -> void:
	for c in pedine.get_children():
		c.queue_free()
	nodi.clear()
	luoghi.clear()
	# Intrusi nelle stanze e nei corridoi
	var per_luogo := {}
	for x in r.intrusi:
		var dove: String = x.st if x.st != "" else x.co
		if not per_luogo.has(dove):
			per_luogo[dove] = []
		per_luogo[dove].append(x)
	for dove in per_luogo:
		var l: Array = per_luogo[dove]
		var in_corr: bool = dove.contains("|")
		for j in l.size():
			var x: Dictionary = l[j]
			var p: Vector3
			if in_corr:
				var e = Mappa.estremi(dove)
				var dv := (centro(e[1]) - centro(e[0])).normalized()
				p = w(Mappa.centro_tunnel(dove)) + dv * ((j - (l.size() - 1) * 0.5) * 0.42) - Vector3(-dv.z, 0, dv.x) * 0.1
			else:
				p = centro(dove) + Vector3((j - (l.size() - 1) * 0.5) * 0.55, 0, -0.42)
			_intruso(x, p, 0.85 if in_corr else 1.0)
			_registra("x%d" % x.id, dove)
	# personaggi
	for s in r.stanze:
		var pres := []
		for q in r.pg:
			if q.stato == "attivo" and q.pos == s:
				pres.append(q)
			elif q.stato == "morto" and q.get("corpo", "") == s and r.modo == "coop":
				pres.append(q)
		for j in pres.size():
			_personaggio(pres[j], centro(s) + Vector3((j - (pres.size() - 1) * 0.5) * 0.5, 0, 0.42))
			_registra("pg%d" % pres[j].i, s)
	_avvia_animazioni()
	# UAV: drone a quattro rotori sospeso nella stanza
	if not r.uav.is_empty() and r.stanze.has(r.uav.get("pos", "")):
		var c := centro(r.uav.pos) + Vector3(-0.6, 0.62, 0.5)
		var corpo := box(Vector3(0.16, 0.06, 0.16), c, mat(Color(0.25, 0.27, 0.3), 0.0, 0.7, 0.35), pedine)
		corpo.name = "uav"
		box(Vector3(0.05, 0.03, 0.02), c + Vector3(0, 0, 0.085), mat(Color(1.0, 0.35, 0.2), 2.0), pedine)
		for d in [Vector3(-0.13, 0, -0.13), Vector3(0.13, 0, -0.13), Vector3(-0.13, 0, 0.13), Vector3(0.13, 0, 0.13)]:
			var br := box(Vector3(0.18, 0.02, 0.025), c + d * 0.5, mat(Color(0.2, 0.2, 0.22), 0.0, 0.6, 0.4), pedine)
			br.rotation.y = -atan2(d.z, d.x)
			var ro := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.07
			cm.bottom_radius = 0.07
			cm.height = 0.01
			ro.mesh = cm
			ro.position = c + d + Vector3(0, 0.03, 0)
			ro.material_override = mat(Color(0.85, 0.78, 0.25, 0.7), 0.6)
			pedine.add_child(ro)
		var om := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.01
		cyl.bottom_radius = 0.12
		cyl.height = 0.6
		om.mesh = cyl
		om.position = c - Vector3(0, 0.32, 0)
		om.material_override = mat(Color(1.0, 0.85, 0.3, 0.12), 0.8)
		om.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pedine.add_child(om)
	# robot
	if r.robot.get("rivelato", false) and r.stanze.has(r.robot.get("pos", "")):
		var c := centro(r.robot.pos) + Vector3(0.62, 0, 0.55)
		box(Vector3(0.28, 0.2, 0.22), c + Vector3(0, 0.14, 0), mat(Color(0.85, 0.87, 0.9), 0.0, 0.7, 0.35), pedine)
		box(Vector3(0.16, 0.1, 0.14), c + Vector3(0, 0.3, 0), mat(Color(0.75, 0.78, 0.82), 0.0, 0.7, 0.35), pedine)
		box(Vector3(0.1, 0.03, 0.02), c + Vector3(0, 0.31, 0.075), mat(Color(0.3, 0.9, 1.0), 1.5), pedine)

const FIG_NEO := {"A": "larvae", "B": "slasher", "C": "ironclad", "D": "firespitter", "E": "crawlmine", "X": "breeder", "Q": "queen"}

## Xyrian: sagoma azzurra alta, ferma
func _sagoma_xyr(x: Dictionary, p: Vector3, sc: float) -> void:
	var t: Texture2D = tex("res://assets/segnalini/xyr_fig_%d.webp" % (int(x.id) % 3))
	var n := Node3D.new()
	n.position = p
	n.rotation.y = sin(float(x.id) * 1.7) * 0.35
	pedine.add_child(n)
	var h: float = 0.62 * sc
	if t:
		var q := QuadMesh.new()
		q.size = Vector2(h * float(t.get_width()) / float(t.get_height()), h)
		var mi := MeshInstance3D.new()
		mi.mesh = q
		mi.position.y = h * 0.5 + 0.02
		var m := StandardMaterial3D.new()
		m.albedo_texture = t
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		m.alpha_scissor_threshold = 0.4
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.albedo_color = Color(0.9, 0.95, 1.0)
		mi.material_override = m
		n.add_child(mi)
	var bm := CylinderMesh.new()
	bm.top_radius = 0.2 * sc
	bm.bottom_radius = bm.top_radius
	bm.height = 0.03
	var ba := MeshInstance3D.new()
	ba.mesh = bm
	ba.position.y = 0.015
	ba.material_override = mat(Color(0.95, 0.3, 0.3) if x.get("ferito", false) else Color(0.3, 0.7, 1.0), 0.8, 0.3, 0.5)
	n.add_child(ba)
	if x.colpi > 0:
		scritta("%d" % x.colpi, p + Vector3(0.18, 0.06, 0.16), 56, Color(1.0, 0.3, 0.3), pedine)

## Intruso Sangrevore: sagoma di cartone sulla sua basetta, ferma (non si gira verso la telecamera)
func _sagoma_sang(x: Dictionary, p: Vector3, sc: float) -> void:
	var nome: String = "sang_fig_" + x.t + ("2" if x.t == "adulto" and x.id % 2 == 1 else "")
	var t: Texture2D = tex("res://assets/segnalini/%s.webp" % nome)
	var n := Node3D.new()
	n.position = p
	n.rotation.y = sin(float(x.id) * 2.1) * 0.35
	pedine.add_child(n)
	var larg: float = {"adulto": 0.44, "drone": 0.4, "regina": 0.95}.get(x.t, 0.44) * sc
	if t:
		var q := QuadMesh.new()
		var asp: float = float(t.get_height()) / float(t.get_width())
		q.size = Vector2(larg, larg * asp)
		var mi := MeshInstance3D.new()
		mi.mesh = q
		mi.position.y = larg * asp * 0.5 + 0.02
		var m := StandardMaterial3D.new()
		m.albedo_texture = t
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		m.alpha_scissor_threshold = 0.4
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.roughness = 0.7
		m.albedo_color = Color(0.9, 0.9, 0.9)
		mi.material_override = m
		n.add_child(mi)
	var bm := CylinderMesh.new()
	bm.top_radius = 0.18 * sc * (1.7 if x.t == "regina" else 1.0)
	bm.bottom_radius = bm.top_radius
	bm.height = 0.03
	var ba := MeshInstance3D.new()
	ba.mesh = bm
	ba.position.y = 0.015
	ba.material_override = mat(Color(0.8, 0.1, 0.12), 0.8, 0.3, 0.5)
	n.add_child(ba)
	if x.colpi > 0:
		scritta("%d" % x.colpi, p + Vector3(0.18, 0.06, 0.16), 56, Color(1.0, 0.3, 0.3), pedine)

## Intruso Neoflesh: sagoma di cartone sulla sua basetta, ferma (non si gira verso la telecamera)
func _sagoma_neo(x: Dictionary, p: Vector3, sc: float) -> void:
	var t: Texture2D = tex("res://assets/segnalini/neo_fig_%s.webp" % FIG_NEO.get(x.tipo, "slasher"))
	var n := Node3D.new()
	n.position = p
	n.rotation.y = sin(float(x.id) * 2.1) * 0.35
	pedine.add_child(n)
	var h: float = {"A": 0.34, "X": 0.46, "Q": 0.78}.get(x.tipo, 0.5) * sc
	if t:
		var q := QuadMesh.new()
		var asp: float = float(t.get_width()) / float(t.get_height())
		q.size = Vector2(h * asp, h)
		var mi := MeshInstance3D.new()
		mi.mesh = q
		mi.position.y = h * 0.5 + 0.02
		var m := StandardMaterial3D.new()
		m.albedo_texture = t
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		m.alpha_scissor_threshold = 0.4
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.roughness = 0.7
		m.albedo_color = Color(0.9, 0.9, 0.9)
		mi.material_override = m
		n.add_child(mi)
	var bm := CylinderMesh.new()
	bm.top_radius = 0.17 * sc * (1.6 if x.tipo == "Q" else 1.0)
	bm.bottom_radius = bm.top_radius
	bm.height = 0.03
	var ba := MeshInstance3D.new()
	ba.mesh = bm
	ba.position.y = 0.015
	ba.material_override = mat(Color(0.95, 0.4, 0.15) if x.tipo != "X" else Color(0.85, 0.75, 0.4), 0.8, 0.3, 0.5)
	n.add_child(ba)
	if x.colpi > 0:
		scritta("%d" % x.colpi, p + Vector3(0.18, 0.06, 0.16), 56, Color(1.0, 0.3, 0.3), pedine)

func _intruso(x: Dictionary, p: Vector3, sc: float) -> void:
	if x.get("tipo", "") == "Y":
		var y2 := x.duplicate()
		_sagoma_xyr(x, p, sc)
		return
	if x.has("tipo"):
		_sagoma_neo(x, p, sc)
		return
	if r.sang():
		_sagoma_sang(x, p, sc)
		return
	var mesh: Mesh = _modello(x.t)
	var n := Node3D.new()
	n.position = p
	# orientamento fisso (non segue la telecamera): girati verso sud con una piccola variazione
	n.rotation.y = PI + sin(float(x.id) * 2.1) * 0.6
	pedine.add_child(n)
	if mesh:
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		var s: float = SCALA_INTRUSO[x.t] * sc
		mi.scale = Vector3(s, s, s)
		# il modulo ha le miniature non dipinte: si dà il colore della chitina degli Intrusi
		var tinta = {"larva": Color(0.9, 0.86, 0.7), "adulto": Color(0.62, 0.78, 0.74), "drone": Color(0.6, 0.72, 0.86), "regina": Color(0.78, 0.6, 0.86)}[x.t]
		var mm := StandardMaterial3D.new()
		mm.albedo_texture = tex("res://assets/modelli/%s.webp" % x.t)
		mm.albedo_color = tinta
		mm.metallic = 0.35
		mm.roughness = 0.35
		# un filo di luce propria verde acido e un bordo luminoso: si vedono anche sul pavimento scuro
		mm.emission_enabled = true
		mm.emission = Color(0.25, 0.9, 0.55)
		mm.emission_energy_multiplier = 0.18
		mm.rim_enabled = true
		mm.rim = 0.6
		mm.rim_tint = 0.3
		mi.material_override = mm
		n.add_child(mi)
	# basetta
	var bm := CylinderMesh.new()
	bm.top_radius = 0.2 * sc * (1.6 if x.t == "regina" else 1.0)
	bm.bottom_radius = bm.top_radius
	bm.height = 0.02
	var ba := MeshInstance3D.new()
	ba.mesh = bm
	ba.position.y = 0.01
	ba.material_override = mat(Color(0.2, 0.95, 0.5), 1.2, 0.3, 0.5)
	n.add_child(ba)
	if x.colpi > 0:
		scritta("%d" % x.colpi, p + Vector3(0.18, 0.06, 0.16), 56, Color(1.0, 0.3, 0.3), pedine)

func _personaggio(q: Dictionary, p: Vector3) -> void:
	var col := Color(q.colore)
	var morto: bool = q.stato == "morto"
	var n := Node3D.new()
	n.position = p
	pedine.add_child(n)
	# basetta del colore del giocatore (più accesa per chi sta giocando)
	var ba := MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 0.21
	bm.bottom_radius = 0.23
	bm.height = 0.04
	ba.mesh = bm
	ba.position.y = 0.02
	ba.material_override = mat(col, 0.7 if r.corrente == q.i else 0.2, 0.4, 0.4)
	n.add_child(ba)
	var mesh: Mesh = _modello("pg_" + q.id) if not q.has("volto") else null
	if mesh:
		# miniatura del modulo (non dipinta): grigia con una velatura del colore del giocatore; ferma, girata verso sud
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.scale = Vector3(0.25, 0.25, 0.25)
		mi.position.y = 0.03
		var tinta := col.lerp(Color(0.78, 0.8, 0.8), 0.55)
		if morto:
			tinta = Color(0.32, 0.3, 0.3)
			mi.rotation.z = PI * 0.5
			mi.position = Vector3(0.28, 0.2, 0)
		mi.material_override = mat(tinta, 0.0, 0.35, 0.5, tex("res://assets/modelli/pg_%s.webp" % q.id))
		n.add_child(mi)
		return
	# senza modello: sagoma con il ritratto
	var sa := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(0.4, 0.34)
	sa.mesh = qm
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex("res://assets/segnalini/ritratto_%s.webp" % q.get("volto", q.id))
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	sa.material_override = m
	sa.position = Vector3(0, 0.24, 0)
	n.add_child(sa)

func _costruisci_evidenze() -> void:
	for c in evid.get_children():
		c.queue_free()
	for k in evidenzia:
		if k.contains("|"):
			var tr = Mappa.tratto_corr(k)
			var a := w(tr[0])
			var b := w(tr[1])
			var dv := (b - a).normalized()
			var m := (a + b) * 0.5
			var bx := box(Vector3(a.distance_to(b) * 0.8, 0.04, a.distance_to(b) * 0.45), m + Vector3(0, 0.05, 0), mat(Color(1, 0.92, 0.3, 0.55), 1.2), evid, -atan2(dv.z, dv.x))
			bx.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif Mappa.cr(k) != Vector2i(-1, -1):
			var v := vertici(centro(k), raggio(k) * 1.03)
			for j in 6:
				var a: Vector3 = v[j]
				var b: Vector3 = v[(j + 1) % 6]
				var li := box(Vector3(a.distance_to(b), 0.05, 0.08), (a + b) * 0.5 + Vector3(0, H_MURO + 0.04, 0), mat(Color(1, 0.92, 0.3), 1.6), evid, -atan2(b.z - a.z, b.x - a.x))
				li.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

var meta_bers = null          # inquadratura automatica in corso (regia)
var meta_dist := 0.0
var ultimo_tocco := -100.0     # quando l'utente ha mosso la vista a mano

## porta un luogo (stanza o corridoio) al centro della vista, avvicinandosi se si è troppo lontani
func vai_a(luogo: String, dist_max := 9.0) -> void:
	if r == null or luogo == "":
		return
	meta_bers = (w(Mappa.centro_tunnel(luogo)) if luogo.contains("|") else centro(luogo)) + Vector3(0, 0, 0.3)
	meta_dist = minf(dist, dist_max)

## stanza più vicina al centro della vista
func luogo_al_centro() -> String:
	if r == null:
		return ""
	var best := ""
	var bd := 1e9
	for k in r.stanze:
		var dd := Vector2(bersaglio.x, bersaglio.z).distance_to(Vector2(centro(k).x, centro(k).z))
		if dd < bd:
			bd = dd
			best = k
	return best if bd < 4.0 else ""

func _process(d: float) -> void:
	tempo += d
	if meta_bers != null:
		var f := 1.0 - exp(-d * 3.5)
		bersaglio = bersaglio.lerp(meta_bers, f)
		dist = lerpf(dist, meta_dist, f)
		aggiorna_camera()
		if bersaglio.distance_to(meta_bers) < 0.02 and absf(dist - meta_dist) < 0.02:
			meta_bers = null
	for k in anim.keys():
		_applica_anim(k)
	for l in _fuochi:
		if is_instance_valid(l):
			l.light_energy = 0.4 + 0.15 * sin(tempo * 13.0 + l.get_instance_id()) * sin(tempo * 7.3)
	if evid.get_child_count() > 0:
		evid.position.y = 0.02 * sin(tempo * 4.0)
	_anima_aria()

# ------------------------------------------------------------------ camera e tocco

func centra() -> void:
	# inquadra le stanze già scoperte (all'inizio poche, poi tutta la Struttura)
	var mn := Vector3(1e9, 0, 1e9)
	var mx := Vector3(-1e9, 0, -1e9)
	var chiavi: Array = r.stanze.keys() if r != null else Mappa.tutte()
	for s in chiavi:
		var c := centro(s)
		mn = Vector3(minf(mn.x, c.x - R_BASE), 0, minf(mn.z, c.z - R_BASE))
		mx = Vector3(maxf(mx.x, c.x + R_BASE), 0, maxf(mx.z, c.z + R_BASE))
	var lato := maxf(mx.x - mn.x, (mx.z - mn.z) * 1.4)
	bersaglio = (mn + mx) * 0.5 + Vector3(0, 0, 0.4)
	yaw = 0.0
	pitch = deg_to_rad(58.0)
	dist = clampf(lato * 1.05, 6.0, 26.0)
	aggiorna_camera()

func aggiorna_camera() -> void:
	dist = clampf(dist, 3.0, 45.0)
	pitch = clampf(pitch, deg_to_rad(20), deg_to_rad(88))
	var o := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * dist
	camera.position = bersaglio + o
	camera.look_at(bersaglio, Vector3.UP)

func _sposta_schermo(delta: Vector2) -> void:
	var f := Vector3(-sin(yaw), 0, -cos(yaw))
	var dx := Vector3(cos(yaw), 0, -sin(yaw))
	var k := dist * 0.0016
	bersaglio -= dx * delta.x * k
	bersaglio += f * delta.y * k
	var dim := Mappa.dimensione() * SCALA
	bersaglio.x = clampf(bersaglio.x, -2.0, dim.x + 2.0)
	bersaglio.z = clampf(bersaglio.z, -2.0, dim.y + 2.0)

## gestisce un evento d'ingresso; ritorna vero se l'ha usato
func ingresso(e: InputEvent) -> bool:
	var g := tocco.evento(e)
	if not g.is_empty():
		if g["dita"] >= 2 or (g["sposta"] as Vector2) != Vector2.ZERO:
			toccata = true
			meta_bers = null
			ultimo_tocco = tempo
			if g["dita"] >= 2:
				dist /= maxf(0.5, g["zoom"])
				yaw += g["ruota"]
				pitch += g["inclina"] * 0.006
			_sposta_schermo(g["sposta"])
			aggiorna_camera()
		if g["clic"]:
			_clic(g["centro"])
		return true
	if ToccoMappa.mouse_finto(e):
		return true
	if e is InputEventMouseButton:
		if e.button_index == MOUSE_BUTTON_WHEEL_UP and e.pressed:
			dist *= 0.9
			meta_bers = null
			ultimo_tocco = tempo
			aggiorna_camera()
			return true
		if e.button_index == MOUSE_BUTTON_WHEEL_DOWN and e.pressed:
			dist *= 1.1
			meta_bers = null
			ultimo_tocco = tempo
			aggiorna_camera()
			return true
		if e.pressed:
			_premuto = e.position
			_trascina = false
			_tasto = e.button_index
		else:
			if not _trascina and e.button_index == MOUSE_BUTTON_LEFT:
				_clic(e.position)
			_tasto = -1
		return true
	if e is InputEventMouseMotion and _tasto >= 0:
		if e.position.distance_to(_premuto) > 6:
			_trascina = true
		if _trascina:
			toccata = true
			meta_bers = null
			ultimo_tocco = tempo
			if _tasto == MOUSE_BUTTON_LEFT and not e.shift_pressed:
				_sposta_schermo(e.relative)
			else:
				yaw -= e.relative.x * 0.006
				pitch += e.relative.y * 0.006
			aggiorna_camera()
		return true
	if e is InputEventMagnifyGesture:
		dist /= e.factor
		aggiorna_camera()
		return true
	if e is InputEventPanGesture:
		_sposta_schermo(-e.delta * 8.0)
		aggiorna_camera()
		return true
	return false

func _clic(p: Vector2) -> void:
	if camera == null or r == null:
		return
	var o := camera.project_ray_origin(p)
	var d := camera.project_ray_normal(p)
	if absf(d.y) < 0.0001:
		return
	var t := -(o.y - 0.05) / d.y
	var q3 := o + d * t
	var q := Vector2(q3.x, q3.z) / SCALA
	var best := ""
	var bd := 1e9
	for k in r.corridoi:
		var dd := q.distance_to(Mappa.centro_tunnel(k))
		if dd < 90 and dd < bd:
			bd = dd
			best = k
	if best != "":
		cliccato.emit("corr", best)
		return
	for s in Mappa.tutte():
		if q.distance_to(Mappa.centro(s)) < Mappa.raggio(s):
			cliccato.emit("stanza", s)
			return


# ------------------------------------------------------------------ animazioni ed effetti

func _registra(chiave: String, luogo: String) -> void:
	var n: Node = pedine.get_child(pedine.get_child_count() - 1)
	nodi[chiave] = n
	luoghi[chiave] = luogo

func _avvia_animazioni() -> void:
	for k in nodi:
		var n: Node3D = nodi[k]
		var b: Vector3 = n.position
		var l: String = luoghi[k]
		if ultimo_bers.has(k) and ultimo_bers[k].distance_to(b) > 0.02:
			var da: Vector3 = pos_vista.get(k, ultimo_bers[k])
			var via: Vector3 = da.lerp(b, 0.5)
			var l0: String = ultimo_luogo.get(k, "")
			var dur := 0.45
			if l0 != l and l0 != "" and not l0.contains("|") and not l.contains("|"):
				var kc := Mappa.chiave_corr(l0, l)
				if r.corridoi.has(kc):
					via = w(Mappa.centro_tunnel(kc))
					dur = 0.8
			elif l0 != l:
				dur = 0.55
			anim[k] = {"da": da, "via": via, "a": b, "t0": tempo, "dur": dur}
		ultimo_bers[k] = b
		ultimo_luogo[k] = l
		if anim.has(k):
			_applica_anim(k)
		else:
			pos_vista[k] = b

func _applica_anim(k: String) -> void:
	var an: Dictionary = anim[k]
	var u: float = clampf((tempo - an.t0) / an.dur, 0.0, 1.0)
	var p: Vector3 = an.a
	if u >= 1.0:
		anim.erase(k)
	else:
		var e := u * u * (3.0 - 2.0 * u)
		p = an.da.lerp(an.via, e).lerp(an.via.lerp(an.a, e), e)
		p.y += absf(sin(u * PI * 4.0)) * 0.05
	pos_vista[k] = p
	if nodi.has(k) and is_instance_valid(nodi[k]):
		var n: Node3D = nodi[k]
		n.position = p
		# si gira nella direzione di marcia mentre cammina, poi torna com'era
		if u < 1.0 and n.get_child_count() > 0:
			var dv: Vector3 = an.a - an.da
			if dv.length() > 0.01:
				n.rotation.y = lerp_angle(n.rotation.y, atan2(dv.x, dv.z), 0.25)

func _punto() -> Texture2D:
	if _tex_punto == null:
		var gr := Gradient.new()
		gr.set_color(0, Color(1, 1, 1, 1))
		gr.set_color(1, Color(1, 1, 1, 0))
		var gt := GradientTexture2D.new()
		gt.gradient = gr
		gt.fill = GradientTexture2D.FILL_RADIAL
		gt.fill_from = Vector2(0.5, 0.5)
		gt.fill_to = Vector2(0.5, 0.0)
		gt.width = 64
		gt.height = 64
		_tex_punto = gt
	return _tex_punto

func _mat_part(col: Color, additivo := true) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = _punto()
	m.albedo_color = col
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if additivo else BaseMaterial3D.BLEND_MODE_MIX
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.no_depth_test = false
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	return m

func _particelle(padre: Node3D, pos: Vector3, n: int, vita: float, dim: float, col: Color, additivo := true) -> CPUParticles3D:
	var pt := CPUParticles3D.new()
	pt.position = pos
	pt.amount = n
	pt.lifetime = vita
	var qm := QuadMesh.new()
	qm.size = Vector2(dim, dim)
	qm.material = _mat_part(col, additivo)
	pt.mesh = qm
	padre.add_child(pt)
	return pt

## fiamme vere: particelle che salgono e si raffreddano, fumo, scintille e una luce che tremola
func _fuoco(p: Vector3, rr := 0.6) -> void:
	# le fiamme corrono tutt'intorno, a ridosso delle pareti della stanza
	var f := Node3D.new()
	f.position = p
	struttura.add_child(f)
	var fiamme := _particelle(f, Vector3.ZERO, 160, 0.7, 0.1, Color(1, 1, 1))
	(fiamme.mesh as QuadMesh).size = Vector2(0.09, 0.2)
	fiamme.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	fiamme.emission_ring_axis = Vector3(0, 1, 0)
	fiamme.emission_ring_radius = rr * 0.86
	fiamme.emission_ring_inner_radius = rr * 0.76
	fiamme.emission_ring_height = 0.02
	fiamme.direction = Vector3(0, 1, 0)
	fiamme.spread = 10.0
	fiamme.gravity = Vector3(0, 0.5, 0)
	fiamme.initial_velocity_min = 0.2
	fiamme.initial_velocity_max = 0.45
	fiamme.scale_amount_min = 0.7
	fiamme.scale_amount_max = 1.4
	var sc := Curve.new()
	sc.add_point(Vector2(0, 0.5))
	sc.add_point(Vector2(0.25, 1.0))
	sc.add_point(Vector2(1, 0.15))
	fiamme.scale_amount_curve = sc
	var rampa := Gradient.new()
	rampa.set_color(0, Color(1.0, 0.75, 0.25, 0.55))
	rampa.add_point(0.3, Color(1.0, 0.4, 0.06, 0.5))
	rampa.add_point(0.65, Color(0.7, 0.12, 0.02, 0.3))
	rampa.set_color(rampa.get_point_count() - 1, Color(0.2, 0.03, 0.0, 0.0))
	fiamme.color_ramp = rampa
	var fumo := _particelle(f, Vector3(0, 0.35, 0), 40, 2.2, 0.35, Color(1, 1, 1), false)
	fumo.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	fumo.emission_sphere_radius = rr * 0.5
	fumo.direction = Vector3(0, 1, 0)
	fumo.spread = 18.0
	fumo.gravity = Vector3(0.05, 0.15, 0)
	fumo.initial_velocity_min = 0.15
	fumo.initial_velocity_max = 0.3
	var rf := Gradient.new()
	rf.set_color(0, Color(0.12, 0.1, 0.09, 0.0))
	rf.add_point(0.2, Color(0.12, 0.1, 0.09, 0.35))
	rf.set_color(rf.get_point_count() - 1, Color(0.2, 0.19, 0.18, 0.0))
	fumo.color_ramp = rf
	fumo.scale_amount_min = 1.0
	fumo.scale_amount_max = 2.2
	var scin := _particelle(f, Vector3(0, 0.1, 0), 40, 1.4, 0.03, Color(1.0, 0.7, 0.25))
	scin.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	scin.emission_ring_axis = Vector3(0, 1, 0)
	scin.emission_ring_radius = rr * 0.85
	scin.emission_ring_inner_radius = rr * 0.7
	scin.emission_ring_height = 0.02
	scin.direction = Vector3(0, 1, 0)
	scin.spread = 35.0
	scin.gravity = Vector3(0, 0.2, 0)
	scin.initial_velocity_min = 0.4
	scin.initial_velocity_max = 0.9
	var luce := OmniLight3D.new()
	luce.light_color = Color(1.0, 0.45, 0.15)
	luce.light_energy = 0.45
	luce.omni_range = rr * 2.0
	luce.position = Vector3(0, 0.45, 0)
	f.add_child(luce)
	_fuochi.append(luce)

## aria del supporto vitale: pulviscolo azzurro portato dal vento, che corre nei corridoi e gira nelle stanze
var refoli := []                # granelli d'aria: ognuno ha il suo percorso (corridoio o giro nella stanza)
var _mm_aria: MultiMesh

func _costruisci_aria() -> void:
	for c in aria.get_children():
		c.queue_free()
	refoli.clear()
	_mm_aria = null
	if r.supporto_rimosso:
		return
	for k in r.corridoi:
		var e = Mappa.estremi(k)
		var ok := false
		for x in e:
			if r.stanze.has(x) and r.supporto_attivo(Mappa.sezione(x)):
				ok = true
		if not ok:
			continue
		var a := centro(e[0])
		var b := centro(e[1])
		var dv := (b - a).normalized()
		var a2 := a + dv * raggio(e[0]) * 0.8
		var b2 := b - dv * raggio(e[1]) * 0.8
		var lat := Vector3(-dv.z, 0, dv.x)
		for jj in 22:
			refoli.append({"tipo": "corr", "a": a2, "b": b2, "lat": lat, "off": randf_range(-0.2, 0.2), "h": randf_range(0.05, 0.3), "u0": randf(), "vel": randf_range(0.1, 0.24), "f": randf_range(1.5, 4.0), "g": randf_range(0.6, 1.3)})
	for s in r.stanze:
		if not r.supporto_attivo(Mappa.sezione(s)):
			continue
		var c := centro(s)
		for jj in 26:
			refoli.append({"tipo": "giro", "c": c, "rr": raggio(s) * randf_range(0.15, 0.85), "h": randf_range(0.06, 0.38), "u0": randf() * TAU, "vel": randf_range(0.25, 0.7), "f": randf_range(1.0, 3.0), "g": randf_range(0.6, 1.3)})
	if refoli.is_empty():
		return
	var sm := SphereMesh.new()
	sm.radius = 0.017
	sm.height = 0.034
	sm.radial_segments = 5
	sm.rings = 3
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color(1, 1, 1, 1)
	sm.material = mat
	_mm_aria = MultiMesh.new()
	_mm_aria.transform_format = MultiMesh.TRANSFORM_3D
	_mm_aria.use_colors = true
	_mm_aria.mesh = sm
	_mm_aria.instance_count = refoli.size()
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = _mm_aria
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	aria.add_child(mmi)
	_anima_aria()

func _anima_aria() -> void:
	if _mm_aria == null or _mm_aria.instance_count != refoli.size():
		return
	for j in refoli.size():
		var f: Dictionary = refoli[j]
		var pos: Vector3
		var alfa: float
		if f.tipo == "corr":
			var u := fmod(tempo * f.vel + f.u0, 1.0)
			# il granello ondeggia di lato e in altezza mentre il vento lo porta lungo il corridoio
			var ond: float = sin(tempo * f.f + f.u0 * 20.0)
			pos = f.a.lerp(f.b, u) + f.lat * (f.off + ond * 0.035) + Vector3(0, f.h + cos(tempo * f.f * 0.7 + f.u0 * 9.0) * 0.025, 0)
			alfa = sin(u * PI)
		else:
			var ang: float = tempo * f.vel + f.u0
			var rr: float = f.rr * (1.0 + 0.12 * sin(tempo * f.f * 0.5 + f.u0))
			pos = f.c + Vector3(cos(ang) * rr, f.h + sin(tempo * f.f + f.u0 * 3.0) * 0.03, sin(ang) * rr)
			alfa = 0.55 + 0.45 * sin(tempo * f.f * 0.8 + f.u0 * 5.0)
		_mm_aria.set_instance_transform(j, Transform3D(Basis().scaled(Vector3.ONE * f.g), pos))
		_mm_aria.set_instance_color(j, Color(0.6, 0.95, 1.0, clampf(alfa, 0.0, 1.0) * 0.9))

func _pos_pg(i: int, dove: String) -> Vector3:
	return pos_vista.get("pg%d" % i, centro(dove) if r.stanze.has(dove) else Vector3.ZERO) + Vector3(0, 0.25, 0)

func _pos_x(id: int, dove: String) -> Vector3:
	var p: Vector3 = pos_vista.get("x%d" % id, Vector3.ZERO)
	if p == Vector3.ZERO and dove != "":
		p = w(Mappa.centro_tunnel(dove)) if dove.contains("|") else centro(dove)
	return p + Vector3(0, 0.22, 0)

func fx(tipo: String, d: Dictionary) -> void:
	if r == null or not is_inside_tree():
		return
	match tipo:
		"sparo":
			var a := _pos_pg(d.pg, d.get("dove", ""))
			var b := _pos_x(d.get("bersaglio", -1), d.get("dove", ""))
			_colpo(a, b, 1.0)
		"raffica":
			var a := _pos_pg(d.pg, d.get("dove", ""))
			var b := w(Mappa.centro_tunnel(d.corr)) + Vector3(0, 0.2, 0)
			for k in 5:
				var off := Vector3(randf_range(-0.2, 0.2), randf_range(-0.05, 0.1), randf_range(-0.2, 0.2))
				get_tree().create_timer(k * 0.09).timeout.connect(func(): _colpo(a, b + off, 0.8))
		"granata":
			var c := w(Mappa.centro_tunnel(d.corr)) + Vector3(0, 0.2, 0)
			_esplosione(c)
		"attacco", "ferita":
			_schizzo(_pos_pg(d.pg, d.get("dove", "")), Color(0.75, 0.02, 0.02), 26 if tipo == "attacco" else 18)
			_lampo(_pos_pg(d.pg, d.get("dove", "")), Color(1.0, 0.15, 0.1), 1.6, 0.25)
		"morte":
			_schizzo(_pos_x(d.id, d.get("dove", "")), Color(0.4, 0.95, 0.3), 30)
		"rumore":
			# i corridoi col numero uscito lampeggiano; con Pericolo lampo rosso sul personaggio
			if d.v is String:
				_lampo(_pos_pg(d.pg, d.get("dove", "")), Color(1.0, 0.15, 0.1), 3.0, 0.9)
			for k in d.get("corridoi", []):
				var c := w(Mappa.centro_tunnel(k)) + Vector3(0, 0.3, 0)
				_lampo(c, Color(1.0, 0.85, 0.2), 3.0, 1.6)
				var sp := _particelle(effetti3d, c, 26, 1.2, 0.08, Color(1.0, 0.85, 0.3, 0.9))
				sp.one_shot = true
				sp.explosiveness = 0.8
				sp.initial_velocity_min = 0.3
				sp.initial_velocity_max = 0.8
				get_tree().create_timer(2.0).timeout.connect(sp.queue_free)
		"segnale":
			_lampo(w(Mappa.centro_tunnel(d.corr)) + Vector3(0, 0.3, 0), Color(1.0, 0.85, 0.2), 2.5, 1.0)
		"comparsa", "regina":
			_lampo(_pos_x(d.get("id", -1), d.get("dove", "")), Color(0.4, 1.0, 0.5) if tipo == "comparsa" else Color(0.8, 0.4, 1.0), 2.0, 0.5)

## sparo: lampo alla bocca dell'arma, scia tracciante che resta visibile un attimo, scintille sul bersaglio
func _colpo(a: Vector3, b: Vector3, forza: float) -> void:
	var dv := (b - a)
	var lung := dv.length()
	if lung < 0.05:
		b = a + Vector3(0.35, 0, 0)
		dv = b - a
		lung = dv.length()
	dv = dv.normalized()
	var bocca := a + dv * minf(0.18, lung * 0.3)
	lung = bocca.distance_to(b)
	_lampo(bocca, Color(1.0, 0.8, 0.4), 2.5 * forza, 0.1)
	# scia: un filo luminoso dalla bocca al bersaglio che si spegne in fretta
	var scia := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.035, 0.035, lung)
	scia.mesh = bm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(1.0, 0.5, 0.08, 1.0)
	m.no_depth_test = true
	scia.material_override = m
	scia.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	effetti3d.add_child(scia)
	scia.look_at_from_position((bocca + b) * 0.5, b, Vector3.UP if absf(dv.y) < 0.95 else Vector3.RIGHT)
	var ts := create_tween()
	ts.tween_property(m, "albedo_color:a", 0.0, 0.55).set_delay(0.2)
	ts.tween_callback(scia.queue_free)
	# proiettile: una punta più chiara e spessa che corre lungo la scia
	var tr := MeshInstance3D.new()
	var bp := BoxMesh.new()
	bp.size = Vector3(0.06, 0.06, minf(0.25, lung * 0.5))
	tr.mesh = bp
	var mp := StandardMaterial3D.new()
	mp.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mp.albedo_color = Color(1.0, 0.85, 0.3)
	mp.no_depth_test = true
	tr.material_override = mp
	tr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	effetti3d.add_child(tr)
	tr.look_at_from_position(bocca, b, Vector3.UP if absf(dv.y) < 0.95 else Vector3.RIGHT)
	var tw := create_tween()
	tw.tween_property(tr, "position", b, clampf(lung * 0.25, 0.18, 0.4))
	tw.tween_callback(func():
		tr.queue_free()
		_lampo(b, Color(1.0, 0.75, 0.3), 2.0 * forza, 0.2)
		_scintille(b, Color(1.0, 0.8, 0.35), 18))

func _lampo(p: Vector3, col: Color, energia: float, durata: float) -> void:
	var l := OmniLight3D.new()
	l.light_color = col
	l.light_energy = energia
	l.omni_range = 1.4
	l.position = p
	effetti3d.add_child(l)
	var tw := create_tween()
	tw.tween_property(l, "light_energy", 0.0, durata)
	tw.tween_callback(l.queue_free)

func _scintille(p: Vector3, col: Color, n: int) -> void:
	var pt := _particelle(effetti3d, p, n, 0.35, 0.035, col)
	pt.one_shot = true
	pt.explosiveness = 1.0
	pt.spread = 180.0
	pt.initial_velocity_min = 0.6
	pt.initial_velocity_max = 1.4
	pt.gravity = Vector3(0, -2.0, 0)
	pt.emitting = true
	get_tree().create_timer(0.8).timeout.connect(pt.queue_free)

func _schizzo(p: Vector3, col: Color, n: int) -> void:
	var pt := _particelle(effetti3d, p, n, 0.6, 0.05, col, false)
	pt.one_shot = true
	pt.explosiveness = 0.95
	pt.spread = 180.0
	pt.initial_velocity_min = 0.4
	pt.initial_velocity_max = 1.0
	pt.gravity = Vector3(0, -3.0, 0)
	pt.scale_amount_min = 0.6
	pt.scale_amount_max = 1.4
	pt.emitting = true
	get_tree().create_timer(1.0).timeout.connect(pt.queue_free)

func _esplosione(p: Vector3) -> void:
	_lampo(p, Color(1.0, 0.6, 0.2), 5.0, 0.4)
	var pt := _particelle(effetti3d, p, 40, 0.6, 0.25, Color(1.0, 0.6, 0.2))
	pt.one_shot = true
	pt.explosiveness = 1.0
	pt.spread = 180.0
	pt.initial_velocity_min = 0.6
	pt.initial_velocity_max = 1.6
	pt.gravity = Vector3.ZERO
	var ra := Gradient.new()
	ra.set_color(0, Color(1.0, 0.95, 0.6, 1.0))
	ra.add_point(0.4, Color(1.0, 0.45, 0.1, 0.7))
	ra.set_color(ra.get_point_count() - 1, Color(0.2, 0.18, 0.16, 0.0))
	pt.color_ramp = ra
	pt.emitting = true
	_scintille(p, Color(1.0, 0.7, 0.3), 30)
	get_tree().create_timer(1.0).timeout.connect(pt.queue_free)

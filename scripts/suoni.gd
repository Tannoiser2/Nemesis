class_name Suoni
extends Node
## Effetti sonori della partita: spari, raffiche, versi degli Intrusi, ferite, incendi
## e la ventilazione del supporto vitale (suoni CC0, vedi assets/suoni/CREDITI.md).

var attivo := true
var fuoco_qui := false      # la vista è su una stanza in fiamme (lo decide la regia del tavolo)
var volume_db := 0.0
var _pool: Array[AudioStreamPlayer] = []
var _cache := {}
var _loop := {}            # nome -> AudioStreamPlayer in ciclo
var _prossimo_verso := 12.0
var r = null

const VARIANTI := {
	"sparo": ["sparo_1", "sparo_2", "sparo_3"],
	"raffica": ["raffica_1", "raffica_2"],
	"attacco": ["attacco_1", "attacco_2", "attacco_3"],
	"verso": ["verso_1", "verso_2", "verso_3", "verso_4", "verso_5", "verso_6"],
	"morte": ["morte_intruso_1", "morte_intruso_2"],
	"ferita": ["ferita_1", "ferita_2", "ferita_3"],
}
## armi a colpo singolo con un suono proprio
const PISTOLE := ["handgun", "hand_cannon", "scientist_pistol", "old_six_shooter", "soldier_gun", "pdw"]
const POMPE := ["auto_shotgun", "mechanic_sawed_off", "shotgun", "sawed_off_shotgun"]

func _ready() -> void:
	for k in 10:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_pool.append(p)

func _stream(nome: String) -> AudioStream:
	if not _cache.has(nome):
		var path := "res://assets/suoni/%s.ogg" % nome
		_cache[nome] = load(path) if ResourceLoader.exists(path) else null
	return _cache[nome]

func suona(nome: String, db := 0.0, tono := 1.0) -> void:
	if not attivo:
		return
	if VARIANTI.has(nome):
		nome = VARIANTI[nome].pick_random()
	var st := _stream(nome)
	if st == null:
		return
	var p: AudioStreamPlayer = null
	for q in _pool:
		if not q.playing:
			p = q
			break
	if p == null:
		p = _pool[0]
	p.stream = st
	p.volume_db = db + volume_db
	p.pitch_scale = tono * randf_range(0.94, 1.06)
	p.play()

func fx(tipo: String, dati: Dictionary) -> void:
	match tipo:
		"sparo":
			var a: String = dati.get("arma", "")
			if a in PISTOLE:
				suona("pistola_1", -2.0)
			elif a in POMPE:
				suona("fucile_pompa", -1.0)
			else:
				suona("sparo", -2.0)
		"raffica":
			suona("raffica", -1.0)
		"granata":
			suona("granata", 0.0)
		"attacco":
			suona("regina" if dati.get("t", "") == "regina" else "attacco", -2.0, 0.8 if dati.get("t", "") == "drone" else 1.0)
			get_tree().create_timer(0.25).timeout.connect(func(): suona("ferita", -4.0))
		"ferita":
			pass
		"morte":
			suona("morte", -4.0, 1.25 if dati.get("t", "") == "larva" else 1.0)
		"comparsa":
			suona("regina" if dati.get("t", "") == "regina" else "comparsa", -6.0)
		"regina":
			suona("regina", -2.0)
		"fuoco":
			suona("fiamma", -3.0)
		"morte_pg":
			suona("ferita", 0.0, 0.8)

## suoni continui: incendi, ventilazione, versi lontani degli Intrusi
func _process(d: float) -> void:
	if r == null:
		return
	var fuochi := 0
	for s in r.stanze:
		if r.stanze[s].fuoco:
			fuochi += 1
	_ciclo("fuoco_loop", fuochi > 0 and fuoco_qui and attivo, -9.0)
	var aria: bool = r.supporto.values().any(func(v): return v) and not r.supporto_rimosso
	_ciclo("vento_loop", aria and attivo, -17.0)
	_ciclo("ronzio_loop", aria and attivo, -22.0)
	_ciclo("ambiente_loop", attivo, -24.0)
	_prossimo_verso -= d
	if _prossimo_verso <= 0.0:
		_prossimo_verso = randf_range(14.0, 34.0)
		if not r.intrusi.is_empty() and attivo:
			suona("verso", -14.0 + randf_range(-3.0, 2.0), randf_range(0.8, 1.1))

func _ciclo(nome: String, acceso: bool, db: float) -> void:
	if acceso and not _loop.has(nome):
		var st = _stream(nome)
		if st == null:
			return
		if st is AudioStreamOggVorbis:
			st.loop = true
		var p := AudioStreamPlayer.new()
		p.stream = st
		p.volume_db = -40.0
		add_child(p)
		p.play()
		_loop[nome] = p
	if _loop.has(nome):
		var p: AudioStreamPlayer = _loop[nome]
		var obiettivo: float = (db + volume_db) if acceso else -60.0
		p.volume_db = lerpf(p.volume_db, obiettivo, 0.05)
		if not acceso and p.volume_db < -55.0:
			p.queue_free()
			_loop.erase(nome)

extends SceneTree
## Istantanea dello stato a metà partita per provare la pagina del telefono: godot --headless -s tests/istantanea.gd -- round=4 out=/tmp/stato.json
var fatto := false
func _init() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		if kv.size() == 2:
			args[kv[0]] = kv[1]
	var dati = JSON.parse_string(FileAccess.get_file_as_string("res://dati/carte.json"))
	var r := Gioco.new(dati)
	r.ia = IA.new()
	r.ia.pianifica = false
	r.veloce = true
	r.prepara([{"id": "recon", "ia": true}, {"id": "officer", "ia": true}, {"id": "medical_support", "ia": true}], {"modo": "semi", "seme": int(args.get("seme", "7"))})
	var stop := int(args.get("round", "4"))
	r.messaggio.connect(func(_t, _k):
		if fatto or r.round < stop:
			return
		fatto = true
		var f := FileAccess.open(args.get("out", "/tmp/stato.json"), FileAccess.WRITE)
		f.store_string(JSON.stringify({"fase": "gioco", "remoti": [0, 1, 2], "S": r.stato_vista()}))
		f.close()
		print("salvata")
		quit())
	await r.gioca()
	quit()

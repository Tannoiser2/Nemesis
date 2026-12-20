extends SceneTree
## Partite automatiche (tutti personaggi del computer): godot --headless -s tests/sim.gd -- partite=20 modo=semi
func _init() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		if kv.size() == 2:
			args[kv[0]] = kv[1]
	var n := int(args.get("partite", "10"))
	var modo: String = args.get("modo", "semi")
	var dati: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://dati/carte.json"))
	var stat := {"vinti": 0, "vivi": 0, "pg": 0, "round": 0, "errori": 0}
	var ids := ["recon", "officer", "medical_support", "combat_engineer", "heavy_gun_operator", "contractor", "uav_operator", "sharpshooter", "bioenhancment_expert"]
	if args.has("pers"):
		ids = Array(str(args.pers).split(","))
	for g in n:
		var r := Gioco.new(dati)
		r.ia = IA.new()
		r.ia.prova_carte = args.has("carte")
		r.veloce = true
		var np := 1 + g % 5
		var scelte := []
		var lst := ids.duplicate()
		for k in np:
			var sc := {"id": lst[(g + k) % lst.size()], "ia": true}
			if sc.id == "contractor" and args.has("origini"):
				var orig: Array = dati.origini_appaltatore
				sc.origine = orig[(g * 7 + k) % orig.size()].id
			scelte.append(sc)
		r.prepara(scelte, {"modo": modo, "seme": 1000 + g, "razza": args.get("razza", "base"), "xyrian": args.has("xyrian")})
		if args.has("diario"):
			r.messaggio.connect(func(t, k): print("   [R%d] %s" % [r.round, t]))
		await r.gioca()
		var e: Dictionary = r.esito
		stat.round += r.round
		stat.pg += np
		stat.vivi += e.vivi.size()
		stat.vinti += e.vincitori.size()
		print("partita %d: %d pg, round %d, vivi %s, vincitori %s, regina %s, stanze %d, intrusi %d" % [g, np, r.round, e.vivi, e.vincitori, "viva" if r.regina_viva else "morta", r.stanze.size(), r.intrusi.size()])
	print("TOTALE: ", stat)
	quit()

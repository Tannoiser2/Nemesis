extends SceneTree
## Partite automatiche (tutti personaggi del computer): godot --headless -s tests/sim.gd -- partite=20 modo=semi
func _init() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		if kv.size() == 2:
			args[kv[0]] = kv[1]
	var n := int(args.get("partite", "10"))
	var t_inizio := Time.get_ticks_msec()
	var stat_ia := {}
	var stat_ob := {}
	var modo: String = args.get("modo", "semi")
	var dati: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://dati/carte.json"))
	var stat := {"vinti": 0, "vivi": 0, "pg": 0, "round": 0, "errori": 0}
	var ids := ["recon", "officer", "medical_support", "combat_engineer", "heavy_gun_operator", "contractor", "uav_operator", "sharpshooter", "bioenhancment_expert"]
	if args.has("pers"):
		ids = Array(str(args.pers).split(","))
	for g in range(int(args.get("da", "0")), n):
		var r := Gioco.new(dati)
		r.ia = IA.new()
		r.ia.prova_carte = args.has("carte")
		r.ia.solo_fuga = args.has("solo_fuga")
		for kx in args:
			if str(kx).begins_with("x_"):
				r.ia.opz[str(kx).substr(2)] = int(args[kx])
		r.ia.pianifica = args.get("pianifica", "0") != "0"
		r.ia.budget_ms = int(args.get("budget", "400"))
		r.ia.simulazioni = int(args.get("sim", "2"))
		r.veloce = true
		var np := int(args.get("np", "0")) if args.has("np") else 1 + g % 5
		var scelte := []
		var lst := ids.duplicate()
		for k in np:
			var sc := {"id": lst[(g + k) % lst.size()], "ia": true}
			if sc.id == "contractor" and args.has("origini"):
				var orig: Array = dati.origini_appaltatore
				sc.origine = orig[(g * 7 + k) % orig.size()].id
			scelte.append(sc)
		r.prepara(scelte, {"modo": modo, "seme": 1000 + g, "razza": args.get("razza", "base"), "xyrian": args.has("xyrian"), "compiti_coop": int(args.get("compiti", str(np)))})
		if args.has("compito"):
			for c in dati.compiti:
				if c.id == args.compito:
					r.compiti = [c]
			if args.has("ordine"):
				for q in r.pg:
					q.obiettivi = [dati.obiettivi_missione[0], dati.obiettivi_missione[0]]
		if args.has("diario"):
			r.messaggio.connect(func(t, k): print("   [R%d] %s" % [r.round, t]))
		await r.gioca()
		var e: Dictionary = r.esito
		stat.round += r.round
		stat.pg += np
		stat.vivi += e.vivi.size()
		stat.vinti += e.vincitori.size()
		if args.has("obiettivi"):
			for q in r.pg:
				var ob = q.obiettivi[q.scelto].id if q.scelto >= 0 and not q.obiettivi.is_empty() else "/".join(q.obiettivi.map(func(o): return o.id))
				print("   %s: %s fuga=%s obiettivo=%s" % [q.nome, q.stato, q.fuga, ob])
			print("   compiti: ", r.compiti.map(func(c): return c.id + ("(OK)" if r.condizione_compito(c) else "")))
		if args.has("perob"):
			for q in r.pg:
				for o in q.obiettivi:
					var key: String = o.cond
					var d0: Dictionary = stat_ob.get(key, {"n": 0, "vinti": 0, "vivi": 0})
					d0.n += 1
					if q.i in e.vivi:
						d0.vivi += 1
					if q.i in e.vincitori and r.condizione_obiettivo(q.i, o, e.vivi):
						d0.vinti += 1
					stat_ob[key] = d0
		for k in r.ia.statistiche:
			stat_ia[k] = stat_ia.get(k, 0) + r.ia.statistiche[k]
		print("partita %d: %d pg, round %d, vivi %s, vincitori %s, regina %s, stanze %d, intrusi %d" % [g, np, r.round, e.vivi, e.vincitori, "viva" if r.regina_viva else "morta", r.stanze.size(), r.intrusi.size()])
	print("TOTALE: ", stat)
	if args.has("perob"):
		for k in stat_ob:
			print("OB %s %s" % [k, stat_ob[k]])
	if args.get("pianifica", "0") != "0":
		print("IA: ", stat_ia)
	print("tempo s: ", (Time.get_ticks_msec() - t_inizio) / 1000.0)
	quit()

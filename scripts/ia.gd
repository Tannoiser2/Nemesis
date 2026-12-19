class_name IA
extends RefCounted
## Personaggi del computer: sceglie le azioni e risponde alle domande del motore.
## Strategia: sopravvivere, esplorare, completare il compito/obiettivo e fuggire in tempo.

var piano = {}        # i -> {"corr": chiave del corridoio scelto, "meta": stanza}
var cercate = {}      # stanze già perquisite da ciascuno
var livello = 2
var esplorate = {}
var prova_carte = false     # solo per le prove automatiche: gioca spesso carte a caso per provarne gli effetti

func _corr_verso(r, i: int, meta: String) -> String:
	## primo corridoio da attraversare per raggiungere la stanza meta (percorso più breve fra stanze esplorate)
	var da: String = r.pg[i].pos
	if da == meta:
		return ""
	var prec = {da: ""}
	var coda = [da]
	while not coda.is_empty():
		var s: String = coda.pop_front()
		if s == meta:
			break
		for k in r.corridoi_di(s):
			var o: String = r.altro_capo(k, s)
			if not r.stanze.has(o) or prec.has(o):
				continue
			if r.porta_chiusa(k) or (o == Mappa.IBERNATORIO and not r.hib_scoperto):
				continue
			if o != meta and (not r.intrusi_in(o).is_empty() or r.stanze[o].fuoco):
				continue
			prec[o] = s
			coda.append(o)
	if not prec.has(meta):
		return ""
	var s = meta
	while prec[s] != da:
		s = prec[s]
	return Mappa.chiave_corr(da, s)

func _distanza(r, i: int, meta: String) -> int:
	var da: String = r.pg[i].pos
	var dist = {da: 0}
	var coda = [da]
	while not coda.is_empty():
		var s: String = coda.pop_front()
		if s == meta:
			return dist[s]
		for k in r.corridoi_di(s):
			var o: String = r.altro_capo(k, s)
			if r.stanze.has(o) and not dist.has(o) and not r.porta_chiusa(k):
				dist[o] = dist[s] + 1
				coda.append(o)
	return 99

func _stanza_def(r, id: String) -> String:
	for s in r.stanze:
		if r.stanze[s].def == id and r.stanza_scoperta(s):
			return s
	return ""

## corridoio inesplorato più vicino (in passi) e da quale stanza
func _esplorazione(r, i: int) -> Dictionary:
	var da: String = r.pg[i].pos
	var dist = {da: 0}
	var coda = [da]
	var best = {}
	while not coda.is_empty():
		var s: String = coda.pop_front()
		for k in r.corridoi_di(s):
			var o: String = r.altro_capo(k, s)
			if r.porta_chiusa(k):
				continue
			if not r.stanze.has(o):
				var punti: int = dist[s] * 10 + (0 if r.intrusi_corr(k).is_empty() else 25) + (5 if r.corridoi[k].seg else 0)
				if best.is_empty() or punti < best.p:
					best = {"stanza": s, "corr": k, "p": punti}
			elif not dist.has(o) and not (o == Mappa.IBERNATORIO and not r.hib_scoperto) and r.intrusi_in(o).is_empty():
				dist[o] = dist[s] + 1
				coda.append(o)
	return best

func _meta_fuga(r, i: int) -> String:
	var p: Dictionary = r.pg[i]
	var opz = []
	var nav = _stanza_def(r, "escape_shuttle")
	if nav != "" and not r.stanze[nav].guasto:
		opz.append(nav)
	if r.hib_attivo and r.hib_scoperto:
		opz.append(Mappa.IBERNATORIO)
	if r.lander == "atterrato" or (r.lander == "volo" and r.lander_round - r.round <= 2 and not r.aa[0]):
		opz.append(r.lander_stanza)
	var best = ""
	var bd = 99
	for s in opz:
		var d = _distanza(r, i, s)
		if d < bd:
			bd = d
			best = s
	return best

func _deve_fuggire(r, i: int) -> bool:
	var p: Dictionary = r.pg[i]
	if r.round >= 7:
		return true
	var meta = _meta_fuga(r, i)
	if meta == "":
		return r.round >= 3 and _stanza_def(r, "lsc_c") != ""
	if r.hib_attivo and r.round >= 5:
		return true
	if r.round >= 4 and _distanza(r, i, meta) >= 3:
		return true
	if r.stato_salute(p) != "sano" or p.ferite.size() >= 1:
		return true
	if r.auto_round >= 0 and r.auto_round - r.round <= 4:
		return true
	return false

func _meta_obiettivo(r, i: int) -> String:
	## stanza utile per il compito/obiettivo, se scoperta
	var p: Dictionary = r.pg[i]
	var conds = []
	for c in r.compiti:
		conds.append_array(c.cond)
	if r.modo != "coop" and p.scelto >= 0:
		conds.append(p.obiettivi[p.scelto].cond)
	for c in conds:
		match c:
			"reattore_spento":
				if not r.reattore_spento:
					var s = _stanza_def(r, "reactor")
					if s != "":
						return s
			"ibernatorio_attivo":
				if not r.hib_attivo:
					var s = _stanza_def(r, "lsc_c")
					if s != "":
						return s
			"dati_fuori", "dati_lander", "dati_supporto_off", "unico_dati":
				if not p.dati:
					var s = _stanza_def(r, "server")
					if s != "":
						return s
			"nido_distrutto", "uovo_fuori", "uova_fuori2", "uovo":
				if not r.nido_distrutto and p.uova == 0:
					var s = _stanza_def(r, "nest")
					if s != "":
						return s
	return ""

# =====================================================================
#  Scelta dell'azione
# =====================================================================

func scegli_azione(r, i: int, op: Array):
	var p: Dictionary = r.pg[i]
	piano[i] = {}
	var ok = {}
	for a in op:
		if a.ok:
			ok[a.id] = a.costo
	var carte: int = r.carte_pagabili(p).size()
	# obiettivo: lo sceglie al primo turno
	if r.modo != "coop" and p.scelto < 0 and p.obiettivi.size() == 2:
		var k = 1
		if p.obiettivi[0].cond in ["regina_morta", "nido_distrutto", "uovo"]:
			k = 0
		if p.obiettivi[1].cond in ["unico", "no_compito"]:
			k = 0
		return {"tipo": "obiettivo", "k": k}
	if carte == 0:
		return {"id": "passa"}
	if prova_carte and randf() < 0.45 and p.get("_prove", 0) < 6:
		p._prove = p.get("_prove", 0) + 1
		var gioc = []
		for j in p.mano.size():
			if r.carta_giocabile(i, p.mano[j]):
				gioc.append(j)
		if not gioc.is_empty():
			return {"tipo": "carta", "carta": gioc[randi() % gioc.size()]}
	var s: String = p.pos
	# 1) in combattimento: sparare, poi corpo a corpo o allontanarsi
	if r.in_combattimento(i):
		var nem: Array = r.intrusi_in(s)
		var regina_qui: bool = nem.any(func(x): return x.t == "regina")
		var troppi: bool = regina_qui or nem.size() >= 3 or (nem.size() >= 2 and r.stato_salute(p) != "sano")
		if troppi and ok.has("muovi"):
			var dove0 = _via_di_fuga(r, i)
			if dove0 != "":
				piano[i] = {"corr": dove0}
				return _mossa(ok, carte)
		if ok.has("sparo"):
			return {"id": "sparo"}
		var c = _carta(r, i, ["weak_spots", "hippocratic_oath", "forcing_fire", "taking_aim", "fast_reload"])
		if c >= 0:
			return {"tipo": "carta", "carta": c}
		if ok.has("tattico") and _ha_munizioni_da_caricare(r, p):
			return {"id": "tattico"}
		var nemici: Array = r.intrusi_in(s)
		var solo_piccoli = nemici.all(func(x): return x.t in ["larva", "adulto"])
		if ok.has("corpo") and solo_piccoli and nemici.size() == 1 and r.stato_salute(p) == "sano":
			return {"id": "corpo"}
		if ok.has("muovi"):
			var dove = _via_di_fuga(r, i)
			if dove != "":
				piano[i] = {"corr": dove}
				return _mossa(ok, carte)
		if ok.has("corpo"):
			return {"id": "corpo"}
		return {"id": "passa"}
	# fuoco: spegnerlo o uscire dalla stanza in fiamme
	if r.stanze[s].fuoco:
		for o in r.tutti_oggetti(p):
			if o.id in ["fire_extinguisher", "phosphates"] and r.oggetto_usabile(i, o) and ok.has("oggetto"):
				piano[i] = {"ogg": o.nome, "fuoco": true}
				return {"id": "oggetto"}
		if ok.has("muovi"):
			var best = ""
			for k in r.corridoi_di(s):
				var o2: String = r.altro_capo(k, s)
				if r.puo_attraversare(i, k) and r.stanze.has(o2) and not r.stanze[o2].fuoco and r.intrusi_in(o2).is_empty():
					best = k
					break
			if best != "":
				piano[i] = {"corr": best}
				return _mossa(ok, carte)
	# 2) emergenze: ossigeno e salute
	if (p.oss <= 2 or p.soffoca) and ok.has("tattico") and r.conta_gettoni(p, "O") > 0:
		return {"id": "tattico"}
	if r.stato_salute(p) != "sano" and ok.has("tattico") and r.conta_gettoni(p, "K") > 0:
		return {"id": "tattico"}
	if ok.has("oggetto"):
		for o in r.tutti_oggetti(p):
			if not r.oggetto_usabile(i, o):
				continue
			if o.id in ["medkit", "medical_stapler", "stimulants", "medkit_heavy"] and r.stato_salute(p) != "sano":
				return {"id": "oggetto", "_ogg": o.id}
			if o.id in ["oxygen_tank", "heavy_oxygen_tank"] and p.oss <= 3:
				return {"id": "oggetto", "_ogg": o.id}
	# ossigeno: riattivare il Supporto vitale della propria Sezione
	var sez = Mappa.sezione(s)
	if not r.supporto_attivo(sez) and not r.supporto_rimosso and p.oss <= 5:
		var lsc = _stanza_def(r, "lsc_" + sez.to_lower())
		if lsc == s and ok.has("stanza") and not r.stanze[s].guasto:
			piano[i] = {"stanza": "lsv"}
			return {"id": "stanza"}
		if lsc == s and r.stanze[s].guasto:
			var cr = _carta(r, i, ["fast_repairs", "repairs"])
			if cr >= 0 and r.carte_pagabili(p).size() >= 2:
				piano[i] = {"guasto": true}
				return {"tipo": "carta", "carta": cr}
			for o in r.tutti_oggetti(p):
				if o.id in ["tools", "duct_tape"] and ok.has("oggetto"):
					piano[i] = {"ogg": o.nome, "guasto": true}
					return {"id": "oggetto"}
		# ricaricare la Cintura con l'Ossigeno della Zona d'atterraggio
		if p.oss <= 3 and r.conta_gettoni(p, "O") == 0:
			if s == Mappa.ATTERRAGGIO and ok.has("stanza"):
				piano[i] = {"stanza": "rif"}
				return {"id": "stanza"}
			if _distanza(r, i, Mappa.ATTERRAGGIO) <= p.oss + 1 and ok.has("muovi"):
				var kz = _corr_verso(r, i, Mappa.ATTERRAGGIO)
				if kz != "":
					piano[i] = {"corr": kz}
					return _mossa(ok, carte)
		var lsc_ok: bool = lsc != "" and (not r.stanze[lsc].guasto or _puo_riparare(r, i))
		if lsc_ok and ok.has("muovi") and _distanza(r, i, lsc) <= p.oss:
			var k = _corr_verso(r, i, lsc)
			if k != "":
				piano[i] = {"corr": k}
				return _mossa(ok, carte)
		# raggiungere la stanza più vicina di una Sezione con aria respirabile
		if p.oss <= 3 and ok.has("muovi"):
			var bd = 99
			var bk = ""
			for s2 in r.stanze:
				if r.stanza_scoperta(s2) and r.supporto_attivo(Mappa.sezione(s2)):
					var d = _distanza(r, i, s2)
					if d < bd:
						bd = d
						bk = _corr_verso(r, i, s2)
			if bk != "":
				piano[i] = {"corr": bk}
				return _mossa(ok, carte)
	# ricaricare un'arma scarica
	if ok.has("tattico") and _ha_munizioni_da_caricare(r, p) and not r.armi(p).any(func(a): return r.arma_a_distanza_pronta(p, a)):
		return {"id": "tattico"}
	# gravemente ferito: curarsi
	if r.stato_salute(p) == "pesante" or p.ferite.size() >= 2:
		for id in ["emergency", "surgery"]:
			var cura = _stanza_def(r, id)
			if cura == "":
				continue
			if cura == s and ok.has("stanza") and not r.stanze[s].guasto:
				return {"id": "stanza"}
			var kc = _corr_verso(r, i, cura)
			if kc != "" and ok.has("muovi"):
				piano[i] = {"corr": kc}
				return _mossa(ok, carte)
	# 3) nemici nei corridoi vicini: raffica
	if ok.has("raffica"):
		for k in r.corridoi_di(s):
			if r.intrusi_corr(k).size() >= 1 and not r.porta_chiusa(k):
				piano[i] = {"raffica": k}
				return {"id": "raffica"}
	# ultima azione del turno con minacce vicine: mettere in sicurezza la stanza
	var minacce = r.corridoi_di(s).any(func(k): return not r.intrusi_corr(k).is_empty() or r.corridoi[k].seg)
	if p.azioni == 1 and (minacce or r.round >= 3) and ok.has("sicurezza") and r.stanze[s].sic == 0 and not p.adrenalina and not _deve_fuggire(r, i):
		return {"id": "sicurezza"}
	# 4) fuga
	if _deve_fuggire(r, i):
		var meta = _meta_fuga(r, i)
		if meta == s and ok.has("stanza"):
			return {"id": "stanza"}
		if meta != "":
			var k = _corr_verso(r, i, meta)
			if k != "" and ok.has("muovi"):
				piano[i] = {"corr": k}
				return _mossa(ok, carte)
		# niente via di fuga: accendere l'ibernatorio
		if not r.hib_attivo:
			var lc = _stanza_def(r, "lsc_c")
			if lc == s and ok.has("stanza") and not r.stanze[s].guasto:
				piano[i] = {"stanza": "hib"}
				return {"id": "stanza"}
			if lc != "":
				var k = _corr_verso(r, i, lc)
				if k != "" and ok.has("muovi"):
					piano[i] = {"corr": k}
					return _mossa(ok, carte)
	# 5) usare la stanza se utile
	if ok.has("stanza") and _stanza_utile(r, i):
		return {"id": "stanza"}
	# 6) perquisire
	if not cercate.has(str(i) + s) and r.icone_oggetto(s) != "":
		var c = _carta(r, i, ["search"])
		if c >= 0:
			cercate[str(i) + s] = true
			return {"tipo": "carta", "carta": c}
	# 7) andare verso la stanza dell'obiettivo
	var mo = _meta_obiettivo(r, i)
	if mo != "" and mo != s and ok.has("muovi"):
		var k = _corr_verso(r, i, mo)
		if k != "":
			piano[i] = {"corr": k}
			return _mossa(ok, carte)
	# 8) esplorare (al massimo una volta per round, e solo se in buone condizioni)
	var chiave_es = "%d:%d" % [i, r.round]
	var limite_es = 1 if r.stato_salute(p) == "sano" and r.round <= 5 else 0
	var lsc_mancante: bool = not r.supporto_rimosso and not r.supporto_attivo(Mappa.sezione(s)) and _stanza_def(r, "lsc_" + Mappa.sezione(s).to_lower()) == ""
	if lsc_mancante:
		limite_es = 3
	if r.round >= 3 and _meta_fuga(r, i) == "" and _stanza_def(r, "lsc_c") == "":
		limite_es = 2
	if ok.has("muovi") and esplorate.get(chiave_es, 0) < limite_es:
		var e = _esplorazione(r, i)
		if not e.is_empty():
			var k: String = e.corr if e.stanza == s else _corr_verso(r, i, e.stanza)
			if k != "":
				piano[i] = {"corr": k}
				var cauto: bool = ok.has("cauto") and carte >= 3
				if r.inesplorato(k):
					esplorate[chiave_es] = esplorate.get(chiave_es, 0) + 1
				return {"id": "cauto" if cauto else "muovi"}
	# 9) mettere in sicurezza
	if ok.has("sicurezza") and r.stanze[s].sic == 0 and carte >= 2:
		return {"id": "sicurezza"}
	return {"id": "passa"}

func _mossa(ok: Dictionary, carte: int) -> Dictionary:
	if ok.has("cauto") and carte >= 3:
		return {"id": "cauto"}
	return {"id": "muovi"}

func _puo_riparare(r, i: int) -> bool:
	if _carta(r, i, ["fast_repairs", "repairs"]) >= 0:
		return true
	for o in r.tutti_oggetti(r.pg[i]):
		if o.id in ["tools", "duct_tape"]:
			return true
	return false

func _ha_munizioni_da_caricare(r, p: Dictionary) -> bool:
	if r.conta_gettoni(p, "M") == 0:
		return false
	for a in r.armi(p):
		if "distanza" in a.tratti and a.gettoni.any(func(g): return g == null):
			return true
	return false

func _via_di_fuga(r, i: int) -> String:
	var s: String = r.pg[i].pos
	var best = ""
	var bv = -99
	for k in r.corridoi_di(s):
		if not r.puo_attraversare(i, k):
			continue
		var o: String = r.altro_capo(k, s)
		var v = 0
		v -= r.intrusi_corr(k).size() * 5
		if r.stanze.has(o):
			v -= r.intrusi_in(o).size() * 4
			v += 2
		if v > bv:
			bv = v
			best = k
	return best

func _carta(r, i: int, ids: Array) -> int:
	var p: Dictionary = r.pg[i]
	for j in p.mano.size():
		var c: Dictionary = p.mano[j]
		if c.k == "azione" and c.id in ids and r.carta_giocabile(i, c):
			return j
	return -1

func _stanza_utile(r, i: int) -> bool:
	var p: Dictionary = r.pg[i]
	var s: String = p.pos
	var id: String = r.stanze[s].def
	var sez = Mappa.sezione(s)
	match id:
		"lsc_a", "lsc_b", "lsc_c":
			if not r.supporto_rimosso and not r.supporto[sez]:
				piano[i] = {"stanza": "lsv"}
				return true
			if id == "lsc_c" and not r.hib_attivo and r.round >= 2:
				piano[i] = {"stanza": "hib"}
				return true
		"server":
			return not p.dati
		"emergency":
			return r.stato_salute(p) != "sano" or not p.ferite.is_empty()
		"surgery":
			return p.larva or not p.ferite.is_empty()
		"armory", "military_lab":
			return r.conta_gettoni(p, "M") == 0 and p.cintura.any(func(g): return g == null)
		"landing_zone":
			if r.lander == "atterrato" and _deve_fuggire(r, i):
				return true
			return p.cintura.filter(func(g): return g == null).size() >= 3
		"shelter":
			return not p.larva and p.mano.any(func(c): return c.k == "contam")
		"nest":
			return not r.nido_distrutto and p.uova == 0 and (r.modo == "coop" or (p.scelto >= 0 and p.obiettivi[p.scelto].cond in ["uovo", "nido_distrutto"]))
		"escape_shuttle":
			return _deve_fuggire(r, i)
		"hibernatorium":
			return r.hib_attivo and _deve_fuggire(r, i)
		"reactor":
			return r.compiti.any(func(c): return "reattore_spento" in c.cond) and not r.reattore_spento
	return false

# =====================================================================
#  Risposte alle domande del motore
# =====================================================================

func decidi(r, i: int, tipo: String, dati: Dictionary):
	var pi: Dictionary = piano.get(i, {})
	match tipo:
		"si_no":
			var t: String = dati.testo
			if t.begins_with("Sostituire"):
				return false
			if t.begins_with("Sei sul Lander"):
				return true
			if t.begins_with("Armatura pesante"):
				return r.pg[i].salute < 5
			if t.find("Comando") >= 0:
				return false
			if t.begins_with("Risolverlo"):
				return false
			if t.begins_with("Scatto"):
				return false
			if t.find("per annullarla") >= 0:
				return r.modo != "coop" and randf() < 0.3
			if t.begins_with("Metabolismo rallentato") or t.find("perdi 1 Salute per ottenere") >= 0:
				return r.pg[i].oss <= 3 and r.stato_salute(r.pg[i]) == "sano"
			if t.find("spendi 1 Ossigeno per pescare") >= 0:
				return r.pg[i].oss >= 5
			if t.begins_with("Fucile di precisione"):
				return true
			if t.begins_with("Antiaereo"):
				return r.aa[0]
			if t.begins_with("Segnalini antiaereo"):
				return not r.aa[0]
			return true
		"carte":
			var p: Dictionary = r.pg[i]
			var filtro: Array = dati.get("filtro", [])
			if dati.get("passa", false):
				# passando scarta le Contaminazioni
				var l = []
				for j in filtro:
					if p.mano[j].k == "contam":
						l.append(j)
				return l
			var n: int = dati.get("n", 1)
			var ord = filtro.duplicate()
			ord.sort_custom(func(a, b): return _valore_carta(p.mano[a]) < _valore_carta(p.mano[b]))
			return ord.slice(0, n)
		"opzione":
			var op: Array = dati.opzioni
			if op.is_empty():
				return null
			var t: String = dati.get("testo", "")
			# corridoio pianificato
			if pi.has("corr"):
				for o in op:
					if o.get("corr", "") == pi.corr:
						return o.id
			if pi.has("raffica"):
				for o in op:
					if o.get("corr", "") == pi.raffica:
						return o.id
			if pi.has("ogg"):
				for o in op:
					if str(o.testo).begins_with(pi.ogg):
						return o.id
			if pi.has("guasto"):
				for o in op:
					if str(o.id) in ["g", "stanza"]:
						return o.id
			if pi.has("fuoco"):
				for o in op:
					if str(o.id) in ["fuoco", "f"]:
						return o.id
			if pi.has("stanza"):
				for o in op:
					if str(o.id) == pi.stanza:
						return o.id
			if t.begins_with("Un ") and t.ends_with("ti attacca!"):
				for o in op:
					if o.id != "no":
						return o.id
			if t.begins_with("L'Intruso reagisce"):
				for o in op:
					if str(o.id) != "subisci" and o.testo.find("distrugge") < 0:
						return o.id
				return op[0].id
			if t.begins_with("Quale Oggetto tieni") or t.begins_with("Quale tieni"):
				var best = op[0].id
				var bv = -99
				for o in op:
					var v = _valore_oggetto(r, i, o.testo)
					if v > bv:
						bv = v
						best = o.id
				return best
			if t.begins_with("A chi spari") or t.begins_with("Chi attacchi") or t.begins_with("Quale Intruso"):
				var best = op[0].id
				var bc = -1
				for o in op:
					var x: Dictionary = r.intruso_da_id(o.id)
					if x.is_empty():
						continue
					var v: int = x.colpi * 3 + r.GRANDEZZA[x.t] - (20 if x.t == "regina" else 0)
					if v > bc:
						bc = v
						best = o.id
				return best
			if t.begins_with("In quale Corridoio") or t.begins_with("Quale Corridoio") or t.begins_with("Su quale"):
				var best = op[0].id
				var bn = -1
				for o in op:
					if not o.has("corr"):
						continue
					var n: int = r.intrusi_corr(o.corr).size()
					if n > bn:
						bn = n
						best = o.id
				return best
			if t.begins_with("In quale Corridoio respingi"):
				return op[op.size() - 1].id
			if t.begins_with("Quale segnalino usi"):
				var p: Dictionary = r.pg[i]
				for o in op:
					var tt: String = o.testo
					if tt.begins_with("Ossigeno") and p.oss <= 3:
						return o.id
					if tt.begins_with("Medikit") and r.stato_salute(p) != "sano":
						return o.id
					if tt.begins_with("Munizioni") and _ha_munizioni_da_caricare(r, p):
						return o.id
				return -1
			if t.begins_with("Cintura tattica: scegli"):
				var n = int(t.substr(t.find("segnalino ") + 10, 1))
				return ["O", "M", "K", "O"][n - 1]
			if t.begins_with("Quale segnalino prendi"):
				var p: Dictionary = r.pg[i]
				if p.oss <= 4:
					return "O"
				if r.conta_gettoni(p, "M") == 0:
					return "M"
				return "K"
			if t.begins_with("Armeria"):
				return "M" if r.conta_gettoni(r.pg[i], "M") < 2 else "fine"
			if t.begins_with("Controllo porte"):
				return "fine"
			if t.begins_with("Mani piene"):
				return op[op.size() - 1].id
			if t.begins_with("Dove va il Robot"):
				return "fine"
			if t.begins_with("Panico"):
				return op[op.size() - 1].id
			for o in op:
				if str(o.id) not in ["annulla", "fine", "-1"]:
					return o.id
			return op[0].id
	return null

func _valore_carta(c: Dictionary) -> int:
	match c.get("id", ""):
		"search", "rest":
			return 1
		"demolition", "repairs":
			return 0
		"chain_of_command":
			return 2
		"taking_aim", "weak_spots", "forcing_fire":
			return 5
	return 3

func _valore_oggetto(r, i: int, testo: String) -> int:
	var p: Dictionary = r.pg[i]
	var v = 1
	if testo.find("Ossigeno") >= 0 and p.oss <= 4:
		v += 4
	if testo.find("Salute") >= 0 and r.stato_salute(p) != "sano":
		v += 4
	if testo.find("Munizioni") >= 0:
		v += 2
	if testo.find("Granata") >= 0:
		v += 2
	return v

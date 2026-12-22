class_name Sangrevori
extends Neoflesh
## Espansione «Sangrevores»: una razza di Intrusi alternativa, simile a vampiri.
## Usa gli stessi campi degli Intrusi base: t = adulto (Ghoul), drone (Spettro di sangue), regina (il Re). Niente Larve.
## Novità: le Ombre al posto del Rumore (corridoi[k].ombre, da 0 a 3), le carte Ombra, le Infezioni al posto
## delle Contaminazioni (carte k = "contam" con inf = true, mescolate nel mazzo Azione) e il Sangue contaminato
## (p.sangue: la prima carta è quella attiva).

const NOME_SANG := {"adulto": "Ghoul", "drone": "Spettro", "regina": "Re", "larva": "Larva"}

var senza_ghoul = false     # «Odore familiare»: durante questo Movimento i Ghoul non attaccano

func sang() -> bool:
	return razza == "sangrevori"

func nome_x(x: Dictionary) -> String:
	if sang():
		return NOME_SANG.get(x.t, "Intruso")
	return super(x)

## i testi del gioco base parlano di Regina, Adulti e Droni: qui diventano Re, Ghoul e Spettri
func info(t: String, tipo := "info") -> void:
	if sang():
		for c in [["LA REGINA È MORTA", "IL RE È MORTO"], ["La Regina è ferita", "Il Re è ferito"], ["Compare la Regina", "Compare il Re"],
				["della Regina", "del Re"], ["alla Regina", "al Re"], ["dalla Regina", "dal Re"], ["La Regina", "Il Re"], ["la Regina", "il Re"],
				["Regina", "Re"], ["un Adulto", "un Ghoul"], ["Adulti", "Ghoul"], ["Adulto", "Ghoul"], ["un Drone", "uno Spettro"],
				["Droni", "Spettri"], ["Drone", "Spettro"], ["della colonia", "della stirpe"], ["Contaminazione", "Infezione"]]:
			t = t.replace(c[0], c[1])
	super(t, tipo)

# =====================================================================
#  Preparazione
# =====================================================================

func prepara(scelte: Array, opzioni: Dictionary) -> void:
	super(scelte, opzioni)
	if not sang():
		return
	var S: Dictionary = D.sangrevori
	mazzi.eventi = copia(S.eventi)
	mazzi.attacchi = copia(S.attacchi)
	mazzi.regina = copia(S.regina)
	mazzi.esplorazione = copia(S.esplorazione)
	mazzi.contaminazione = copia(S.infezioni)
	mazzi.ombra = copia(S.ombra)
	mazzi.sangue = copia(S.sangue)
	for k in ["eventi", "attacchi", "regina", "esplorazione", "contaminazione", "ombra", "sangue"]:
		mescola(mazzi[k])
		scarti[k] = []
	pile = {"larva": [], "adulto": [], "drone": [], "regina": []}
	for n in S.gettoni.ghoul:
		pile.adulto.append({"t": "adulto", "n": int(n)})
	for k in int(S.gettoni.spettri):
		pile.drone.append({"t": "drone", "n": 0})
	for k in int(S.gettoni.re):
		pile.regina.append({"t": "regina", "n": 0})
	mescola(pile.adulto)
	sacca = [{"t": "vuoto", "n": 0}]
	for k in 2:
		aggiungi_in_sacca("drone")
	for k in 3 + pg.size():
		aggiungi_in_sacca("adulto")
	limiti = {"larva": 0, "adulto": 20, "drone": 6, "regina": 1}
	for p in pg:
		p.sangue = []
		p.sangue_usato = false
		p.emicranie = false

# =====================================================================
#  Ombre
# =====================================================================

func ombre(k: String) -> int:
	return int(corridoi[k].get("ombre", 0)) if corridoi.has(k) else 0

## il gioco base usa un solo segnalino (seg): qui lo si tiene allineato al numero di Ombre
func allinea_ombre() -> void:
	for k in corridoi:
		var c: Dictionary = corridoi[k]
		var o: int = c.get("ombre", 0)
		if c.seg and o == 0:
			c.ombre = 1
		elif not c.seg and o > 0:
			c.seg = true   # Ombre e Intrusi convivono nello stesso Corridoio

func metti_ombra(k: String, n := 1) -> void:
	if not corridoi.has(k):
		return
	var c: Dictionary = corridoi[k]
	if c.rinf or (c.hib and not hib_scoperto):
		return
	c.ombre = int(c.get("ombre", 0)) + n
	if c.ombre >= 4:
		c.ombre = 0
		c.seg = false
		info("Le Ombre si addensano: dal buio del Corridoio %d esce uno Spettro!" % c.id, "pericolo")
		await piazza_intruso("drone", k, true)
		return
	c.seg = true
	fx.emit("segnale", {"corr": k, "dove": k})

func togli_ombre(k: String, n := 99) -> void:
	if not corridoi.has(k):
		return
	var c: Dictionary = corridoi[k]
	c.ombre = maxi(0, int(c.get("ombre", 0)) - n)
	c.seg = c.ombre > 0

func ombre_attorno(s: String, tranne := "") -> void:
	for k in ordina_corridoi(corridoi_di(s)):
		if k != tranne:
			await metti_ombra(k)

func metti_rumore(k: String) -> void:
	if sang():
		await metti_ombra(k)
	else:
		super(k)

func togli_rumore(k: String) -> void:
	if sang():
		togli_ombre(k, 1)
	else:
		super(k)

func segna_esplorazione(k: String, carta: Dictionary, d: String) -> void:
	if sang():
		var n := int(carta.get("ombre", {}).get(d, 0))
		if n > 0:
			corridoi[k].ombre = mini(3, n)
			corridoi[k].seg = true
	else:
		super(k, carta, d)

func occupazione(k: String) -> int:
	return super(k) + (1 if sang() and ombre(k) > 0 else 0)

## niente tiro Rumore: 1 Ombra in ogni Corridoio adiacente
func tiro_rumore(i: int, scappa := false) -> void:
	if not sang():
		await super(i, scappa)
		return
	var p: Dictionary = pg[i]
	if p.stato != "attivo":
		return
	info("Le Ombre si allungano attorno a %s." % p.nome, "dado")
	await ombre_attorno(p.pos)

func muovi(i: int, k: String, op := {}) -> void:
	if not sang():
		await super(i, k, op)
		return
	allinea_ombre()
	var p: Dictionary = pg[i]
	var da: String = p.pos
	var n: int = ombre(k)
	var scoperta: bool = stanze.has(altro_capo(k, da))
	var op2: Dictionary = op.duplicate()
	op2.no_rumore = true
	await super(i, k, op2)
	allinea_ombre()
	if p.stato != "attivo" or p.pos == da:
		return
	if scoperta and not op.get("no_rumore", false):
		await ombre_attorno(p.pos, k)
	if n > 0 and not op.get("cauto", false) and p.stato == "attivo":
		await carta_ombra(i, k, mini(3, n))
	cambiato.emit()

func carta_ombra(i: int, k: String, n: int) -> void:
	togli_ombre(k)
	var c = pesca_da("ombra")
	if c == null:
		return
	info("%s attraversa %d %s: %s." % [pg[i].nome, n, "Ombra" if n == 1 else "Ombre", c.nome], "pericolo")
	carta.emit(c.img, "Ombra (%d)" % n)
	await pausa(0.5)
	var rimescola := false
	for e in c.e[n - 1] + c.sempre:
		if e == "rimescola":
			rimescola = true
		else:
			await effetto_ombra(e, i, k)
	if not c.rimuovi:
		scarti.ombra.append(c)
	if rimescola:
		mazzi.ombra.append_array(scarti.ombra)
		scarti.ombra = []
		mescola(mazzi.ombra)

func ghoul_in(k: String, n: int) -> void:
	for j in n:
		await piazza_intruso("adulto", k, true)

func effetto_ombra(e: String, i: int, k: String) -> void:
	var p: Dictionary = pg[i]
	if e.begins_with("ghoul"):
		await ghoul_in(k, int(e.substr(5)))
		return
	if p.stato != "attivo":
		return
	match e:
		"perdi1":
			perdi_salute(i, 1)
		"pericolo":
			await pericolo(i)
		"ferita":
			await ferita_o_morte(i, "nell'agguato delle Ombre")
		"onda_stanza", "onda_sezione", "onda_tutto":
			var sez = Mappa.sezione(p.pos)
			for k2 in ordina_corridoi(corridoi.keys()):
				if ombre(k2) <= 0:
					continue
				if e == "onda_stanza" and not (k2 in corridoi_di(p.pos)):
					continue
				if e == "onda_sezione" and not Mappa.estremi(k2).any(func(z): return Mappa.sezione(z) == sez):
					continue
				await piazza_intruso("adulto", k2, true)
		"sviluppo":
			await sviluppo_sang()
		"carta_o_oss":
			var op = []
			if not carte_pagabili(p).is_empty():
				op.append({"id": "c", "testo": "Scarta 1 carta Azione"})
			if p.oss > 0:
				op.append({"id": "o", "testo": "Spendi 1 Ossigeno"})
			if op.is_empty():
				return
			var s = await scegli_opzione(i, "Attacco di panico", op)
			if s == "o":
				p.oss -= 1
				info("%s spende 1 Ossigeno." % p.nome)
			else:
				await paga(i, 1)
		"ogg_o_1":
			var op = [{"id": "hp", "testo": "Perdi 1 Salute"}]
			var ogg = tutti_oggetti(p)
			for j in ogg.size():
				op.append({"id": str(j), "testo": "Scarta " + str(ogg[j].nome)})
			var s = await scegli_opzione(i, "Caduta", op)
			if s == null or s == "hp":
				perdi_salute(i, 1)
			else:
				scarta_oggetto(i, ogg[int(s)])
		"colpo_adiacenti":
			for k2 in ordina_corridoi(corridoi_di(p.pos)):
				await colpi_corridoio(k2, 1, i)
		"porta":
			await eff.apri_chiudi(i, ordina_corridoi(corridoi.keys().filter(func(k2): return corridoi[k2].porta_slot and corridoi[k2].porta != "distrutta")))
		"gettone":
			var s = await scegli_opzione(i, "Piccola sorpresa: quale Equipaggiamento tattico prendi?", [{"id": "M", "testo": "Munizioni"},
				{"id": "G", "testo": "Granata"}, {"id": "O", "testo": "Ossigeno"}, {"id": "K", "testo": "Kit medico"}])
			metti_gettone(i, "M" if s == null else str(s))
		"pesca1":
			pesca(i, 1)
		"infez":
			aggiungi_contaminazione(i, 1)

func ferita_o_morte(i: int, perche: String) -> void:
	if stato_salute(pg[i]) == "pesante":
		muori(i, perche)
	else:
		await aggiungi_ferita(i)

func colpi_corridoio(k: String, n: int, da_pg := -1) -> void:
	if not sang():
		await super(k, n, da_pg)
		return
	allinea_ombre()
	# prima gli Intrusi, poi i Colpi avanzati cancellano le Ombre
	var prima: int = intrusi_corr(k).size()
	var serviti := 0
	for x in intrusi_corr(k):
		serviti += 2 if x.t == "drone" else (5 if x.t == "regina" else 1)
	await super(k, n, da_pg)
	var resto: int = n - mini(n, serviti)
	if corridoi.has(k) and resto > 0 and ombre(k) > 0:
		var via: int = mini(resto, ombre(k))
		togli_ombre(k, via)
		info("%d %s nel Corridoio." % [via, "Ombra dissolta" if via == 1 else "Ombre dissolte"])
	elif corridoi.has(k) and prima > 0:
		allinea_ombre()

# =====================================================================
#  Infezioni e Sangue contaminato
# =====================================================================

func e_infezione(c: Dictionary) -> bool:
	return c.get("inf", false)

func infezioni_in_mano(p: Dictionary) -> Array:
	return p.mano.filter(func(c): return c.get("inf", false))

## le Infezioni si mescolano subito nel mazzo Azione
func aggiungi_contaminazione(i: int, n := 1) -> void:
	if not sang():
		super(i, n)
		return
	var p: Dictionary = pg[i]
	if p.stato != "attivo":
		return
	var prese := 0
	for k in n:
		if p.armatura != null and p.armatura.id == "biohazard_armor":
			perdi_salute(i, 1)
			continue
		var c = pesca_da("contaminazione")
		if c == null:
			continue
		c.k = "contam"
		p.mazzo.append(c)
		prese += 1
	if prese > 0:
		mescola(p.mazzo)
		info("%s prende %d %s: finisce nel suo mazzo Azione." % [p.nome, prese, "Infezione" if prese == 1 else "Infezioni"], "pericolo")
		fx.emit("infezione", {"pg": i, "dove": p.pos})

func aggiungi_sangue(i: int, pescate := 1) -> void:
	var p: Dictionary = pg[i]
	if p.stato != "attivo":
		return
	var prese = []
	for k in pescate:
		var c = pesca_da("sangue")
		if c != null:
			prese.append(c)
	if prese.is_empty():
		return
	var c: Dictionary = prese[0]
	if prese.size() > 1:
		var op = []
		for j in prese.size():
			op.append({"id": str(j), "testo": "%s — %s" % [prese[j].nome, prese[j].testo]})
		var s = await scegli_opzione(i, "Il dono del Re: quale Sangue contaminato tieni?", op)
		c = prese[int(s) if s != null else 0]
		for q in prese:
			if q != c:
				scarti.sangue.append(q)
	carta.emit(c.img, "Sangue contaminato")
	info("%s riceve un Sangue contaminato: %s." % [p.nome, c.nome], "pericolo")
	if p.sangue.is_empty():
		p.sangue = [c]
	elif await si_no(i, "Nuovo Sangue contaminato: «%s» (%s). Lo tieni attivo al posto di «%s»?" % [c.nome, c.testo, p.sangue[0].nome]):
		p.sangue.insert(0, c)
	else:
		p.sangue.append(c)

func scarta_sangue(i: int) -> void:
	var p: Dictionary = pg[i]
	if p.sangue.is_empty():
		return
	var c: Dictionary = p.sangue.pop_back()
	scarti.sangue.append(c)
	info("%s perde il Sangue contaminato «%s»." % [p.nome, c.nome])

func con_sangue() -> Array:
	return ordine_turno().filter(func(j): return pg[j].stato == "attivo" and not pg[j].sangue.is_empty())

# =====================================================================
#  Attacchi
# =====================================================================

func attacco(x: Dictionary, i: int) -> void:
	if sang() and senza_ghoul and x.t == "adulto":
		info("Il Ghoul riconosce l'odore e lascia passare %s." % pg[i].nome)
		return
	await super(x, i)

func in_riserva(x: Dictionary) -> void:
	if intrusi.has(x):
		intrusi.erase(x)
		info("%s torna nell'oscurità." % ("Il Ghoul" if x.t == "adulto" else "Lo Spettro"))

func risolvi_attacco(e: String, x: Dictionary, i: int) -> void:
	if not e.begins_with("s_"):
		await super(e, x, i)
		return
	var p: Dictionary = pg[i]
	match e:
		"s_infez":
			aggiungi_contaminazione(i, 1)
		"s_infez2":
			aggiungi_contaminazione(i, 2)
		"s_infez_riserva":
			aggiungi_contaminazione(i, 1)
			in_riserva(x)
		"s_perdi2_sangue":
			perdi_salute(i, 2, true)
			await aggiungi_sangue(i)
		"s_sangue_infez", "s_sangue_infez_riserva":
			await aggiungi_sangue(i)
			aggiungi_contaminazione(i, 1)
			if e.ends_with("riserva"):
				in_riserva(x)
		"s_dono_re":
			await aggiungi_sangue(i, 2)
			aggiungi_contaminazione(i, 2)
		"s_sangue_o_2":
			if not p.sangue.is_empty() and await si_no(i, "Presa alla testa: scarti un Sangue contaminato (sì) o perdi 2 Salute (no)?"):
				scarta_sangue(i)
			else:
				perdi_salute(i, 2, true)
		"s_morso_infez":
			await ferita_o_morte(i, "dissanguato dal Re")
			aggiungi_contaminazione(i, 1)
		"s_morso":
			await ferita_o_morte(i, "dissanguato dal Re")
		"s_morso_riserva":
			await ferita_o_morte(i, "dissanguato da uno Spettro")
			in_riserva(x)
		"s_sete":
			perdi_salute(i, 1, true)
			if p.stato == "attivo" and (stato_salute(p) != "sano" or not p.ferite.is_empty()):
				await ferita_o_morte(i, "dissanguato da un Ghoul")
		"s_perdi1_riserva":
			perdi_salute(i, 1, true)
			in_riserva(x)
	cambiato.emit()

# =====================================================================
#  Sacca: Corridoio, Stanza (Pericolo) e Sviluppo
# =====================================================================

## Re morto: un suo segnalino diventa uno Spettro e poi esce dal gioco
func pesca_sacca_reazione() -> Dictionary:
	var t = await super()
	if sang() and not t.is_empty() and t.t == "regina" and not regina_viva:
		return {"t": "drone", "n": 0, "ex_re": true}
	return t

func restituisci(t: Dictionary) -> void:
	if t.get("ex_re", false):
		return
	super(t)

func risolvi_rumore(k: String) -> void:
	if not sang():
		await super(k)
		return
	togli_ombre(k)
	var t = await pesca_sacca_reazione()
	if t.is_empty():
		return
	await pausa(0.2)
	match t.t:
		"vuoto":
			info("Silenzio... (segnalino vuoto): 2 Ghoul entrano nella sacca.")
			aggiungi_in_sacca("adulto")
			aggiungi_in_sacca("adulto")
		"adulto":
			await ghoul_in(k, int(t.n))
		"drone":
			await piazza_intruso("drone", k, true)
		"regina":
			if regina_in_gioco().is_empty():
				await piazza_intruso("regina", k, true)
			else:
				await attiva_regina()
	restituisci(t)

## Re morto: i suoi segnalini restano nella sacca (diventeranno Spettri)
func colpi_regina(n: int, critico: bool, da_pg := -1) -> void:
	if not sang():
		await super(n, critico, da_pg)
		return
	var segn: int = sacca.filter(func(t): return t.t == "regina").size()
	var viva: bool = regina_viva
	await super(n, critico, da_pg)
	if viva and not regina_viva:
		for k in segn:
			sacca.append({"t": "regina", "n": 0})

func attiva_spettri() -> void:
	for x in intrusi.filter(func(y): return y.t == "drone"):
		if not intrusi.has(x):
			continue
		if x.st != "" and not pg_in(x.st).is_empty():
			var pres: Array = pg_in(x.st)
			pres.sort_custom(func(a, b): return carte_pagabili(pg[a]).size() < carte_pagabili(pg[b]).size())
			await attacco(x, pres[0])
		else:
			await muovi_gruppo([x])

func sviluppo_sang() -> void:
	var t = await pesca_sacca_xyr()
	if t.is_empty():
		return
	match t.t:
		"vuoto":
			aggiungi_in_sacca("adulto")
			aggiungi_in_sacca("adulto")
			info("Sviluppo della stirpe: segnalino vuoto, 2 segnalini Ghoul in più nella sacca.", "intruso")
		"adulto":
			aggiungi_in_sacca("drone")
			aggiungi_in_sacca("drone")
			info("Sviluppo della stirpe: Ghoul, 2 segnalini Spettro in più nella sacca.", "intruso")
		"drone":
			info("Sviluppo della stirpe: Spettro, tutti gli Spettri si attivano.", "intruso")
			await attiva_spettri()
			if regina_viva:
				aggiungi_in_sacca("regina")
				aggiungi_in_sacca("regina")
			else:
				aggiungi_in_sacca("adulto")
				aggiungi_in_sacca("adulto")
		"regina":
			if regina_viva:
				if regina_in_gioco().is_empty():
					var alta := ""
					for s in stanze:
						if alta == "" or stanze[s].num > stanze[alta].num:
							alta = s
					info("Sviluppo della stirpe: il Re compare nella Stanza con il numero più alto.", "intruso")
					await piazza_intruso("regina", alta, false)
				else:
					info("Sviluppo della stirpe: il Re si attiva!", "intruso")
					await attiva_regina()
			else:
				aggiungi_in_sacca("drone")
				aggiungi_in_sacca("drone")
				info("Sviluppo della stirpe: il Re è morto, 2 segnalini Spettro in più nella sacca.", "intruso")
				return   # il segnalino del Re esce dal gioco
	restituisci(t)

# =====================================================================
#  Eventi
# =====================================================================

func evento_sang(c: Dictionary) -> void:
	info("EVENTO: %s" % c.nome, "evento")
	carta.emit(c.img, "Evento")
	await pausa(0.5)
	allinea_ombre()
	await movimento_evento(c.mov, c.stanze)
	allinea_ombre()
	await effetto_sang(c.ep)
	await effetto_sang(c.es)
	allinea_ombre()

func ghoul_nel(k: String) -> int:
	return intrusi_corr(k).filter(func(x): return x.t == "adulto").size()

func senza_sicurezza() -> Array:
	return ordine_turno().filter(func(j): return pg[j].stato == "attivo" and stanze.has(pg[j].pos) and stanze[pg[j].pos].sic <= 0)

func effetto_sang(e: String) -> void:
	if not e.begins_with("s_"):
		if e != "":
			await eff.effetto_evento(e)
		return
	match e:
		"s_ghoul_spettro":
			for k in ordina_corridoi(corridoi.keys()):
				if ghoul_nel(k) >= 3:
					intrusi.erase(intrusi_corr(k).filter(func(x): return x.t == "adulto")[0])
					info("Nel Corridoio %d un Ghoul si trasforma in Spettro." % corridoi[k].id, "intruso")
					await piazza_intruso("drone", k, true)
		"s_ghoul_inesplorati":
			for k in eff.corridoi_inesplorati():
				await piazza_intruso("adulto", k, true)
		"s_ghoul_dove_ghoul":
			for k in ordina_corridoi(corridoi.keys()):
				if ghoul_nel(k) >= 1:
					await piazza_intruso("adulto", k, true)
		"s_ombre_senza_sicurezza":
			for j in senza_sicurezza():
				await ombre_attorno(pg[j].pos)
		"s_infez_senza_sicurezza":
			for j in senza_sicurezza():
				aggiungi_contaminazione(j, 1)
		"s_emicranie":
			var best := -1
			for j in ordine_turno():
				if pg[j].stato == "attivo" and (best < 0 or carte_pagabili(pg[j]).size() > carte_pagabili(pg[best]).size()):
					best = j
			if best >= 0:
				for p in pg:
					p.emicranie = false
				pg[best].emicranie = true
				info("%s ha un'emicrania feroce: Sparo e Raffica gli costano 1 carta in più." % pg[best].nome, "pericolo")
		"s_togli_scorte":
			for t in lz_scorte:
				lz_scorte[t] = maxi(0, int(lz_scorte[t]) - 1)
			info("Dalla Zona d'atterraggio sparisce 1 segnalino Equipaggiamento di ogni tipo.", "pericolo")
		"s_ghoul_nido":
			for s in stanze.keys():
				if stanze[s].def == "nest":
					for n in 4:
						await piazza_intruso("adulto", s, false)
			for k in ordina_corridoi(corridoi.keys()):
				if Mappa.estremi(k).any(func(z): return Mappa.sezione(z) == "C"):
					await piazza_intruso("adulto", k, true)
		"s_togli_colpi":
			for x in intrusi:
				x.colpi = 0
			regina_colpi = 0
			info("Il Re guarisce il suo esercito: tutti i Colpi sono cancellati.", "intruso")
		"s_ombre3_infez":
			for j in ordine_turno():
				if pg[j].stato != "attivo":
					continue
				var tot := 0
				for k in corridoi_di(pg[j].pos):
					tot += ombre(k)
				if tot >= 3:
					aggiungi_contaminazione(j, 1)
		"s_ombre_sangue":
			for j in con_sangue():
				await ombre_attorno(pg[j].pos)
		"s_guasto_ghoul3":
			for k in ordina_corridoi(corridoi.keys()):
				if ghoul_nel(k) >= 3:
					for s in Mappa.estremi(k):
						if stanze.has(s):
							metti_guasto(s)
		"s_fuoco_intrusi":
			for s in stanze.keys():
				if not intrusi_in(s).is_empty():
					metti_fuoco(s)
		"s_lunga_vita":
			if regina_viva:
				while not pile.regina.is_empty():
					aggiungi_in_sacca("regina")
				info("Lunga vita al Re: tutti i suoi segnalini entrano nella sacca.", "intruso")
			for j in ordine_turno():
				if pg[j].stato == "attivo" and not infezioni_in_mano(pg[j]).is_empty():
					await ferita_o_morte(j, "consumato dall'Infezione")
		"s_infez_feriti":
			for j in ordine_turno():
				if pg[j].stato == "attivo" and stato_salute(pg[j]) != "sano":
					aggiungi_contaminazione(j, 1)

## carte Salute del Re
func effetto_re(c: Dictionary, i: int) -> void:
	var q = regina_in_gioco()
	match c.eff:
		"s_pesca2":
			for j in con_sangue():
				pesca(j, 2)
		"s_scarta_o_1":
			for j in con_sangue():
				if not carte_pagabili(pg[j]).is_empty() and await si_no(j, "Il Re è ferito: scarti 1 carta Azione (sì) o perdi 1 Salute (no)?"):
					await paga(j, 1)
				else:
					perdi_salute(j, 1)
		"s_fuoco_riserva":
			for j in con_sangue():
				metti_fuoco(pg[j].pos)
			if not q.is_empty():
				intrusi.erase(q)
				info("Il Re svanisce nell'oscurità.")
		"s_ghoul3_respingi":
			if not q.is_empty():
				for n in 3:
					await piazza_intruso("adulto", q.st if q.st != "" else q.co, q.st == "", false)
				await respingi(q, i)
		"s_ombre":
			for j in con_sangue():
				await ombre_attorno(pg[j].pos)
		"s_oss_o_1_respingi":
			for j in con_sangue():
				if pg[j].oss > 0 and await si_no(j, "Il Re è ferito: spendi 1 Ossigeno (sì) o perdi 1 Salute (no)?"):
					pg[j].oss -= 1
				else:
					perdi_salute(j, 1)
			if not q.is_empty():
				await respingi(q, i)
		"s_togli_colpi":
			for x in intrusi:
				if x.t != "regina":
					x.colpi = 0
			info("Ghoul e Spettri guariscono: i loro Colpi sono cancellati.", "intruso")
		"s_infez_per_sangue":
			for j in con_sangue():
				aggiungi_contaminazione(j, pg[j].sangue.size())
		"s_round":
			if round < ULTIMO_ROUND:
				round += 1
				info("Il tempo stringe: il segnalino Round avanza di 1 (ora è il Round %d)." % round, "pericolo")

# =====================================================================
#  Giocare un'Infezione (è un'Azione; la carta torna nel mazzo Infezioni)
# =====================================================================

func altri_qui(i: int) -> Array:
	return pg_in(pg[i].pos).filter(func(j): return j != i)

func arma_carica(p: Dictionary):
	for a in armi(p):
		if "distanza" in a.tratti and munizioni_arma(p, a) > 0:
			return a
	return null

func infezione_giocabile(i: int, c: Dictionary) -> bool:
	var p: Dictionary = pg[i]
	if not stanze.has(p.pos):
		return false
	var st: Dictionary = stanze[p.pos]
	var altri: bool = not altri_qui(i).is_empty()
	match c.id:
		"blood_sacrifice", "feast", "hypnotic_rule":
			return altri
		"purifying_fire":
			return altri and not st.fuoco
		"forced_ceasefire":
			return altri and arma_carica(p) != null
		"breathless":
			return altri and p.oss > 0
		"gift_king":
			return intrusi_in(p.pos).any(func(x): return x.t in ["drone", "regina"])
		"your_king":
			return intrusi_in(p.pos).any(func(x): return x.t == "regina")
		"bloodlust":
			return not intrusi_in(p.pos).is_empty()
		"no_place_hide":
			return p.pos == Mappa.IBERNATORIO and st.guasto
		"no_retreat":
			return p.pos == lander_stanza and st.guasto
		"apocalyptic_vision":
			return st.def == "cooling"
		"unavoidable_fear":
			return st.sic >= 1
		"suffocation":
			return str(st.def).begins_with("lsc_") and supporto_attivo(Mappa.sezione(p.pos))
	return true

func scegli_pg(i: int, testo: String, lst: Array) -> int:
	if lst.is_empty():
		return -1
	if lst.size() == 1:
		return lst[0]
	if pg[i].ia:
		# l'IA sceglie un altro, se può
		var altri: Array = lst.filter(func(j): return j != i)
		return lst[0] if altri.is_empty() else altri[rng.randi_range(0, altri.size() - 1)]
	var op = []
	for j in lst:
		op.append({"id": str(j), "testo": pg[j].nome + (" (tu)" if j == i else "")})
	var s = await scegli_opzione(i, testo, op)
	return int(s) if s != null else lst[0]

func scarta_mano(j: int) -> void:
	var p: Dictionary = pg[j]
	var tieni = []
	for c in p.mano:
		if c.k == "azione":
			p.scarti.append(c)
		else:
			tieni.append(c)
	p.mano = tieni
	info("%s scarta tutte le carte Azione che ha in mano." % p.nome)

func gioca_infezione(i: int, c: Dictionary) -> bool:
	var p: Dictionary = pg[i]
	p.mano.erase(c)
	info("%s cede all'Infezione: %s." % [p.nome, c.nome], "pericolo")
	carta.emit(c.img, "Infezione")
	var torna := true
	var qui: Array = pg_in(p.pos)
	var attivi: Array = ordine_turno().filter(func(j): return pg[j].stato == "attivo")
	match c.id:
		"blood_sacrifice", "forced_ceasefire", "breathless":
			if c.id == "blood_sacrifice":
				perdi_salute(i, 1)
			elif c.id == "breathless":
				p.oss -= 1
			else:
				spendi_munizioni(p, arma_carica(p))
			var j: int = await scegli_pg(i, "A chi passi l'Infezione?", altri_qui(i))
			if j >= 0:
				pg[j].scarti.append(c)
				torna = false
				info("L'Infezione passa a %s." % pg[j].nome, "pericolo")
		"purifying_fire":
			metti_fuoco(p.pos)
			for j in qui:
				await paga(j, mini(2, carte_pagabili(pg[j]).size()))
		"gift_king":
			var j: int = await scegli_pg(i, "Dono per un Re: chi perde 2 Salute?", attivi)
			if j >= 0:
				perdi_salute(j, 2)
		"from_darkness":
			var sez = Mappa.sezione(p.pos)
			var j: int = await scegli_pg(i, "Dalle tenebre: attorno a chi metti le Ombre?", attivi.filter(func(q): return Mappa.sezione(pg[q].pos) == sez))
			if j >= 0:
				await ombre_attorno(pg[j].pos)
		"bloodlust":
			var j: int = await scegli_pg(i, "Brama di sangue: chi perde 1 Salute?", qui)
			if j >= 0:
				perdi_salute(j, 1)
			for x in intrusi_in(p.pos):
				await infliggi(x, 1, i)
		"feast":
			for k in ordina_corridoi(corridoi_di(p.pos)):
				await ghoul_in(k, 2)
		"terrifying_audience":
			var j: int = await scegli_pg(i, "Udienza terrificante: chi risolve il Pericolo?", qui)
			if j >= 0:
				await pericolo(j)
		"no_place_hide", "no_retreat":
			metti_fuoco(p.pos)
			perdi_salute(i, 1)
		"your_king":
			var j: int = await scegli_pg(i, "Il tuo Re: chi sceglie?", attivi)
			if j >= 0:
				var n: int = pg[j].cintura.filter(func(g): return g != null).size()
				if n >= 2 and await si_no(j, "Il tuo Re: scarti 2 segnalini Equipaggiamento tattico (sì) o perdi 2 Salute (no)?"):
					var tolti := 0
					for h in pg[j].cintura.size():
						if pg[j].cintura[h] != null and tolti < 2:
							pg[j].cintura[h] = null
							tolti += 1
				else:
					perdi_salute(j, 2)
		"apocalyptic_vision":
			if not auto_rimossa and auto_round < 0:
				auto_round = round + 5
				info("AUTODISTRUZIONE attivata: la Struttura esploderà al round %d!" % auto_round, "morte")
		"unavoidable_fear":
			stanze[p.pos].sic = 0
			var j: int = await scegli_pg(i, "Paura inevitabile: chi scarta tutta la mano?", qui)
			if j >= 0:
				scarta_mano(j)
		"suffocation":
			supporto[Mappa.sezione(p.pos)] = false
			metti_guasto(p.pos)
			info("Il Supporto vitale della Sezione %s si spegne." % Mappa.sezione(p.pos), "pericolo")
		"hypnotic_rule":
			for j in qui:
				scarta_mano(j)
	if torna:
		scarti.contaminazione.append(c)
	cambiato.emit()
	return true

## Passando: 1 Salute per scartare tutte le Infezioni che si hanno in mano
func passa_sang(i: int) -> void:
	var p: Dictionary = pg[i]
	var inf: Array = infezioni_in_mano(p)
	if inf.is_empty() or p.stato != "attivo":
		return
	if await si_no(i, "Hai %d %s in mano: perdi 1 Salute per scartarle tutte?" % [inf.size(), "Infezione" if inf.size() == 1 else "Infezioni"]):
		for c in inf:
			p.mano.erase(c)
			p.scarti.append(c)
		perdi_salute(i, 1)
		info("%s respinge le Infezioni che ha in mano." % p.nome)

## Riposo: le Infezioni in mano si scartano senza costo
func riposo_sang(i: int) -> void:
	var p: Dictionary = pg[i]
	for c in infezioni_in_mano(p):
		p.mano.erase(c)
		p.scarti.append(c)

## fine partita: Schiusa con le Infezioni al posto delle Contaminazioni
func schiusa_finale_sang(p: Dictionary) -> bool:
	var tutte: Array = p.mazzo + p.scarti + p.mano
	if not tutte.any(func(c): return c.get("inf", false)):
		return true
	mescola(tutte)
	if tutte.slice(0, 4).any(func(c): return c.get("inf", false)):
		p.stato = "morto"
		info("L'Infezione prende il sopravvento: %s si trasforma." % p.nome, "morte")
		return false
	info("%s resiste all'Infezione." % p.nome)
	return true

func fine_round_sang() -> void:
	for p in pg:
		p.sangue_usato = false
	for p in pg:
		if p.get("emicranie", false) and p.stato == "attivo":
			var altri: Array = altri_qui(p.i).filter(func(j): return pg[j].stato == "attivo")
			if not altri.is_empty() and await si_no(p.i, "Emicranie: passi la carta a un altro Personaggio nella tua Stanza?"):
				var j: int = await scegli_pg(p.i, "A chi passi le Emicranie?", altri)
				p.emicranie = false
				pg[j].emicranie = true
				info("Le Emicranie passano a %s." % pg[j].nome)
			break

# =====================================================================
#  Sangue contaminato: un'abilità per Round (Azione, costa 1 carta)
# =====================================================================

func sangue_usabile(i: int) -> bool:
	var p: Dictionary = pg[i]
	if not sang() or p.sangue.is_empty() or p.sangue_usato or carte_pagabili(p).is_empty():
		return false
	var passabili: Array = corridoi_di(p.pos).filter(func(k): return puo_attraversare(i, k))
	var sez = Mappa.sezione(p.pos)
	match p.sangue[0].id:
		"other_knowledge":
			return passabili.any(func(k): return not stanze.has(altro_capo(k, p.pos)))
		"new_ally":
			return intrusi.any(func(x): return x.t == "drone" and Mappa.sezione(x.st if x.st != "" else Mappa.estremi(x.co)[0]) == sez)
		"regeneration":
			return p.salute > 0
		"familiar_scent":
			return not passabili.is_empty()
		"deepening_stain", "crowd_control", "red_eyes":
			return not intrusi_in(p.pos).is_empty()
		"command_dark":
			return corridoi.keys().any(func(k): return ombre(k) > 0 and Mappa.estremi(k).any(func(z): return Mappa.sezione(z) == sez))
		"brotherhood":
			return not altri_qui(i).is_empty()
		"only_servant":
			return corridoi_di(p.pos).any(func(k): return ghoul_nel(k) > 0) or not pile.regina.is_empty()
		"right_passage":
			return not porte_sezione(sez).is_empty()
	return true

func porte_sezione(sez: String) -> Array:
	return ordina_corridoi(corridoi.keys().filter(func(k): return corridoi[k].porta_slot and corridoi[k].porta != "distrutta" and Mappa.estremi(k).any(func(z): return Mappa.sezione(z) == sez)))

func azioni_sang(i: int) -> Array:
	if not sang() or pg[i].sangue.is_empty():
		return []
	var c: Dictionary = pg[i].sangue[0]
	return [{"id": "sang_usa", "testo": "Sangue contaminato: %s" % c.nome, "costo": 1, "ok": sangue_usabile(i), "aiuto": c.testo}]

func esegui_sang(i: int, _id: String) -> bool:
	if not sangue_usabile(i):
		return false
	var p: Dictionary = pg[i]
	var c: Dictionary = p.sangue[0]
	var sez = Mappa.sezione(p.pos)
	var passabili = eff.op_corridoi(p.pos, func(k): return puo_attraversare(i, k))
	# le scelte che si possono annullare vengono prima del pagamento
	var k = null
	match c.id:
		"other_knowledge":
			k = await scegli_opzione(i, c.nome + ": quale Corridoio inesplorato?", passabili.filter(func(o): return not stanze.has(altro_capo(o.id, p.pos))), true)
			if k == null:
				return false
		"familiar_scent":
			k = await scegli_opzione(i, c.nome + ": attraverso quale Corridoio?", passabili, true)
			if k == null:
				return false
	if not await paga(i, 1):
		return false
	p.sangue_usato = true
	info("%s usa il Sangue contaminato: %s." % [p.nome, c.nome])
	carta.emit(c.img, "Sangue contaminato")
	match c.id:
		"other_knowledge":
			if mazzi.esplorazione.size() >= 2:
				var a: Dictionary = mazzi.esplorazione[0]
				var b: Dictionary = mazzi.esplorazione[1]
				var s = await scegli_opzione(i, "Quale carta Esplorazione risolvi?", [{"id": "0", "testo": testo_esplorazione(a)}, {"id": "1", "testo": testo_esplorazione(b)}])
				if s == "1":
					mazzi.esplorazione[0] = b
					mazzi.esplorazione[1] = a
				var altra: Dictionary = mazzi.esplorazione.pop_at(1)
				mazzi.esplorazione.insert(rng.randi_range(1, mazzi.esplorazione.size()), altra)
			await muovi(i, k)
		"new_ally":
			var lst: Array = intrusi.filter(func(x): return x.t == "drone" and Mappa.sezione(x.st if x.st != "" else Mappa.estremi(x.co)[0]) == sez)
			var x: Dictionary = lst[0]
			if lst.size() > 1:
				var op = []
				for j in lst.size():
					op.append({"id": str(j), "testo": "Spettro in " + (nome_stanza(lst[j].st) if lst[j].st != "" else "Corridoio %d" % corridoi[lst[j].co].id)})
				var s = await scegli_opzione(i, "Quale Spettro muovi?", op)
				x = lst[int(s) if s != null else 0]
			var n: String = ("s:" + x.st) if x.st != "" else ("c:" + x.co)
			var op2 = []
			for m in nodi_vicini(n):
				if m.begins_with("c:") and (occupazione(m.substr(2)) >= 6 or porta_chiusa(m.substr(2))):
					continue
				op2.append({"id": m, "testo": nome_stanza(m.substr(2)) if m.begins_with("s:") else "Corridoio %d" % corridoi[m.substr(2)].id})
			if not op2.is_empty():
				var m = await scegli_opzione(i, "Dove lo mandi?", op2)
				if m == null:
					m = op2[0].id
				x.st = m.substr(2) if m.begins_with("s:") else ""
				x.co = m.substr(2) if m.begins_with("c:") else ""
				info("Lo Spettro obbedisce a %s." % p.nome)
		"regeneration":
			recupera_salute(i, 1)
		"familiar_scent":
			senza_ghoul = true
			await muovi(i, k)
			senza_ghoul = false
		"deepening_stain":
			var lst: Array = intrusi_in(p.pos)
			lst.sort_custom(func(a, b): return GRANDEZZA[a.t] > GRANDEZZA[b.t])
			await infliggi(lst[0], 1, i)
			aggiungi_contaminazione(i, 1)
		"dark_vision":
			if not mazzi.ombra.is_empty():
				var o: Dictionary = mazzi.ombra[0]
				carta.emit(o.img, "Prossima carta Ombra")
				if not p.ia:
					info("Visione oscura — %s: %s" % [o.nome, o.testo])
			if not passabili.is_empty() and await si_no(i, "Visione oscura: vuoi Muoverti adesso?"):
				var k2 = await scegli_opzione(i, "Attraverso quale Corridoio?", passabili)
				if k2 != null:
					await muovi(i, k2)
		"command_dark":
			for volta in 2:
				var da: Array = ordina_corridoi(corridoi.keys().filter(func(q): return ombre(q) > 0 and Mappa.estremi(q).any(func(z): return Mappa.sezione(z) == sez)))
				if da.is_empty():
					break
				var op = [{"id": "", "testo": "Basta così"}]
				for q in da:
					op.append({"id": q, "testo": "Togli 1 Ombra dal Corridoio %d (%d)" % [corridoi[q].id, ombre(q)], "corr": q})
				var q1 = await scegli_opzione(i, "Comando nel buio (%d di 2)" % (volta + 1), op)
				if q1 == null or q1 == "":
					break
				var a: Array = ordina_corridoi(corridoi.keys().filter(func(q): return q != q1 and ombre(q) < 3 and not corridoi[q].rinf and Mappa.estremi(q).any(func(z): return Mappa.sezione(z) == sez)))
				togli_ombre(q1, 1)
				if a.is_empty():
					continue
				var op3 = []
				for q in a:
					op3.append({"id": q, "testo": "Metti l'Ombra nel Corridoio %d (%d)" % [corridoi[q].id, ombre(q)], "corr": q})
				var q2 = await scegli_opzione(i, "Dove rimetti l'Ombra?", op3)
				await metti_ombra(a[0] if q2 == null else q2)
		"brotherhood":
			var j: int = await scegli_pg(i, "Fratellanza di sangue: chi perde 1 Salute?", altri_qui(i))
			perdi_salute(j, 1)
			if not p.ferite.is_empty() and await si_no(i, "Scarti 1 Ferita grave (sì) o recuperi 2 Salute (no)?"):
				await scarta_ferita(i)
			else:
				recupera_salute(i, 2)
		"crowd_control":
			var op = eff.op_corridoi(p.pos, func(q): return ombre(q) < 3 and not corridoi[q].rinf)
			if not op.is_empty():
				var q = await scegli_opzione(i, "In quale Corridoio metti l'Ombra?", op)
				await metti_ombra(op[0].id if q == null else q)
			var gh: Array = intrusi.filter(func(x): return x.t == "adulto")
			var vicini: Array = corridoi_di(p.pos)
			gh.sort_custom(func(a, b): return _vicinanza(a, p.pos, vicini) < _vicinanza(b, p.pos, vicini))
			for x in gh.slice(0, 2):
				in_riserva(x)
		"only_servant":
			aggiungi_in_sacca("regina")
			aggiungi_in_sacca("regina")
			var cs: Array = corridoi_di(p.pos).filter(func(q): return ghoul_nel(q) > 0)
			cs.sort_custom(func(a, b): return ghoul_nel(a) > ghoul_nel(b))
			if not cs.is_empty():
				in_riserva(intrusi_corr(cs[0]).filter(func(x): return x.t == "adulto")[0])
		"superior_performance":
			pesca(i, 2)
		"red_eyes":
			for x in intrusi_in(p.pos):
				await infliggi(x, 1, i)
			for j in altri_qui(i):
				perdi_salute(j, 1)
		"right_passage":
			await eff.apri_chiudi(i, porte_sezione(sez))
	cambiato.emit()
	return true

func _vicinanza(x: Dictionary, s: String, vicini: Array) -> int:
	if x.st == s:
		return 0
	if x.co != "" and x.co in vicini:
		return 1
	return 2

func testo_esplorazione(c: Dictionary) -> String:
	var t: String = "Stanza " + ("«?»" if c.tipo == "?" else "della Sezione")
	var om := 0
	for d in c.get("ombre", {}):
		om += int(c.ombre[d])
	t += ", %d Corridoi, %d Ombre" % [c.corr.size(), om]
	if not c.stanza.is_empty():
		t += ", con " + " e ".join(c.stanza.map(func(z): return "Incendio" if z == "incendio" else "Malfunzionamento"))
	return t + ". " + str(c.testo)

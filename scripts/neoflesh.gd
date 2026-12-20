class_name Neoflesh
extends Regole
## Espansione «Neoflesh Cult»: una razza di Intrusi alternativa (macchine fuse con la carne).
## Gli Intrusi Neoflesh usano gli stessi campi degli altri (t = larva/adulto/regina per la salute e la grandezza)
## più x.tipo: A Guizzante (Twitchling), B Squartatore (Slasher), C Corazzato (Ironclad), E Mina strisciante (Crawlmine),
## D Sputafuoco (Firespitter), X Cultista, Q Cervello madre (Motherbrain).

const NOME_NEO := {"A": "Guizzante", "B": "Squartatore", "C": "Corazzato", "D": "Sputafuoco", "E": "Mina strisciante",
	"X": "Cultista", "Q": "Cervello madre"}
const ARTICOLO_NEO := {"A": "un ", "B": "uno ", "C": "un ", "D": "uno ", "E": "una ", "X": "un ", "Q": "il "}
const LIMITE_NEO := {"A": 10, "B": 9, "C": 9, "D": 9, "E": 9, "X": 5, "Q": 1}
const ORDINE_ABILITA := ["B", "E", "C", "D", "A", "X"]   # ordine delle carte Abilità (1-6), anche per gli spareggi
const ORDINE_INGRESSO := ["Q", "B", "E", "C", "D", "A"]   # chi entra per primo da un Corridoio (regola d'oro)

var razza = "base"
var abilita = {"B": true, "E": true, "C": true, "D": true, "A": true, "X": true}
var corpi: Array = [8, 11, 14]      # segnalini Corpo sul tracciato dei Round
var assorbiti = 0                    # Corpi assorbiti dal Cervello madre
var cultisti_morti = 0
var abilita_da_scegliere: Array = []  # personaggi che devono disattivare un'Abilità (dopo aver ucciso un Cultista)
var lz_scorte = {"M": 6, "G": 6, "O": 6, "K": 6}

func neo() -> bool:
	return razza == "neoflesh"

func cultisti_vivi() -> int:
	return 5 - cultisti_morti

func nome_x(x: Dictionary) -> String:
	if neo() and x.has("tipo"):
		return NOME_NEO.get(x.tipo, "Intruso")
	return NOME_INTRUSO.get(x.t, "Intruso")

func t_di(tipo: String) -> String:
	match tipo:
		"Q":
			return "regina"
		"A":
			return "adulto" if abilita.A else "larva"
	return "adulto"

func conta_tipo(tipo: String) -> int:
	return intrusi.filter(func(x): return x.get("tipo", "") == tipo).size()

func soglia_regina() -> int:
	return 5 + (assorbiti if neo() else 0)

# =====================================================================
#  Preparazione
# =====================================================================

func prepara(scelte: Array, opzioni: Dictionary) -> void:
	super(scelte, opzioni)
	razza = opzioni.get("razza", "base")
	# scorte della Zona d'atterraggio: 4 segnalini per tipo (regolamento, preparazione punto 13)
	lz_scorte = {"M": 4, "G": 4, "O": 4, "K": 4}
	if not neo():
		return
	lz_scorte = {"M": 6, "G": 6, "O": 6, "K": 6}
	var N: Dictionary = D.neoflesh
	mazzi.eventi = copia(N.eventi)
	mazzi.attacchi = copia(N.attacchi)
	mazzi.regina = copia(N.regina)
	mazzi.esplorazione = copia(N.esplorazione)
	for k in ["eventi", "attacchi", "regina", "esplorazione"]:
		mescola(mazzi[k])
		scarti[k] = []
	pile = {"larva": [], "adulto": [], "drone": [], "regina": []}
	for c in N.gettoni.adulti:
		pile.adulto.append({"t": "adulto", "comp": c, "n": c.length()})
	for c in N.gettoni.guizzanti:
		pile.larva.append({"t": "larva", "comp": "A", "n": 1})
	for k in 3:
		pile.regina.append({"t": "regina", "comp": "Q", "n": 1})
	mescola(pile.adulto)
	mescola(pile.larva)
	sacca = [{"t": "vuoto", "n": 0}]
	for k in 2:
		aggiungi_in_sacca("larva")
	for k in 3 + pg.size():
		aggiungi_in_sacca("adulto")
	limiti = {"larva": 10, "adulto": 50, "drone": 0, "regina": 1}
	info("Gli Intrusi sono i Neoflesh: macchine fuse con la carne, guidate dal Cervello madre.", "intruso")

# =====================================================================
#  Piazzamento
# =====================================================================

## mette un Intruso Neoflesh del tipo indicato
func piazza_neo(tipo: String, dove: String, in_corr: bool, attacca := true, bersaglio := -1) -> Dictionary:
	if tipo == "Q" and not regina_viva:
		return {}
	if conta_tipo(tipo) >= LIMITE_NEO.get(tipo, 9):
		return {}
	var t := t_di(tipo)
	if in_corr:
		if tipo == "X":
			return {}
		var peso = 4 if tipo == "Q" else 1
		if occupazione(dove) + peso > 6:
			var piccoli = intrusi_corr(dove).filter(func(x): return GRANDEZZA[x.t] < GRANDEZZA[t])
			piccoli.sort_custom(func(a, b): return GRANDEZZA[a.t] < GRANDEZZA[b.t])
			while occupazione(dove) + peso > 6 and not piccoli.is_empty():
				intrusi.erase(piccoli.pop_front())
			if occupazione(dove) + peso > 6:
				return {}
		corridoi[dove].seg = false
	var x = {"id": prossimo_id, "t": t, "tipo": tipo, "st": "" if in_corr else dove, "co": dove if in_corr else "", "colpi": 0}
	prossimo_id += 1
	intrusi.append(x)
	info("Compare %s%s %s." % [ARTICOLO_NEO[tipo], NOME_NEO[tipo], "in un Corridoio" if in_corr else "in " + nome_stanza(dove)], "intruso")
	if not in_corr:
		controlla_lander_stanza(dove)
		if attacca and tipo != "X" and not pg_in(dove).is_empty():
			await entra_in_stanza(x, dove, bersaglio)
	return x

## intrusi di un segnalino in un Corridoio: quelli indicati, nell'ordine della regola d'oro
func piazza_composizione(comp: String, k: String) -> void:
	var lettere: Array = []
	for ch in comp:
		lettere.append(ch)
	lettere.sort_custom(func(a, b): return ORDINE_INGRESSO.find(a) < ORDINE_INGRESSO.find(b))
	for ch in lettere:
		await piazza_neo(ch, k, true)

func risolvi_rumore(k: String) -> void:
	if not neo():
		await super(k)
		return
	corridoi[k].seg = false
	var t = await pesca_sacca_reazione()
	if t.is_empty():
		return
	await pausa(0.2)
	match t.t:
		"vuoto":
			info("Silenzio... (segnalino vuoto): 2 segnalini Adulto entrano nella sacca.")
			aggiungi_in_sacca("adulto")
			aggiungi_in_sacca("adulto")
		"larva":
			await piazza_neo("A", k, true)
		"adulto":
			await piazza_composizione(t.comp, k)
		"regina":
			if regina_viva:
				if regina_in_gioco().is_empty():
					await piazza_neo("Q", k, true)
				else:
					await attiva_regina()
	restituisci(t)

func pericolo(i: int) -> void:
	if not neo():
		await super(i)
		return
	var p: Dictionary = pg[i]
	for c in p.mano:
		if c.k == "azione" and c.get("reazione", "") == "ignora_pericolo":
			if await si_no(i, "Inosservata (reazione): ignori il Pericolo?"):
				p.mano.erase(c)
				p.scarti.append(c)
				info("%s passa inosservata." % p.nome)
				return
			break
	var t = await pesca_sacca_reazione()
	if t.is_empty():
		return
	info("Pericolo! Qualcosa piomba dal soffitto su %s..." % p.nome, "pericolo")
	await pausa(0.2)
	match t.t:
		"vuoto":
			info("...ma era solo un rumore. 2 segnalini Adulto entrano nella sacca.")
			aggiungi_in_sacca("adulto")
			aggiungi_in_sacca("adulto")
		"regina":
			if regina_viva:
				if regina_in_gioco().is_empty():
					await piazza_neo("Q", p.pos, false, true, i)
				else:
					await attiva_regina(i)
		"larva":
			await piazza_neo("A", p.pos, false, true, i)
		"adulto":
			await piazza_neo(t.comp.substr(0, 1), p.pos, false, true, i)
	restituisci(t)

func restituisci(t: Dictionary) -> void:
	if neo() and t.t == "regina":
		# un segnalino del Cervello madre, una volta nella sacca, non ne esce più finché è vivo
		if regina_viva:
			sacca.append(t)
		return
	super(t)

func aggiungi_in_sacca(t: String) -> void:
	if neo() and t == "regina":
		return   # i segnalini del Cervello madre entrano solo con l'assorbimento dei Corpi
	super(t)

# =====================================================================
#  Combattimento
# =====================================================================

func in_combattimento(i: int) -> bool:
	if not neo():
		return super(i)
	return intrusi_in(pg[i].pos).any(func(x): return x.get("tipo", "") != "X")

func attacco(x: Dictionary, i: int) -> void:
	if not neo() or not x.has("tipo"):
		await super(x, i)
		return
	if not intrusi.has(x) or pg[i].stato != "attivo":
		return
	if x.tipo == "X":
		return
	if eff != null and await eff.prevenire_attacco(x, i):
		return
	if x.tipo == "A":
		info("Un Guizzante attacca %s!" % pg[i].nome, "pericolo")
		aggiungi_contaminazione(i, 1)
		return
	await attacco_neo(x, i, 0)

func attacco_neo(x: Dictionary, i: int, volta: int) -> void:
	var c = pesca_da("attacchi")
	if c == null:
		return
	info("%s attacca %s: %s." % [nome_x(x), pg[i].nome, c.nome], "pericolo")
	carta.emit(c.img, "Attacco a " + pg[i].nome)
	await pausa(0.25)
	var e: String = c.e3
	if c.tipo != "" and c.tipo == x.get("tipo", ""):
		e = c.e1
	elif x.get("tipo", "") == "Q" and assorbiti >= int(c.req):
		e = c.e2 if not c.comb else c.e1
	scarti.attacchi.append(c)
	var p: Dictionary = pg[i]
	var prima := [p.salute, p.ferite.size(), p.stato]
	await risolvi_attacco_neo(e, x, i)
	# Squartatore: se ha ferito, attacca una seconda volta (mai una terza)
	if volta == 0 and x.get("tipo", "") == "B" and abilita.B and intrusi.has(x):
		var ferito: bool = p.salute != prima[0] or p.ferite.size() != prima[1] or p.stato != prima[2]
		if ferito:
			var bers := i
			if pg[i].stato != "attivo":
				var altri = pg_in(x.st) if x.st != "" else []
				if altri.is_empty():
					return
				bers = altri[0]
			info("Lo Squartatore colpisce ancora!", "pericolo")
			await attacco_neo(x, bers, 1)

func risolvi_attacco_neo(e: String, x: Dictionary, i: int) -> void:
	var p: Dictionary = pg[i]
	match e:
		"muori":
			muori(i, "fatto a pezzi dai Neoflesh")
		"pesca_altra":
			info("L'attacco continua...")
			await attacco_neo(x, i, 1)
		"ferita":
			if stato_salute(p) == "pesante":
				muori(i, "dilaniato dai Neoflesh")
			else:
				await aggiungi_ferita(i)
		"artiglio2":
			if stato_salute(p) == "pesante":
				muori(i, "dilaniato dai Neoflesh")
			elif stato_salute(p) == "ferito":
				await aggiungi_ferita(i)
			else:
				await aggiungi_ferita(i)
				await aggiungi_ferita(i)
		"boom":
			var s: String = x.st if x.get("st", "") != "" else p.pos
			info("BUM! La Mina strisciante esplode.", "pericolo")
			if not x.is_empty() and intrusi.has(x) and x.get("tipo", "") == "E":
				intrusi.erase(x)
			for j in pg_in(s):
				perdi_salute(j, 3, true)
		"snatch":
			perdi_salute(i, 1 + assorbiti, true)
			if p.stato == "attivo" and p.ferite.size() <= 2:
				await aggiungi_ferita(i)
		"ratatat":
			perdi_salute(i, 1, true)
			if not x.is_empty() and intrusi.has(x):
				var dove: String = x.st if x.st != "" else ""
				var cs: Array = corridoi_di(dove) if dove != "" else []
				cs = cs.filter(func(k): return not porta_chiusa(k) and occupazione(k) < 6)
				if not cs.is_empty():
					cs.sort_custom(func(a, b): return corridoi[a].rumore > corridoi[b].rumore)
					x.st = ""
					x.co = cs[0]
					x.colpi = 0
					info("Lo Sputafuoco si ritira in un Corridoio.")
		"clank":
			perdi_salute(i, 1, true)
			if p.stato == "attivo":
				var pag = carte_pagabili(p)
				if not pag.is_empty() and await si_no(i, "Clank! Scarti 1 carta Azione per non perdere altre 2 Salute?"):
					await paga(i, 1)
				else:
					perdi_salute(i, 2, true)
		_:
			await risolvi_attacco(e, x, i)
	cambiato.emit()

## Corazzato: quando verrebbe ucciso in una Stanza viene Respinto (senza scelta: il Corridoio con l'ID più basso)
func respingi_auto(x: Dictionary) -> bool:
	if x.st == "":
		return false
	var s: String = x.st
	var cs: Array = ordina_corridoi(corridoi_di(s)).filter(func(k): return occupazione(k) < 6)
	if cs.is_empty():
		return false
	var k: String = cs[0]
	if porta_chiusa(k) and corridoi[k].porta_lato == s:
		corridoi[k].porta = "distrutta"
	x.st = ""
	x.co = k
	x.colpi = 0
	corridoi[k].seg = false
	info("Il Corazzato resiste e viene Respinto nel Corridoio.", "uccisione")
	return true

func rimuovi_intruso(x: Dictionary, perche := "muore") -> void:
	if not neo() or not x.has("tipo"):
		super(x, perche)
		return
	if perche == "muore" and x.tipo == "C" and abilita.C and x.st != "" and intrusi.has(x):
		if respingi_auto(x):
			return
	var s: String = x.st
	intrusi.erase(x)
	info("%s %s." % [nome_x(x), perche], "uccisione")
	if perche != "muore":
		return
	if x.tipo == "E" and abilita.E and s != "":
		# Mina strisciante: 3 carte Attacco, se c'è un Bum! esplode
		var pescate = []
		for k in 3:
			var c = pesca_da("attacchi")
			if c != null:
				pescate.append(c)
		var bum = pescate.any(func(c): return c.nome == "Bum!")
		mazzi.attacchi.append_array(pescate)
		mescola(mazzi.attacchi)
		if bum:
			info("La Mina strisciante esplode morendo! Ogni Personaggio nella Stanza perde 3 Salute.", "pericolo")
			for j in pg_in(s):
				perdi_salute(j, 3, true)
	if x.tipo == "X":
		cultisti_morti += 1
		info("Un Cultista è distrutto: il culto Neoflesh perde forza (Cultisti rimasti %d)." % cultisti_vivi(), "uccisione")
		if fase == "giocatori" and corrente >= 0:
			abilita_da_scegliere.append(corrente)
		else:
			disattiva_ultima()

func disattiva_ultima() -> void:
	for k in range(ORDINE_ABILITA.size() - 1, -1, -1):
		var a: String = ORDINE_ABILITA[k]
		if abilita[a]:
			disattiva(a)
			return

func disattiva(a: String) -> void:
	abilita[a] = false
	info("Abilità disattivata: %s." % NOME_NEO.get(a if a != "X" else "X", a), "uccisione")
	if a == "A":
		# senza l'Abilità i Guizzanti tornano fragili: quelli già colpiti muoiono
		for x in intrusi.duplicate():
			if x.get("tipo", "") == "A":
				x.t = "larva"
				if x.colpi > 0:
					intrusi.erase(x)
					info("Un Guizzante ferito muore.", "uccisione")

## dopo un'azione: chi ha ucciso un Cultista sceglie l'Abilità da disattivare
func neo_risolvi_pendenti() -> void:
	while not abilita_da_scegliere.is_empty():
		var i: int = abilita_da_scegliere.pop_front()
		var op = []
		for a in ORDINE_ABILITA:
			if abilita[a]:
				op.append({"id": a, "testo": NOME_NEO[a]})
		if op.is_empty():
			return
		var a = await scegli_opzione(i, "Hai distrutto un Cultista: quale Abilità dei Neoflesh disattivi?", op)
		disattiva(str(a) if a != null else op[0].id)

func sparo(i: int, a: Dictionary, x: Dictionary, rilancio := false) -> void:
	var cult: bool = neo() and x.get("tipo", "") == "X"
	await super(i, a, x, rilancio)
	if cult:
		await neo_dopo_cultista(i)

func corpo_a_corpo(i: int, x: Dictionary, a = null, op_extra := {}) -> void:
	var cult: bool = neo() and x.get("tipo", "") == "X"
	await super(i, x, a, op_extra)
	if cult:
		await neo_dopo_cultista(i)

func neo_dopo_cultista(i: int) -> void:
	await neo_risolvi_pendenti()
	if abilita.X and pg[i].stato == "attivo":
		info("Il Cultista lancia un segnale: %s tira per il Rumore." % pg[i].nome)
		await tiro_rumore(i)

func raffica(i: int, a: Dictionary, k: String, gratis := false) -> void:
	if neo() and abilita.D:
		var n = intrusi_corr(k).filter(func(x): return x.get("tipo", "") == "D").size()
		if n > 0:
			info("Gli Sputafuoco rispondono al fuoco: %s perde %d Salute." % [pg[i].nome, n], "pericolo")
			perdi_salute(i, n, true)
			if pg[i].stato != "attivo":
				return
	await super(i, a, k, gratis)

func colpi_corridoio(k: String, n: int, da_pg := -1) -> void:
	if not neo():
		await super(k, n, da_pg)
		return
	var dentro = intrusi_corr(k)
	var corazzati = dentro.filter(func(x): return x.get("tipo", "") == "C")
	var altri = dentro.filter(func(x): return x.get("tipo", "") not in ["C", "Q"])
	# i Corazzati prendono i Colpi per primi e ne vogliono 2 alla volta
	if abilita.C:
		for x in corazzati:
			if n < 2:
				n = 0
				break
			n -= 2
			rimuovi_intruso(x)
	else:
		altri = corazzati + altri
	for x in altri:
		if n <= 0:
			break
		n -= 1
		rimuovi_intruso(x)
	var q = regina_in_gioco()
	if n > 0 and not q.is_empty() and q.co == k:
		await colpi_regina(mini(n, soglia_regina() - regina_colpi), false, da_pg)

func colpi_regina(n: int, critico: bool, da_pg := -1) -> void:
	if not neo():
		await super(n, critico, da_pg)
		return
	if not regina_viva:
		return
	regina_colpi += n
	info("Il Cervello madre subisce %d Colpi (%d/%d)." % [n, mini(regina_colpi, soglia_regina()), soglia_regina()], "uccisione")
	if regina_colpi >= soglia_regina() or critico:
		regina_colpi = 0
		var c = mazzi.regina.pop_front() if not mazzi.regina.is_empty() else null
		if c == null:
			return
		carta.emit(c.img, "Salute del Cervello madre")
		for k in c.scarta:
			if not mazzi.regina.is_empty():
				mazzi.regina.pop_front()
		info("Il Cervello madre è ferito! Scarta %d carte Salute in più." % c.scarta, "uccisione")
		var morta: bool = mazzi.regina.is_empty()
		if da_pg >= 0 and eff != null:
			await eff.effetto_salute_regina(c, da_pg)
		if assorbiti >= int(c.req) and eff != null:
			await effetto_salute_neo(c.eff2)
		if morta:
			regina_viva = false
			var q = regina_in_gioco()
			if not q.is_empty():
				intrusi.erase(q)
			sacca = sacca.filter(func(t): return t.t != "regina")
			info("IL CERVELLO MADRE È DISTRUTTO!", "uccisione")

func effetto_salute_neo(e: String) -> void:
	var q = regina_in_gioco()
	if q.is_empty():
		return
	var dove: String = q.st if q.st != "" else q.co
	var in_corr: bool = q.co != ""
	match e:
		"attiva":
			await attiva_regina()
		"contam_stanza":
			if q.st != "":
				for j in pg_in(q.st):
					aggiungi_contaminazione(j, 1)
		"slasher1":
			await piazza_neo("B", dove, in_corr)
		"slasher2":
			await piazza_neo("B", dove, in_corr)
			await piazza_neo("B", dove, in_corr)
		"ironclad1":
			await piazza_neo("C", dove, in_corr)

# =====================================================================
#  Movimento
# =====================================================================

func muovi_gruppo(gruppo: Array, attivatore := -1) -> void:
	if neo():
		gruppo = gruppo.filter(func(x): return x.get("tipo", "") != "X")
	await super(gruppo, attivatore)

## movimento di un Evento Neoflesh: tutti gli Intrusi nei Corridoi dove c'è il tipo indicato, poi quelli nelle Stanze.
## I Guizzanti non si muovono mai con gli Eventi, i Cultisti mai.
func movimento_neo(tipi: Array, stanze_anche: bool) -> void:
	if not tipi.is_empty():
		for k in ordina_corridoi(corridoi.keys()):
			var dentro = intrusi_corr(k)
			if dentro.any(func(x): return x.get("tipo", "") in tipi):
				await muovi_gruppo(dentro.filter(func(x): return x.get("tipo", "") not in ["A", "X"]))
	if stanze_anche:
		for s in ordina_stanze(stanze.keys()):
			var g = intrusi_in(s).filter(func(x): return x.get("tipo", "") not in ["A", "X"])
			if not g.is_empty():
				await muovi_gruppo(g)

func corridoi_inesplorati_neo() -> Array:
	return ordina_corridoi(corridoi.keys().filter(func(k): return inesplorato(k) and not (corridoi[k].hib and not hib_scoperto)))

## fase degli Intrusi, passo 2: ogni Guizzante va verso il Corridoio inesplorato più vicino; se c'è già, lascia la mappa
func attiva_guizzanti() -> void:
	var meta: Array = corridoi_inesplorati_neo()
	for x in intrusi.duplicate():
		if not intrusi.has(x) or x.get("tipo", "") != "A":
			continue
		if x.co != "" and x.co in meta:
			intrusi.erase(x)
			for k in corpi.size():
				corpi[k] -= 1
			info("Un Guizzante porta via i resti: i Corpi avanzano di 1 sul tracciato dei Round.", "intruso")
			controlla_corpi()
			continue
		if x.st != "" and not pg_in(x.st).is_empty():
			continue
		var n = ("s:" + x.st) if x.st != "" else ("c:" + x.co)
		var dist = distanze_da(n)
		var best := ""
		var bd := 999
		for k in meta:
			var m = "c:" + k
			if dist.has(m) and dist[m] < bd:
				bd = dist[m]
				best = m
		if best == "":
			continue
		var dm = distanze_da(best)
		var opz = nodi_vicini(n).filter(func(m): return dm.has(m) and dm[m] == dm[n] - 1)
		if opz.is_empty():
			continue
		opz.sort_custom(func(a, b): return id_nodo(a) < id_nodo(b))
		var dest: String = opz[0]
		if dest.begins_with("s:"):
			var s = dest.substr(2)
			var kk: String = x.co
			if porta_chiusa(kk) and corridoi[kk].porta_lato == s:
				continue
			x.co = ""
			x.st = s
			controlla_lander_stanza(s)
			if not pg_in(s).is_empty():
				await entra_in_stanza(x, s)
		else:
			var kk = dest.substr(2)
			if porta_chiusa(kk) and corridoi[kk].porta_lato == x.st:
				continue
			if occupazione(kk) >= 6:
				continue
			x.st = ""
			x.co = kk
	cambiato.emit()

## Sequenza di assorbimento dei Corpi: quando il segnalino Round raggiunge un Corpo
func controlla_corpi() -> void:
	if not neo():
		return
	for c in corpi.duplicate():
		if c <= round:
			corpi.erase(c)
			assorbiti += 1
			if regina_viva and not pile.regina.is_empty():
				sacca.append(pile.regina.pop_back())
			info("Il Cervello madre assorbe un Corpo (%d assorbiti): un suo segnalino entra nella sacca e servono più Colpi per ferirlo." % assorbiti, "evento")

# =====================================================================
#  Sviluppo della sacca (scheda d'aiuto Neoflesh)
# =====================================================================

func sviluppo_neo() -> void:
	var t = await pesca_sacca_xyr()
	if t.is_empty():
		return
	var q = regina_in_gioco()
	match t.t:
		"vuoto":
			aggiungi_in_sacca("adulto")
			aggiungi_in_sacca("adulto")
			info("Sviluppo: segnalino vuoto, 2 segnalini Adulto in più nella sacca.", "intruso")
		"adulto":
			aggiungi_in_sacca("larva")
			aggiungi_in_sacca("larva")
			info("Sviluppo: Adulto, 2 segnalini Guizzante in più nella sacca.", "intruso")
		"larva":
			info("Sviluppo: Guizzante, tutti i Guizzanti si attivano.", "intruso")
			await attiva_guizzanti()
			if q.is_empty():
				await piazza_neo("A", Mappa.IBERNATORIO, false)
			else:
				await attiva_regina()
		"regina":
			if regina_viva:
				if q.is_empty():
					var alta := ""
					for s in stanze:
						if alta == "" or stanze[s].num > stanze[alta].num:
							alta = s
					info("Sviluppo: il Cervello madre compare nella Stanza con il numero più alto.", "intruso")
					await piazza_neo("Q", alta, false)
				else:
					info("Sviluppo: il Cervello madre si attiva!", "intruso")
					await attiva_regina()
	restituisci(t)

# =====================================================================
#  Eventi Neoflesh
# =====================================================================

func evento_neo(c: Dictionary) -> void:
	info("EVENTO: %s" % c.nome, "evento")
	carta.emit(c.img, "Evento")
	await pausa(0.5)
	await movimento_neo(c.mov, c.stanze)
	if c.ep != "":
		await effetto_neo(c.ep)
	if c.ec != "":
		if cultisti_vivi() >= int(c.n):
			info("I Cultisti vivi sono %d: l'effetto si attiva." % cultisti_vivi(), "evento")
			await effetto_neo(c.ec)
		else:
			info("Restano solo %d Cultisti: l'effetto non si attiva." % cultisti_vivi())
	if c.es != "" and c.es != "rimescola_carta":
		await effetto_neo(c.es)

func effetto_neo(e: String) -> void:
	match e:
		"twitch_zona":
			var n = 0
			for x in intrusi:
				if x.get("tipo", "") != "A":
					continue
				if x.st != "" and not pg_in(x.st).is_empty():
					continue
				if x.co != "" and inesplorato(x.co):
					continue
				x.st = Mappa.ATTERRAGGIO
				x.co = ""
				n += 1
			var nz = intrusi_in(Mappa.ATTERRAGGIO).filter(func(x): return x.get("tipo", "") == "A").size()
			for t in lz_scorte:
				lz_scorte[t] = maxi(0, lz_scorte[t] - nz)
			info("I Guizzanti saccheggiano la Zona d'atterraggio (scorte: Munizioni %d, Granate %d, Ossigeno %d, Medikit %d)." % [lz_scorte.M, lz_scorte.G, lz_scorte.O, lz_scorte.K], "evento")
		"fuori_neo":
			for i in ordine_turno():
				var p: Dictionary = pg[i]
				if p.larva:
					aggiungi_contaminazione(i, 1)
					p.scarti.append_array(p.mano)
					p.mano = []
					p.mazzo.append_array(p.scarti)
					p.scarti = []
					mescola(p.mazzo)
					await eff.schiusa(i)
				elif ha_computer(p.pos):
					pesca(i, 4)
					await eff.procedura_infezione(i)
					p.scarti.append_array(p.mano)
					p.mano = []
		"pericolo_tutti":
			for i in ordine_turno():
				await pericolo(i)
		"fuoco_computer":
			for s in stanze:
				if ha_computer(s):
					metti_fuoco(s)
			for s in stanze:
				if stanze[s].fuoco and not pg_in(s).is_empty():
					for kk in corridoi_di(s):
						if corridoi[kk].porta_slot and corridoi[kk].porta != "distrutta":
							corridoi[kk].porta = "chiusa"
		"lander_via":
			if lander == "volo":
				if lander_round >= ULTIMO_ROUND:
					lander = "distrutto"
					info("Il Lander viene abbattuto!", "morte")
				else:
					lander_round = mini(ULTIMO_ROUND, lander_round + 5)
					info("La difesa a lungo raggio respinge il Lander: arriverà al round %d." % lander_round, "evento")
		"slasher_cultisti":
			for s in ordina_stanze(stanze.keys()):
				if intrusi_in(s).any(func(x): return x.get("tipo", "") == "X"):
					await piazza_neo("B", s, false)
		"sabotaggio":
			for sez in ["A", "B", "C"]:
				var alta := ""
				for s in stanze:
					if Mappa.sezione(s) == sez and (alta == "" or stanze[s].num > stanze[alta].num):
						alta = s
				if alta != "":
					if stanze[alta].sic > 0:
						stanze[alta].sic -= 1
					await piazza_neo("A", alta, false)
		"detonazione":
			for s in stanze.keys():
				var mine = intrusi_in(s).filter(func(x): return x.get("tipo", "") == "E")
				if mine.is_empty():
					continue
				metti_guasto(s)
				metti_fuoco(s)
				for j in pg_in(s):
					perdi_salute(j, 3)
				for x in mine:
					intrusi.erase(x)
				info("Le Mine striscianti esplodono in %s!" % nome_stanza(s), "pericolo")
		"culto_cervello":
			var q = regina_in_gioco()
			if not q.is_empty():
				if q.st != "":
					metti_fuoco(q.st)
					for j in pg_in(q.st):
						perdi_salute(j, 2)
					metti_guasto(q.st)
				elif corridoi[q.co].rinf:
					corridoi[q.co].rinf = false
		"imboscata":
			var b_lz = intrusi_in(Mappa.ATTERRAGGIO).any(func(x): return x.get("tipo", "") == "B")
			if b_lz and lander == "atterrato":
				lander = "distrutto"
				for p in pg:
					if p.stato == "lander":
						p.stato = "attivo"
						p.pos = Mappa.ATTERRAGGIO
				info("Gli Squartatori distruggono il Lander!", "morte")
			else:
				await piazza_neo("B", Mappa.ATTERRAGGIO, false)
		"conversione":
			var q = regina_in_gioco()
			if not q.is_empty():
				for k in 2:
					if q.st != "" and not pg_in(q.st).is_empty():
						break
					await muovi_gruppo([q])
				if q.st != "":
					var v = DADO_RAFFICA[rng.randi_range(0, 5)]
					var n: int = 4 if v is String else int(v)
					dado.emit("raffica", v)
					for j in pg_in(q.st):
						perdi_salute(j, n)
					metti_guasto(q.st)
		"autodistruzione":
			if not auto_rimossa and auto_round < 0:
				auto_round = round + 5
				info("Protocollo di epurazione: AUTODISTRUZIONE al round %d!" % auto_round, "morte")
		"fuoco_automatico":
			for i in ordine_turno():
				var p: Dictionary = pg[i]
				for kk in corridoi_di(p.pos):
					if porta_chiusa(kk):
						continue
					if intrusi_corr(kk).any(func(x): return x.get("tipo", "") == "D"):
						perdi_salute(i, 2)
						info("Gli Sputafuoco aprono il fuoco su %s." % p.nome, "pericolo")
						break
		"febbre":
			for i in ordine_turno():
				var p: Dictionary = pg[i]
				if p.stato != "attivo" or not ha_computer(p.pos):
					continue
				p.mano.append_array(p.mazzo)
				p.mano.append_array(p.scarti)
				p.mazzo = []
				p.scarti = []
				var n = p.mano.filter(func(c): return c.k == "contam").size()
				await eff.procedura_infezione(i)
				if n > 0:
					perdi_salute(i, n)
				p.scarti.append_array(p.mano)
				p.mano = []
		"ossigeno_via":
			supporto_rimosso = true
			for k in supporto:
				supporto[k] = false
			info("Il Supporto vitale si spegne e non si potrà più riaccendere.", "evento")
		"fuoco_guasto_iber":
			metti_fuoco(Mappa.IBERNATORIO)
			metti_guasto(Mappa.IBERNATORIO)
		"twitch_computer":
			for s in ordina_stanze(stanze.keys()):
				if ha_computer(s) and not pg_in(s).is_empty():
					await piazza_neo("A", s, false)
		_:
			await eff.effetto_evento(e)

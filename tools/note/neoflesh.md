# Neoflesh Cult - trascrizione (lavoro in sospeso)
Simboli: ingranaggio=Crawlmine(E), mirino=Firespitter(D), scudo=Ironclad(C), fulmine=Slasher(B), twitchling=A, Q=Motherbrain.
Requisiti corpi assorbiti: 1+, 2+, 3.
## Attacchi (img neo_attacco_NN): riga tipo / riga MB(req) / altrimenti
00 Boom E: tutti nella stanza -3 salute, crawlmine torna in riserva | MB3 muori | pesca altra
01 Boom E | MB2 pesante muori/ferito 1FG/altrimenti 2FG | -1 +contam
02 Boom E | MB1 -2 +contam | contam
03 Boom E | MB1 pesante muori altrimenti FG+contam | -2
04,05 Snatch | MB1 -1 e -1 per corpo; se <=2 FG prendi 1 FG | -2
06 Ratatat D: -1 e il firespitter va nel corridoio adiacente con numero più alto | MB2 artiglio | pesca altra
07 Ratatat D | MB2 artiglio | -1 +contam
08 Ratatat D | MB1 -3 | -1
09 Mancato (rimescola)
10 Cling C: -1, scarta 1 carta Azione o -2 | MB1 -2 | -1+contam
11 Clank C | MB1 -2 | contam
12 Clank C | MB2 pesante muori altrimenti FG+contam | pesca altra
13,14 Slash B: pesante muori altrimenti FG+contam | MB3 muori | pesante muori altrimenti FG
15 Slash B | MB2 artiglio | pesante muori altrimenti FG
16 Slash B+MB1: FG+contam | -1+contam
17 Slash B | MB2 muori | pesca altra
18 Slash B+MB2: FG+contam | -2
19 Slash B | MB1 -2 | contam
## Eventi (mov tipo; n=cultisti; ec cond; es fondo)
00 Cleanup: nessuno si muove; n3 twitchling non con PG e non in inesplorato -> Zona atterraggio, per ognuno scarta 1 gettone tattico per tipo dalla ZA; risolvi rumore inesplorati
01 Leaving the frame: nessuno si muove; n1 infetti: +1contam, scarta tutte A, rimescola, schiusa; altri in stanza computer: pesca 4A, infezione, scarta; rimescola mazzo eventi
02 Cryosleep: mov Q+stanze; fuoco+guasto Ibernatorio; n2 pericolo tutti
03 System overload: mov E+stanze; n2 fuoco in stanze computer, chiudi porte dove PG e fuoco; rumore inesplorati
04 Life support failure: mov C+stanze; supporto off + guasto in LSC; n5 pericolo tutti
05 Long-range defense: mov D+stanze; n3 lander su 14 -> rimosso, altrimenti +5 (max14); rimescola questa carta
06 Fire breath: mov C+stanze; soffio fuoco; n4 pericolo tutti
07 Extermination: mov B+stanze; n1 1 slasher in ogni stanza con cultista; rumore inesplorati
08 Generators overheat: mov B+stanze; generatori; n3 pericolo tutti
09 Sabotage: mov C+stanze; n2 in ogni sezione stanza num più alto: togli 1 sicurezza e metti 1 twitchling; risolvi rumore inesplorati
10 Detonation: mov E (no stanze); n2 stanze con crawlmine: guasto, fuoco, PG -3, crawlmine in riserva; rumore inesplorati
11 Part of the cult: mov D+stanze; n1 fuoco stanza MB, PG con MB -2, guasto su MB; rumore inesplorati
12 Ambush: mov B; n2 se slasher e lander in ZA rimuovi lander, altrimenti 1 slasher in ZA; rimescola questa carta
13 Neoflesh conversion: mov D+stanze; n3 MB muove fino a 2 verso PG; dado raffica: PG con MB perdono salute = risultato; guasto su MB; risolvi rumore inesplorati
14 Damaging fire: mov E+stanze; incendio devastante; n4 pericolo tutti
15 Purge: mov E+stanze; n4 autodistruzione; tiro rumore tutti
16 Autofire: mov B+stanze; n1 PG adiacente a corridoio con firespitter senza porte perde 2; risolvi rumore inesplorati
17 Artificial fever: mov Q+stanze; n1 PG in stanza computer pescano tutte le A, infezione, -1 salute per contaminazione; tiro rumore tutti
18 Oxygen absorption: mov C+stanze; n5 togli supporti off dal gioco, gli on diventano off; rimescola questa carta
19 Facility intrusion: mov D+stanze; n1 1 twitchling in ogni stanza computer con PG; tiro rumore tutti
## Salute regina (scarta / alto / MB req: basso)
00 0 PG nella stanza pescano 2A | 2+ attiva
01 0 respingi | 1+ PG nella stanza +1 contam
02 0 respingi | 3 1 slasher
03 1 respingi | 1+ 1 ironclad
04 1 respingi | 3 2 slasher
05 1 tiro rumore PG | 2+ attiva
06 1 pescano 2A | 1+ contam
07 2 tiro rumore | 3 2 slasher
08 2 respingi | 1+ ironclad
09 3 tiro rumore | 1+ contam
10 3 respingi | 2+ attiva
11 3 guasto stanza MB | 1+ ironclad
## Esplorazione (corr, rumore, stanza, cultista, ingresso)
00 ? NW NE SW SE tutti rumore; guasto; cultista; chiudi porte, rimuovi
01 ABC NE* E SW; 2 firespitter+1 twitch nel corridoio, rumore
02 ABC NW* E SE*; 2 ironclad+twitch, rumore
03 ABC W E*; 2 slasher+twitch, rumore
04 ? NE* SW SE; cultista; pericolo, rimuovi
05 ABC NE SE*; fuoco; cultista; rumore
06 ABC NE* E SW; guasto; cultista; rumore
07 ABC W E; cultista; chiudi porte, pericolo
08 ABC NE E* SW; guasto; cultista; chiudi porte, rumore
09 ABC E SE?; fuoco; cultista; chiudi porte, rumore
10 ABC NE E* SW; cultista; pericolo
11 ? NW NE* SW SE; fuoco+guasto; chiudi porte, rumore, rimuovi

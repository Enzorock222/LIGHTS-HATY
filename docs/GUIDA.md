# Guida d'uso

All'avvio si apre uno **show dimostrativo**: 6 PAR RGBW e 4 teste mobili, già programmati. Premi la **barra spaziatrice** per vederlo sul palco 2D.

## 1. Fari: Patch e gruppi

- **Aggiungi fari**: cerca il profilo, scegli il modo DMX (il numero di canali impostato sul faro) e la quantità. Il programma assegna il primo indirizzo libero e crea un gruppo con i fari aggiunti.
- **Modificare un faro**: selezionalo nella tabella; a destra puoi cambiare nome, modo, universo e indirizzo.
- **Indirizza automaticamente**: riassegna tutti gli indirizzi in sequenza, senza sovrapposizioni e senza spezzare un faro tra due universi. Le sovrapposizioni vengono segnalate in arancione.
- **Gruppi**: seleziona più fari e premi *Crea gruppo dalla selezione*. L'ordine del gruppo (da sinistra a destra sul palco) è quello in cui scorrono chase e onde.
- **Posizione sul palco**: trascina i fari nella vista 2D.

## 2. Libreria fari

- **Profili generici** integrati: dimmer, PAR RGB/RGBW/RGBWA+UV, barre LED, strobo, bianco variabile, teste mobili spot, wash e beam, spot CMY.
- **Open Fixture Library**: scegli il produttore, poi il modello, e premi *Scarica e importa*. Serve una connessione Internet; il profilo resta salvato sul Mac.
- **Importa file**: accetta i file JSON dell'OFL (anche scaricati a mano da open-fixture-library.org) e i profili esportati da Lights Haty.

## 3. Audio e programmazione automatica

1. **Importa brano** (WAV, AIFF, MP3, M4A). L'analisi rileva BPM, battiti, sezioni (calmo, medio, alto) e accenti.
2. Controlla il BPM: se serve, correggilo a mano o con **Tap tempo**.
3. Scegli **palette** ed **energia**, poi decidi se usare strobo, movimento e marcatori.
4. **Genera programmazione automatica**: crea le tracce "Auto · …" divise per ruolo:
   - *Colore* (PAR e barre): respiro nelle parti calme, pulse e chase nelle parti medie, alternanze sul beat nelle parti energiche;
   - *Teste mobili*: luce più movimento (sweep e cerchi a tempo);
   - *Dimmer*: pulse sui battiti;
   - *Accenti*: flash bianco sui "drop" e strobo sui colpi più forti.
5. Ritocca quello che vuoi. Se rigeneri, vengono sostituite solo le tracce "Auto · …": le tue tracce restano.

## 4. Timeline e palco

- **Righello** (in alto): clicca o trascina per spostare il cursore. Le linee gialle sono i **marcatori**.
- **Tracce**: ognuna agisce su un gruppo di fari, oppure su tutti. Le tracce più in basso hanno la precedenza su quelle più in alto.
- **Clip**: clicca per selezionarlo, trascina per spostarlo (con *Aggancia ai battiti* si allinea alla griglia).
- **Inspector** (a destra): effetto, colori, intensità, periodo in battiti, sfasamento tra fari, ampiezza del movimento, tempi e dissolvenze.
- **Effetto al cursore**: aggiunge un clip di 2 battute alla traccia selezionata.
- **Marcatore**: crea un punto con nome, richiamabile da QLab (`/haty/cue "nome"`) o con **GO**.
- **Scorciatoie**: barra spaziatrice = play/pausa · ⌘. = stop · ⌘↩ = GO · ⇧⌘B = blackout · ⌘S = salva.

## 5. Uscite DMX

| Uscita | Quando usarla |
|---|---|
| **Art-Net** | Nodi DMX di rete, console e fari con ingresso Ethernet. IP vuoto = broadcast. L'universo 1 dello show corrisponde all'universo Art-Net 0 (offset −1). |
| **sACN** | Lo standard ESTA, molto diffuso nei teatri. IP vuoto = multicast. |
| **Enttec DMX USB Pro** (e compatibili) | Un universo via USB, collegamento diretto ai fari. |
| **Open DMX / FTDI** | Interfacce USB economiche. Sperimentale: per gli show si consiglia una "Pro" o un nodo di rete. |

Premi **Applica** dopo ogni modifica. Il **monitor DMX** mostra i 512 canali dell'universo scelto.

## 6. Rimappatura in una nuova location

- **Sostituzione rapida**: per ogni tipo di faro dello show scegli il faro che lo sostituisce, poi premi *Sostituisci*.
- **Inventario**: elenca i fari disponibili (tipo, modo, quantità), poi premi *Calcola rimappatura*. Per ogni faro vedi a cosa viene abbinato, con la compatibilità in percentuale e gli avvisi (ad esempio "perde il movimento pan/tilt" o "colori approssimati dalla ruota colori"). Premi *Applica allo show* per confermare.
- Puoi sempre **ripristinare lo show precedente**.
- Dopo la rimappatura, controlla la **Patch** e imposta sui fari reali gli indirizzi indicati.

## 7. File

- **⌘S** salva lo show in un file `.lightshow`. Il file contiene anche i profili dei fari usati, quindi si apre su qualsiasi Mac con Lights Haty.
- Il brano audio non viene copiato nel file. Se sposti lo show su un altro Mac, porta anche il file audio e reimportalo dalla sezione Audio.

# Integrazione con QLab

Lights Haty si integra con QLab tramite **OSC** (Open Sound Control).

Lo schema consigliato è: **QLab gestisce la scaletta e l'audio, Lights Haty esegue le luci**. Quando parte una cue di QLab, QLab invia un comando OSC a Lights Haty, che avvia lo show giusto in sincronia.

## 1. Avviare il server OSC in Lights Haty

Sezione **QLab / OSC e scaletta** → porta (predefinita `7700`) → **Avvia**.
In alto a destra trovi l'IP di questo Mac: ti serve se QLab gira su un computer diverso.

## 2. Configurare QLab 5

1. *Workspace Settings → Network* → aggiungi una **destinazione** di tipo **OSC**:
   - nome: `Lights Haty`
   - indirizzo: `127.0.0.1` se è lo stesso Mac, altrimenti l'IP mostrato da Lights Haty
   - porta: `7700`
2. In scaletta crea una **Network Cue** con destinazione `Lights Haty` e messaggio:

   ```
   /haty/play "Nome dello show"
   ```

3. Metti la Network Cue e la Audio Cue del brano **nello stesso Group Cue** in modalità "avvia tutte insieme", così partono nello stesso istante.
4. In Lights Haty, nella sezione **Audio**, disattiva *"Riproduci l'audio da questo Mac"*: suona QLab, Lights Haty segue il tempo.

> In QLab 4 la procedura è la stessa: *Settings → Network → Patch* e poi la Network Cue di tipo "OSC message".

## 3. Scaletta

Per richiamare show diversi con `/haty/play "nome"`, aggiungili alla **Scaletta** (sezione QLab / OSC). Il nome dello show è quello salvato nel file e si può modificare nella scaletta. Lo show viene caricato e avviato dall'inizio.

## Comandi disponibili

| Indirizzo | Argomenti | Effetto |
|---|---|---|
| `/haty/play` | `"nome"` (facoltativo) | Avvia dall'inizio; con il nome carica quello show dalla scaletta |
| `/haty/resume` | — | Riprende dalla posizione attuale |
| `/haty/pause` | — | Pausa |
| `/haty/stop` | — | Stop e ritorno all'inizio |
| `/haty/go` | — | Salta al prossimo marcatore e avvia |
| `/haty/cue` | `"nome"` oppure numero | Salta a un marcatore (anche `/haty/cue/ritornello`) |
| `/haty/seek` | secondi | Sposta il cursore |
| `/haty/sync` | secondi | Allinea il tempo: corregge solo se lo scarto supera 40 ms |
| `/haty/blackout` | `1` / `0` | Blackout attivo / disattivo |
| `/haty/master` | `0…1` | Master generale |

Gli stessi comandi funzionano da Bitfocus Companion (Stream Deck), TouchOSC, console luci con OSC o script.

## Comandi verso QLab

Dalla stessa sezione Lights Haty può inviare a QLab (porta 53000) i comandi **GO** e **Stop**. Se in QLab è impostato un passcode OSC, inseriscilo nel campo apposito.

## Precisione della sincronizzazione

- Con `/haty/play` inviato nello stesso Group Cue dell'audio, lo scarto è quello della rete locale: pochi millisecondi.
- Per i brani lunghi o per la massima precisione, si può aggiungere in QLab una seconda Network Cue che invia `/haty/sync <secondi>` nei punti chiave.
- La **roadmap** prevede anche la lettura del **timecode MIDI (MTC) / LTC** generato da QLab e l'interrogazione automatica di `actionElapsed` della cue audio. Il client per `actionElapsed` è già pronto nel codice (`QLabClient.actionElapsed`).

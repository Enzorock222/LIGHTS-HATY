# Lights Haty

Un'app per **macOS** che serve a programmare le luci di uno show **sincronizzate a un brano**, su qualsiasi tipo di faro: dal PAR LED economico alle teste mobili professionali.

- **Timeline sincronizzata all'audio**: tracce, clip ed effetti a tempo (pulse, chase, arcobaleno, strobo, sweep, cerchi…). Le durate sono espresse in battiti e seguono il BPM del brano.
- **Visualizzazione 2D del palco** in tempo reale: mostra colori, intensità e fasci delle teste mobili, sia mentre programmi sia durante lo show.
- **Programmazione automatica**: carichi il brano e l'app ne rileva BPM, battiti, sezioni ed energia, poi genera una programmazione completa che puoi ritoccare a mano.
- **Ogni tipo di hardware**: profili generici integrati più **l'importazione diretta dalla [Open Fixture Library](https://open-fixture-library.org)**, un database aperto con migliaia di fari di centinaia di marche.
- **Rimappatura con un click**: programmi su fari X e in teatro o al palazzetto passi ai fari Y. La sostituzione può essere rapida (tutti i fari di un tipo) oppure calcolata automaticamente sull'inventario della location, con un punteggio di compatibilità.
- **Uscite**: Art-Net, sACN (E1.31), Enttec DMX USB Pro e Open DMX (FTDI).
- **Integrazione con QLab** via OSC: QLab avvia gli show dalla scaletta, salta ai marcatori, attiva il blackout e sincronizza il tempo. Funziona anche con Companion/Stream Deck e TouchOSC.

> Stato: **versione 0.1 (base completa)**. La [roadmap](docs/ROADMAP.md) elenca i passi successivi (timecode MIDI/LTC, matrici pixel, luci smart Hue/WLED, vista 3D…).

---

## Installare l'app su un altro Mac (file .dmg)

1. Apri la pagina del repository su GitHub → **Actions** → l'ultima esecuzione verde di **Build** → scarica uno degli artefatti **LightsHaty-dmg-…** (sono zip con dentro il `.dmg`, identici: il DMG funziona su Mac Apple Silicon e Intel).
   Quando viene pubblicato un tag di versione (per esempio `v0.1.0`), il `.dmg` compare anche nella pagina **Releases**.
2. Apri il `.dmg` e trascina **Lights Haty** nella cartella **Applicazioni**.
3. **Al primo avvio**: l'app non è firmata con un certificato Apple Developer, quindi macOS la blocca. Fai **clic destro → Apri → Apri**. Se non basta, vai in *Impostazioni di Sistema → Privacy e sicurezza → "Apri comunque"*.
4. Quando macOS chiede l'accesso alla **rete locale**, consentilo: serve per Art-Net, sACN e QLab.

Requisiti: macOS 13 Ventura o successivo, Mac Apple Silicon o Intel.

## Compilare da sorgente (su un Mac)

```bash
git clone https://github.com/Enzorock222/LIGHTS-HATY.git
```

```bash
cd LIGHTS-HATY && swift run LightsHaty
```

Per creare il `.dmg` in locale (serve Xcode o i Command Line Tools):

```bash
scripts/build_dmg.sh 0.1.0
```

Il file finisce in `dist/`. Per aprire il progetto in Xcode basta aprire la cartella: Xcode legge `Package.swift`.

---

## Come si usa (in breve)

1. **Patch e gruppi** → *Aggiungi fari*: scegli il profilo (generico o importato), il modo DMX e la quantità. Gli indirizzi vengono assegnati in automatico.
2. **Audio e auto-programmazione** → *Importa brano*: l'analisi parte da sola. Scegli palette ed energia, poi premi **Genera programmazione automatica**.
3. **Timeline e palco**: guarda il risultato e ritoccalo. Selezioni e trascini i clip, li modifichi nell'inspector, aggiungi tracce, effetti e marcatori.
4. **Uscite DMX**: aggiungi Art-Net, sACN o un'interfaccia USB, poi premi *Applica*. Il monitor DMX mostra i valori in uscita.
5. **Rimappatura**: in un'altra location sostituisci i fari, oppure inserisci l'inventario e lascia calcolare l'abbinamento al programma.
6. **Stage e location**: scegli la location (club, teatro, festival, spiaggia…), inserisci le misure, posiziona musicisti, strumenti e luci, e guarda il risultato in 3D.
7. **Palette e cue list**: look riutilizzabili e sequenze di cue con dissolvenze, come su una console; effetti shape e pixel mapping; import di fari GDTF e scene MVR.
8. **QLab / OSC**: avvia il server OSC e crea in QLab le Network Cue (vedi [docs/QLAB.md](docs/QLAB.md)).

La guida completa è in [docs/GUIDA.md](docs/GUIDA.md).

## Documentazione

| Documento | Contenuto |
|---|---|
| [docs/GUIDA.md](docs/GUIDA.md) | Guida d'uso passo per passo |
| [docs/QLAB.md](docs/QLAB.md) | Integrazione con QLab: Network Cue, comandi OSC, sincronizzazione |
| [docs/ARCHITETTURA.md](docs/ARCHITETTURA.md) | Come è costruito il programma (moduli, modello astratto, algoritmi) |
| [docs/ROADMAP.md](docs/ROADMAP.md) | Prossime tappe |

## Su cosa si basa

- [Open Fixture Library](https://github.com/OpenLightingProject/open-fixture-library) (MIT): il formato e il database dei profili dei fari.
- [Art-Net 4](https://art-net.org.uk) e [ANSI E1.31 / sACN](https://tsp.esta.org): i protocolli DMX su rete.
- Il protocollo dell'Enttec DMX USB Pro (messaggio "label 6").
- Il [dizionario OSC di QLab 5](https://qlab.app/docs/v5/scripting/osc-dictionary-v5/).
- Il beat tracking a programmazione dinamica di D. Ellis (2007), lo stesso approccio usato da librosa.

## Struttura del repository

```
Package.swift                 progetto Swift (apribile con Xcode)
Sources/LightsCore            modello: fari, show, effetti, rendering DMX, rimappatura, import OFL
Sources/LightsAudio           analisi audio (BPM, battiti, sezioni) e programmazione automatica
Sources/LightsOutput          Art-Net, sACN, Enttec USB, motore di invio a 40 Hz
Sources/LightsOSC             OSC: server comandi e client QLab
Sources/LightsHatyApp         interfaccia macOS (SwiftUI)
Tests/LightsCoreTests         test automatici del motore
scripts/build_dmg.sh          crea .app e .dmg
.github/workflows/build.yml   compila e testa su ogni push e produce il .dmg
```

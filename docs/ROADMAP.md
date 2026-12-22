# Roadmap

## ✅ Tappa 1: base completa (questa versione)

- Modello astratto dello show, timeline con tracce, clip, dissolvenze e 12 tipi di effetto.
- 11 profili generici integrati e import dalla Open Fixture Library (online oppure da file).
- Rendering DMX per RGB/RGBW/RGBA/CMY, ruota colori, bianco variabile, pan/tilt a 16 bit, strobo.
- Uscite Art-Net, sACN, Enttec DMX USB Pro, Open DMX (sperimentale), monitor DMX.
- Vista 2D del palco in tempo reale, con fari trascinabili.
- Analisi audio (BPM, battiti, sezioni, accenti) e programmazione automatica con palette ed energia regolabile.
- Rimappatura: sostituzione rapida e abbinamento automatico sull'inventario, con punteggio di compatibilità.
- QLab via OSC: play/stop/go/cue/seek/sync/blackout/master, scaletta, invio GO/Stop a QLab.
- CI su GitHub che testa e produce il `.dmg`.

## ✅ Funzioni da console professionale

- [x] Palette (intensità, colore, posizione, beam) e cue list con tracking, dissolvenze, follow/wait, GO/Back/salto/rilascio da QLab.
- [x] Effetti shape con fase, ali, gruppi e blocchi; pixel mapping sulla pianta e fari a celle.
- [x] Timecode MTC da QLab.
- [x] Backup automatico e recupero dopo una chiusura anomala; uscite di rete con intervalli di universi.
- [ ] Controller MIDI fisico (fader e tasti), se servirà in futuro.
- [ ] Timecode LTC (audio).

## Tappa 2: sincronizzazione professionale

- [x] Ricezione del **MIDI Timecode (MTC)** via CoreMIDI, con offset per brano.
- [ ] Ricezione **LTC** da ingresso audio.
- [ ] Interrogazione automatica di `actionElapsed` della cue audio di QLab (il client è già pronto).
- [ ] Ricezione Art-Net Timecode.
- [ ] Modalità "segui QLab": correzione continua della deriva.

## Tappa 3: editor più potente

- [ ] Annulla/ripeti (undo/redo) completo.
- [ ] Ridimensionare i clip trascinandone i bordi; selezione multipla; copia/incolla.
- [ ] Curve di automazione (intensità, colore, posizione) disegnabili.
- [x] Libreria di "look" e preset di posizione (palette).
- [ ] Programmazione dal vivo registrando da controller MIDI (fader e pulsanti).
- [x] Effetti per singoli pixel su barre LED e matrici (GDTF e profili pixel integrati). Da fare: canali "matrix" dell'OFL.

## Tappa 4: più hardware

- [ ] **Philips Hue Entertainment** (streaming a bassa latenza), **WLED** (DDP/E1.31), Nanoleaf, LIFX.
- [ ] Altre interfacce USB: DMXking, uDMX.
- [ ] Discovery Art-Net (ArtPoll) e **RDM**, per riconoscere da soli i fari collegati e proporre la patch.
- [ ] Ingresso DMX/Art-Net (per registrare da una console esistente).

## Tappa 5: analisi audio avanzata

- [ ] Rilevamento di strofa, ritornello e drop tramite somiglianza tra le sezioni (matrice di auto-somiglianza).
- [ ] Separazione di batteria, basso e voce per assegnare strumenti diversi a gruppi di fari diversi.
- [ ] Stili di auto-programmazione (rock, EDM, teatro, concerto acustico) e generazione per stile.
- [ ] Analisi accelerata con Accelerate/vDSP.

## Tappa 6: visualizzazione e distribuzione

- [x] Vista **3D** del palco (SceneKit) con location, musicisti, strumenti e fasci animati.
- [ ] Fumo/haze volumetrico più realistico.
- [x] Import di fari **GDTF** (oltre 10.000 modelli professionali) e di scene **MVR**.
- [ ] Forme 3D reali dei fari dai modelli contenuti nei file GDTF.
- [ ] App **iPad** come telecomando e monitor (stesso motore `LightsCore`).
- [ ] Firma e notarizzazione Apple (Developer ID), per installare senza l'avviso di Gatekeeper.
- [ ] Aggiornamenti automatici (Sparkle).

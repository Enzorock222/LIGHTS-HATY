#if os(macOS)
import SwiftUI
import AppKit
import AVFoundation
import UniformTypeIdentifiers
import LightsCore
import LightsAudio

/// Più brani sulla timeline: aggiunta, spostamento, audio dei brani, intermezzi e comandi da QLab.
extension AppModel {

    // MARK: - Aggiunta e modifica dei brani

    func addSongsFromAudioPanel() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.audio]
        p.allowsMultipleSelection = true
        p.message = "Scegli uno o più brani: verranno messi in fila sulla timeline"
        guard p.runModal() == .OK else { return }
        for url in p.urls { addSong(audio: url) }
    }

    func addSong(audio url: URL) {
        let duration = (try? AVAudioPlayer(contentsOf: url))?.duration ?? 180
        let song = show.addSong(SongBlock(name: url.deletingPathExtension().lastPathComponent,
                                          start: show.nextSongStart, duration: max(1, duration),
                                          audioFilePath: url.path))
        selectedSongID = song.id
        markDirty()
        analyzeSong(song, mergeBeats: true)
    }

    func addEmptySong() {
        let n = show.songList.count + 1
        let song = show.addSong(SongBlock(name: "Brano \(n)", start: show.nextSongStart, duration: 180))
        selectedSongID = song.id
        markDirty()
    }

    /// Trasforma lo show attuale (un brano unico) nel primo brano della serata.
    func songFromCurrentShow() {
        guard show.songList.isEmpty else { return }
        let song = show.addSong(SongBlock(name: show.name, start: 0, duration: show.duration,
                                          audioFilePath: show.audioFilePath, bpm: show.beatGrid.bpm))
        if let a = analysis { songAnalyses[song.id] = a; analysisSongID = song.id }
        selectedSongID = song.id
        markDirty()
    }

    func chooseAudio(for id: UUID) {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.audio]
        guard p.runModal() == .OK, let url = p.url else { return }
        songPlayers[id] = nil
        updateSong(id) { s in
            s.audioFilePath = url.path
            if let d = (try? AVAudioPlayer(contentsOf: url))?.duration { s.duration = max(1, d) }
            s.name = s.name.hasPrefix("Brano ") ? url.deletingPathExtension().lastPathComponent : s.name
        }
        if let song = show.song(id) { analyzeSong(song, mergeBeats: true) }
    }

    func updateSong(_ id: UUID, _ change: (inout SongBlock) -> Void) {
        guard var list = show.songs, let i = list.firstIndex(where: { $0.id == id }) else { return }
        change(&list[i])
        show.songs = list
        markDirty()
    }

    func moveSong(_ id: UUID, to start: TimeInterval) {
        show.moveSong(id, to: snapToBeat ? start.rounded() : start)
        markDirty()
    }

    func resizeSong(_ id: UUID, start: TimeInterval? = nil, end: TimeInterval? = nil) {
        if let start { show.resizeSong(id, start: start) }
        if let end, let s = show.song(id) { show.resizeSong(id, duration: end - s.start) }
        markDirty()
    }

    func deleteSong(_ id: UUID) {
        show.removeSong(id)
        songPlayers[id]?.stop()
        songPlayers[id] = nil
        songAnalyses[id] = nil
        if selectedSongID == id { selectedSongID = nil }
        if analysisSongID == id { analysisSongID = nil }
        markDirty()
    }

    func songBinding(_ id: UUID) -> Binding<SongBlock>? {
        guard show.song(id) != nil else { return nil }
        return Binding(
            get: { [weak self] in self?.show.song(id) ?? SongBlock(name: "", start: 0, duration: 1) },
            set: { [weak self] new in self?.updateSong(id) { $0 = new } })
    }

    func resetSongs() {
        for p in songPlayers.values { p.stop() }
        songPlayers = [:]
        activeSongPlayerID = nil
        activeIntermission = nil
        selectedSongID = nil
        analysisSongID = nil
        songAnalyses = [:]
        lastSongID = nil
    }

    /// Quando si seleziona un brano, la sezione Audio mostra la sua analisi.
    func songSelectionChanged() {
        guard let id = selectedSongID else { return }
        if let a = songAnalyses[id] {
            analysis = a
            analysisSongID = id
        }
    }

    // MARK: - Analisi dell'audio dei brani

    func analyzeSong(_ song: SongBlock, mergeBeats: Bool) {
        guard let path = song.audioFilePath, FileManager.default.fileExists(atPath: path) else { return }
        let url = URL(fileURLWithPath: path)
        let id = song.id
        isAnalyzing = true
        statusMessage = "Analisi di \(url.lastPathComponent)…"
        Task.detached(priority: .userInitiated) {
            let result = AppModel.analyzeFile(url)
            await MainActor.run {
                self.isAnalyzing = false
                guard let result else { self.statusMessage = "Analisi non riuscita: \(url.lastPathComponent)"; return }
                self.songAnalyses[id] = result
                if mergeBeats, let current = self.show.song(id) {
                    self.show.mergeBeats(result.beats, bpm: result.bpm, into: current)
                    self.updateSong(id) { $0.bpm = result.bpm }
                }
                if self.selectedSongID == id || self.analysisSongID == nil {
                    self.analysis = result
                    self.analysisSongID = id
                }
                self.statusMessage = String(format: "%@: %.1f BPM", url.deletingPathExtension().lastPathComponent, result.bpm)
            }
        }
    }

    // MARK: - Audio dei brani

    func songPlayer(for song: SongBlock) -> AVAudioPlayer? {
        if let p = songPlayers[song.id] { return p }
        guard let path = song.audioFilePath else { return nil }
        guard let p = try? AVAudioPlayer(contentsOf: URL(fileURLWithPath: path)) else {
            log("Audio non trovato per \"\(song.name)\": \(path)")
            return nil
        }
        p.prepareToPlay()
        p.volume = playAudioLocally ? 1 : 0
        songPlayers[song.id] = p
        return p
    }

    func activeSongPlayer() -> (song: SongBlock, player: AVAudioPlayer)? {
        guard let id = activeSongPlayerID, let song = show.song(id), let p = songPlayers[id] else { return nil }
        return (song, p)
    }

    /// Fa suonare (o tace) l'audio del brano sotto il cursore.
    func syncSongAudio(force: Bool = false) {
        guard playback.isPlaying, let song = show.song(at: playback.time), song.audioFilePath != nil,
              let p = songPlayer(for: song) else {
            stopSongAudio()
            return
        }
        var restart = force
        if activeSongPlayerID != song.id {
            stopSongAudio()
            activeSongPlayerID = song.id
            restart = true
        }
        let rel = playback.time - song.start
        if rel >= p.duration {
            if p.isPlaying { p.pause() }
            return
        }
        if restart || !p.isPlaying {
            p.currentTime = max(0, rel)
            p.volume = playAudioLocally ? 1 : 0
            p.play()
        }
    }

    func stopSongAudio() {
        for p in songPlayers.values where p.isPlaying { p.pause() }
        activeSongPlayerID = nil
    }

    // MARK: - Intermezzi

    func startIntermission(_ look: IntermissionLook, after song: SongBlock?) {
        if activeIntermission == look { return }
        intermissionFrom = playback.states
        intermissionStart = Date()
        activeIntermission = look
        if let song { lastSongID = song.id }
        stopSongAudio()
        log("Intermezzo \"\(look.name)\"\(song.map { " dopo \"\($0.name)\"" } ?? "")")
    }

    func clearIntermission() {
        activeIntermission = nil
        intermissionStart = nil
    }

    /// Sostituisce lo stato dei fari con il look dell'intermezzo (con dissolvenza).
    func applyIntermission(to states: [UUID: FixtureState]) -> [UUID: FixtureState] {
        guard let look = activeIntermission else { return states }
        let elapsed = Date().timeIntervalSince(intermissionStart ?? Date())
        let k = look.fade > 0 ? min(1, elapsed / look.fade) : 1
        var out = states
        for (id, target) in show.intermissionStates(look) {
            let from = intermissionFrom[id] ?? .off
            out[id] = from.lerp(to: target, k)
        }
        return out
    }

    // MARK: - Comandi da QLab

    /// `/haty/play "nome"`: avvia il brano o l'intermezzo con quel nome. Restituisce false se il nome
    /// non corrisponde a nessun brano (allora si cerca nella scaletta degli show).
    func handleSongCommand(_ name: String) -> Bool {
        let songs = show.songList
        guard !songs.isEmpty else { return false }
        let key = Show.matchKey(name)
        if let s = songs.first(where: { Show.matchKey($0.name) == key }) {
            playSong(s)
            return true
        }
        let withLook = songs.filter { Show.matchKey($0.intermission.name) == key }
        if !withLook.isEmpty {
            // L'intermezzo del brano appena suonato; altrimenti quello del brano prima del cursore.
            let now = playback.time
            let song = withLook.first(where: { $0.id == lastSongID })
                ?? withLook.last(where: { $0.start <= now })
                ?? withLook[0]
            pause()
            startIntermission(song.intermission, after: song)
            return true
        }
        if let s = show.song(named: name) {
            playSong(s)
            return true
        }
        log("Nessun brano o intermezzo chiamato \"\(name)\" sulla timeline")
        return false
    }

    func playSong(_ song: SongBlock) {
        lastSongID = song.id
        selectedSongID = song.id
        log("▶ Brano \"\(song.name)\"")
        play(from: song.start)
    }

    // MARK: - Clip: bordi e taglio

    func resizeClip(_ sel: SelectedClip, start: TimeInterval? = nil, end: TimeInterval? = nil) {
        guard let ti = show.tracks.firstIndex(where: { $0.id == sel.trackID }),
              let ci = show.tracks[ti].clips.firstIndex(where: { $0.id == sel.clipID }) else { return }
        var c = show.tracks[ti].clips[ci]
        let minLen = 0.05
        if let start {
            var s = max(0, snapToBeat ? snap(start) : start)
            s = min(s, c.end - minLen)
            c.duration = c.end - s
            c.start = s
        }
        if let end {
            var e = snapToBeat ? snap(end) : end
            e = max(e, c.start + minLen)
            c.duration = e - c.start
        }
        c.fadeIn = min(c.fadeIn, c.duration)
        c.fadeOut = min(c.fadeOut, c.duration)
        show.tracks[ti].clips[ci] = c
        markDirty()
    }

    /// Taglia in due, nel punto del cursore, il clip selezionato; se nessun clip è selezionato
    /// taglia tutti i clip sotto il cursore nella traccia selezionata (o in tutte).
    func splitAtPlayhead() {
        let t = playback.time
        var count = 0
        for ti in show.tracks.indices {
            if let sel = selectedClip, sel.trackID != show.tracks[ti].id { continue }
            if selectedClip == nil, let tid = selectedTrackID, tid != show.tracks[ti].id { continue }
            var clips: [Clip] = []
            for c in show.tracks[ti].clips {
                let target = selectedClip.map { $0.clipID == c.id } ?? true
                if target, let parts = splitClip(c, at: t) {
                    clips += [parts.0, parts.1]
                    count += 1
                } else {
                    clips.append(c)
                }
            }
            show.tracks[ti].clips = clips
        }
        if count == 0 {
            statusMessage = "Niente da tagliare: porta il cursore rosso sopra un clip"
        } else {
            statusMessage = count == 1 ? "Clip tagliato in due" : "\(count) clip tagliati"
            markDirty()
        }
    }
}
#endif

#if os(macOS)
import Foundation
import LightsCore
import LightsOSC

/// "Segui QLab": Lights Haty si collega a QLab e guarda quali cue stanno suonando.
/// Quando parte una cue con il nome di un brano, parte il brano; quando la cue finisce o viene
/// fermata, si accende l'intermezzo. Non servono Network Cue e funziona anche con il firewall attivo.
@MainActor
extension AppModel {
    func setFollowQLab(_ on: Bool) {
        followQLab = on
        saveSettings()
        if on { startFollowQLab() } else { stopFollowQLab() }
    }

    func startFollowQLab() {
        follower?.stop()
        followedCueID = nil
        followedSongID = nil
        let f = QLabFollower(host: qlabHost, port: 53000, passcode: qlabPasscode)
        f.onStatus = { [weak self] s in Task { @MainActor in self?.followStatusChanged(s) } }
        f.onRunningCues = { [weak self] cues in Task { @MainActor in self?.followRunningCues(cues) } }
        f.onElapsed = { [weak self] id, secs in Task { @MainActor in self?.followElapsed(id, secs) } }
        follower = f
        followStatus = "Collegamento a QLab…"
        followOK = false
        f.start()
        log("Segui QLab attivo: Lights Haty si collega a QLab (\(qlabHost):53000)")
    }

    func stopFollowQLab() {
        follower?.stop()
        follower = nil
        followedCueID = nil
        followedSongID = nil
        followCueName = ""
        followStatus = "Spento"
        followOK = false
        log("Segui QLab spento")
    }

    func restartFollowIfNeeded(_ changed: Bool) {
        guard changed, followQLab, follower != nil else { return }
        startFollowQLab()
    }

    private func followStatusChanged(_ s: QLabFollower.Status) {
        switch s {
        case .connecting:
            followStatus = "Collegamento a QLab…"
            followOK = false
        case .connected:
            followStatus = "Collegato a QLab: in attesa che parta una cue con il nome di un brano"
            followOK = true
            log("✓ Collegato a QLab: seguo le cue in esecuzione")
        case .denied:
            followStatus = "QLab rifiuta il collegamento: controlla il Passcode OSC qui sopra (deve essere uguale a quello di QLab → Settings → Network → OSC Access)"
            followOK = false
            log("✗ QLab rifiuta il collegamento: passcode mancante o sbagliato")
        case .disconnected(let why):
            followStatus = why
            followOK = false
            log("✗ \(why)")
        }
    }

    private func followRunningCues(_ cues: [QLabCue]) {
        guard followQLab else { return }
        let names = cues.map(\.displayName)
        let target = show.followTarget(runningCueNames: names, lastSongID: lastSongID)

        switch target {
        case .song(let song, let i):
            let cue = cues[i]
            followCueName = cue.displayName
            if cue.uniqueID != followedCueID || song.id != followedSongID {
                followedCueID = cue.uniqueID
                followedSongID = song.id
                log("← QLab: parte la cue \"\(cue.displayName)\" → brano \"\(song.name)\"")
                playSong(song)
                lastElapsedRequest = Date()
                follower?.requestElapsed(cue.uniqueID)
            } else if Date().timeIntervalSince(lastElapsedRequest) > 2 {
                lastElapsedRequest = Date()
                follower?.requestElapsed(cue.uniqueID)
            }
        case .intermission(let song, let i):
            let cue = cues[i]
            followCueName = cue.displayName
            if cue.uniqueID != followedCueID {
                followedCueID = cue.uniqueID
                followedSongID = nil
                log("← QLab: parte la cue \"\(cue.displayName)\" → intermezzo")
                pause()
                startIntermission(song.intermission, after: song)
            }
        case nil:
            followCueName = ""
            if followedCueID != nil {
                // La cue del brano è finita o è stata fermata in QLab: si passa all'intermezzo.
                let song = followedSongID.flatMap { show.song($0) }
                followedCueID = nil
                followedSongID = nil
                if let song {
                    log("← QLab: la cue del brano \"\(song.name)\" è finita → intermezzo")
                    pause()
                    startIntermission(song.intermission, after: song)
                }
            }
        }
    }

    /// Correzione fine: il tempo trascorso della cue in QLab diventa la posizione nel brano.
    private func followElapsed(_ cueID: String, _ secs: Double) {
        guard cueID == followedCueID, let id = followedSongID, let song = show.song(id),
              secs > 0, secs < song.duration, playback.isPlaying else { return }
        let target = song.start + secs
        if abs(playback.time - target) > 0.12 { seek(target) }
    }
}
#endif

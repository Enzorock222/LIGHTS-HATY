#if os(macOS)
import SwiftUI
import AppKit

@main
struct LightsHatyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup("Lights Haty") {
            ContentView()
                .environmentObject(model)
                .environmentObject(model.playback)
                .frame(minWidth: 1100, minHeight: 700)
                .preferredColorScheme(.dark)
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Nuovo show") { model.newShow() }.keyboardShortcut("n")
                Button("Apri show…") { model.openShowPanel() }.keyboardShortcut("o")
                Divider()
                Button("Importa audio…") { model.importAudioPanel() }.keyboardShortcut("i")
                Button("Importa scena MVR (fari e posizioni)…") { model.importMVRPanel() }
            }
            CommandGroup(replacing: .saveItem) {
                Button("Salva") { model.save() }.keyboardShortcut("s")
                Button("Salva con nome…") { model.saveAs() }.keyboardShortcut("s", modifiers: [.command, .shift])
                Divider()
                Button("Apri cartella dei backup") { model.openBackupFolder() }
            }
            CommandMenu("Riproduzione") {
                Button("Play / Pausa (barra spaziatrice)") { model.togglePlay() }
                Button("Stop") { model.stop() }.keyboardShortcut(".", modifiers: .command)
                Button("Prossimo marcatore (GO)") { model.goNextCue() }.keyboardShortcut(.return, modifiers: .command)
                Divider()
                Button("Blackout") { model.blackout.toggle() }.keyboardShortcut("b", modifiers: [.command, .shift])
                Divider()
                Button("Cue list: GO") { if let l = model.selectedCueList { model.cueGo(l) } }
                Button("Cue list: Back") { if let l = model.selectedCueList { model.cueBack(l) } }
                Button("Rilascia tutte le cue list") { model.releaseAllCues() }
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

#else

/// Su piattaforme diverse da macOS si compila solo il motore (per i test su Linux/CI).
@main
enum LightsHatyCLI {
    static func main() {
        print("Lights Haty: l'interfaccia grafica è disponibile solo su macOS.")
    }
}

#endif

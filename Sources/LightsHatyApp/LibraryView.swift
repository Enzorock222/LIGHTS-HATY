#if os(macOS)
import SwiftUI
import AppKit
import LightsCore
import UniformTypeIdentifiers

struct LibraryView: View {
    @EnvironmentObject var model: AppModel
    @State private var search = ""
    @State private var selectedID: String?
    @State private var showOFL = false

    var body: some View {
        let _ = model.libraryVersion
        let profiles = model.library.search(search)
        HSplitView {
            VStack(spacing: 0) {
                HStack {
                    TextField("Cerca…", text: $search)
                    Button { showOFL = true } label: { Label("Open Fixture Library", systemImage: "icloud.and.arrow.down") }
                    Button { importFile() } label: { Label("Importa GDTF / file", systemImage: "doc.badge.plus") }
                        .help("Importa profili GDTF (.gdtf, da gdtf-share.com o dal sito del produttore), Open Fixture Library (.json) o Lights Haty")
                }
                .padding(8)
                List(profiles, selection: $selectedID) { p in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(p.displayName)
                            Text(p.category.displayName).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(p.source == "builtin" ? "integrato" : p.source.uppercased())
                            .font(.caption2).padding(.horizontal, 5).padding(.vertical, 2)
                            .background(Capsule().fill(p.source == "builtin" ? Color.gray.opacity(0.3) : Color.blue.opacity(0.35)))
                    }
                    .tag(p.id)
                }
                Text("\(profiles.count) profili · i profili generici coprono le tipologie comuni; per i modelli specifici importa dalla Open Fixture Library (migliaia di fari, gratis) o i file GDTF ufficiali dei produttori (gdtf-share.com).")
                    .font(.caption).foregroundStyle(.secondary).padding(8)
            }
            .frame(minWidth: 360)

            Group {
                if let id = selectedID, let p = model.library.profile(id: id) {
                    ProfileDetail(profile: p)
                } else {
                    Text("Seleziona un profilo").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(minWidth: 380)
        }
        .sheet(isPresented: $showOFL) { OFLBrowser() }
    }

    private func importFile() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.json, UTType(filenameExtension: "gdtf") ?? .zip]
        p.allowsMultipleSelection = true
        guard p.runModal() == .OK else { return }
        var errors: [String] = []
        for url in p.urls {
            if url.pathExtension.lowercased() == "gdtf" {
                do {
                    let prof = try GDTFImporter.importFile(data: Data(contentsOf: url))
                    model.library.add(prof)
                    selectedID = prof.id
                } catch {
                    errors.append("\(url.lastPathComponent): \(error.localizedDescription)")
                }
                continue
            }
            // Nel repository OFL i file stanno in fixtures/<produttore>/<modello>.json
            let manKey = url.deletingLastPathComponent().lastPathComponent
            do {
                let data = try Data(contentsOf: url)
                if let native = try? JSONDecoder().decode(FixtureProfile.self, from: data) {
                    model.library.add(native)
                } else {
                    let prof = try OFLImporter.importFixture(data: data, manufacturerKey: manKey,
                                                             fixtureKey: url.deletingPathExtension().lastPathComponent)
                    model.library.add(prof)
                    selectedID = prof.id
                }
            } catch {
                errors.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        model.persistLibrary()
        if !errors.isEmpty { model.alert("Alcuni file non sono stati importati", errors.joined(separator: "\n")) }
    }
}

struct ProfileDetail: View {
    @EnvironmentObject var model: AppModel
    let profile: FixtureProfile
    @State private var modeName = ""

    var body: some View {
        let mode = profile.mode(named: modeName) ?? profile.modes[0]
        VStack(alignment: .leading, spacing: 8) {
            Text(profile.displayName).font(.title3.bold())
            Text("\(profile.category.displayName) · ID \(profile.id)").font(.caption).foregroundStyle(.secondary)
            Picker("Modo", selection: $modeName) {
                ForEach(profile.modes) { m in Text("\(m.name) (\(m.footprint) ch)").tag(m.name) }
            }
            Text(mode.capabilities.summary).foregroundStyle(.secondary)
            Table(Array(mode.channels.enumerated()).map { ChannelRow(index: $0.offset + 1, def: $0.element) }) {
                TableColumn("#") { r in Text("\(r.index)").monospacedDigit() }.width(30)
                TableColumn("Nome") { r in Text(r.def.name) }
                TableColumn("Funzione") { r in Text(r.def.kind.displayName) }
                TableColumn("Default") { r in Text("\(r.def.defaultValue)").monospacedDigit() }.width(60)
            }
            HStack {
                Spacer()
                if profile.source != "builtin" {
                    Button(role: .destructive) {
                        model.library.remove(id: profile.id)
                        try? FileManager.default.removeItem(at: AppModel.fixturesDirectory
                            .appendingPathComponent(profile.id.replacingOccurrences(of: "/", with: "_") + ".json"))
                        model.persistLibrary()
                    } label: { Label("Rimuovi dalla libreria", systemImage: "trash") }
                }
            }
        }
        .padding(12)
        .onAppear { modeName = profile.modes.first?.name ?? "" }
        .onChange(of: profile.id) { _ in modeName = profile.modes.first?.name ?? "" }
    }
}

struct OFLManufacturer: Identifiable, Hashable {
    var key: String
    var name: String
    var id: String { key }
}

struct ChannelRow: Identifiable {
    var index: Int
    var def: ChannelDefinition
    var id: Int { index }
}

/// Browser della Open Fixture Library: produttori → modelli → download e importazione.
struct OFLBrowser: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var manufacturers: [OFLManufacturer] = []
    @State private var manKey: String?
    @State private var fixtures: [String] = []
    @State private var fixtureKey: String?
    @State private var manSearch = ""
    @State private var loading = false
    @State private var message = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Open Fixture Library").font(.title3.bold())
            Text("Database aperto e gratuito con migliaia di fari (open-fixture-library.org). Scegli produttore e modello: il profilo viene scaricato e aggiunto alla libreria.")
                .font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .top) {
                VStack {
                    TextField("Cerca produttore…", text: $manSearch)
                    List(filteredManufacturers, selection: $manKey) { m in Text(m.name).tag(m.key) }
                }
                List(fixtures, id: \.self, selection: $fixtureKey) { f in Text(f).tag(f) }
            }
            HStack {
                if loading { ProgressView().controlSize(.small) }
                Text(message).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Chiudi") { dismiss() }
                Button("Scarica e importa") { Task { await download() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(manKey == nil || fixtureKey == nil || loading)
            }
        }
        .padding(16)
        .frame(width: 720, height: 560)
        .task { await loadManufacturers() }
        .onChange(of: manKey) { key in
            fixtureKey = nil
            fixtures = []
            if let key { Task { await loadFixtures(key) } }
        }
    }

    private var filteredManufacturers: [OFLManufacturer] {
        manSearch.isEmpty ? manufacturers : manufacturers.filter { $0.name.localizedCaseInsensitiveContains(manSearch) }
    }

    private func fetch(_ url: URL) async throws -> Data {
        var req = URLRequest(url: url)
        req.setValue("LightsHaty", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let h = resp as? HTTPURLResponse, h.statusCode != 200 {
            throw NSError(domain: "OFL", code: h.statusCode, userInfo: [NSLocalizedDescriptionKey: "Errore HTTP \(h.statusCode)"])
        }
        return data
    }

    private func loadManufacturers() async {
        loading = true; defer { loading = false }
        do {
            let data = try await fetch(URL(string: "\(OFLImporter.rawBaseURL)/manufacturers.json")!)
            manufacturers = OFLImporter.parseManufacturers(data).map { OFLManufacturer(key: $0.key, name: $0.value) }.sorted { $0.name.lowercased() < $1.name.lowercased() }
            message = "\(manufacturers.count) produttori"
        } catch {
            message = "Connessione non riuscita: \(error.localizedDescription). Puoi anche scaricare i file JSON e usare \"Importa file\"."
        }
    }

    private func loadFixtures(_ key: String) async {
        loading = true; defer { loading = false }
        do {
            let data = try await fetch(URL(string: "\(OFLImporter.apiBaseURL)/\(key)")!)
            let items = (try JSONSerialization.jsonObject(with: data) as? [[String: Any]]) ?? []
            fixtures = items.compactMap { $0["name"] as? String }.filter { $0.hasSuffix(".json") }.map { String($0.dropLast(5)) }.sorted()
            message = "\(fixtures.count) modelli"
        } catch {
            message = "Elenco non disponibile: \(error.localizedDescription)"
        }
    }

    private func download() async {
        guard let manKey, let fixtureKey, let url = OFLImporter.fixtureURL(manufacturerKey: manKey, fixtureKey: fixtureKey) else { return }
        loading = true; defer { loading = false }
        do {
            let data = try await fetch(url)
            let name = manufacturers.first { $0.key == manKey }?.name
            let p = try OFLImporter.importFixture(data: data, manufacturerKey: manKey, manufacturerName: name, fixtureKey: fixtureKey)
            model.library.add(p)
            model.persistLibrary()
            message = "Importato: \(p.displayName) (\(p.modes.count) modi)"
        } catch {
            message = "Importazione non riuscita: \(error.localizedDescription)"
        }
    }
}
#endif

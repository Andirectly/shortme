import AVFoundation
import Speech
import SwiftUI

struct SettingsView: View {
    @Environment(ProjectStore.self) private var store
    @State private var sizes: [(name: LocalizedStringKey, bytes: Int64)] = []
    @State private var speech: [String: AppleSpeech.Support] = [:]
    @State private var confirm = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Mehr").font(.largeTitle.weight(.bold)).tracking(-0.6).accessibilityAddTraits(.isHeader)
                section("Speicher") {
                    ForEach(Array(sizes.enumerated()), id: \.offset) { _, s in row(s.name, ByteCountFormatter.string(fromByteCount: s.bytes, countStyle: .file)) }
                    Button("Exporte und Zwischendateien löschen", role: .destructive) { confirm = true }.buttonStyle(.soft).padding(.top, 6)
                }
                section("Spracherkennung") {
                    row("Deutsch", state("de"))
                    row("Englisch", state("en"))
                    Text("Die Modelle gehören zu iOS und vergrößern Shortme nicht. Dein Ton verlässt das Gerät nie.").font(.footnote).foregroundStyle(Theme.ink2)
                }
                section("Gerät") {
                    row("System", "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)")
                    row("Arbeitsspeicher", ByteCountFormatter.string(fromByteCount: Int64(ProcessInfo.processInfo.physicalMemory), countStyle: .memory))
                    row("Temperatur", thermal)
                    row("Version", Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "–")
                }
                Text("Bedienelemente angelehnt an Bencho (MIT, © 2026 Lorenzo Cabra). Schriften: Anton, Inter, Montserrat, Poppins (SIL Open Font License).").font(.caption).foregroundStyle(Theme.ink3)
            }
            .padding(Theme.gutter)
        }
        .foregroundStyle(Theme.ink).background(Theme.bg)
        .task { await refresh() }
        .confirmationDialog("Exporte und Zwischendateien löschen?", isPresented: $confirm) {
            Button("Löschen", role: .destructive) {
                try? FileManager.default.removeItem(at: Paths.exports)
                for u in (try? FileManager.default.contentsOfDirectory(at: .temporaryDirectory, includingPropertiesForKeys: nil)) ?? [] { try? FileManager.default.removeItem(at: u) }
                Task { await refresh() }
            }
        } message: { Text("Projekte bleiben erhalten. In Fotos gesicherte Videos auch.") }
    }

    private func refresh() async {
        for l in ["de", "en"] { speech[l] = await AppleSpeech.support(l) }
        let v = await Task.detached { (Paths.size(Paths.root), Paths.size(Paths.exports), Paths.size(.temporaryDirectory), Paths.freeBytes) }.value
        sizes = [("Projekte", v.0), ("Exporte", v.1), ("Zwischendateien", v.2), ("Frei auf dem Gerät", v.3)]
    }

    private func state(_ l: String) -> String {
        switch speech[l] {
        case .installed: String(localized: "Bereit, offline")
        case .downloadable: String(localized: "Wird beim ersten Mal geladen")
        case .unavailable: String(localized: "Nicht verfügbar")
        case nil: "…"
        }
    }
    private var thermal: String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: String(localized: "Normal")
        case .fair: String(localized: "Leicht erhöht")
        case .serious: String(localized: "Hoch (Temperatur)")
        case .critical: String(localized: "Kritisch")
        @unknown default: "–"
        }
    }
    private func section(_ t: LocalizedStringKey, @ViewBuilder _ c: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) { Text(t).font(.headline).padding(.bottom, 2); c() }.foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading).tile(18)
    }
    private func row(_ l: LocalizedStringKey, _ v: String) -> some View {
        HStack { Text(l).foregroundStyle(Theme.ink2); Spacer(); Text(v).font(.subheadline.monospacedDigit().weight(.medium)) }.font(.subheadline).frame(minHeight: 28).accessibilityElement(children: .combine)
    }
}

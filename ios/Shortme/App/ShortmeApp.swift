import CoreText
import SwiftUI

@main
struct ShortmeApp: App {
    @State private var store = ProjectStore()

    init() { _ = Fonts.register }

    var body: some Scene {
        WindowGroup { RootView().environment(store).tint(Theme.ink) }
    }
}

enum Fonts {
    /// Einmalig, auch für Tests aufrufbar.
    static let register: Void = {
        let urls = Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? []
        CTFontManagerRegisterFontURLs(urls as CFArray, .process, true, nil)
    }()
}

enum Route: Hashable { case project(UUID), editor(UUID, UUID) }

/// Gewählter Reiter und Navigationspfad der Projekte; der Start-Reiter springt hierüber direkt in ein Projekt.
@MainActor @Observable
final class Nav {
    enum Tab: Hashable { case start, projects, templates, more }
    var tab = Tab.start
    var path: [Route] = []
    func open(_ id: UUID) { path = [.project(id)]; tab = .projects }
}

struct RootView: View {
    @Environment(ProjectStore.self) private var store
    @State private var nav = Nav()
    @State private var templates = TemplateStore()

    var body: some View {
        TabView(selection: $nav.tab) {
            Tab("Start", systemImage: "house", value: Nav.Tab.start) { StartView() }
            Tab("Projekte", systemImage: "folder", value: Nav.Tab.projects) {
                NavigationStack(path: $nav.path) {
                    ProjectsView().navigationDestination(for: Route.self) { r in
                        switch r {
                        case .project(let id): ProjectView(id: id)
                        case .editor(let p, let c): EditorScreen(projectID: p, clipID: c)
                        }
                    }
                }
            }
            Tab("Vorlagen", systemImage: "square.3.layers.3d", value: Nav.Tab.templates) { TemplatesView() }
            Tab("Mehr", systemImage: "ellipsis", value: Nav.Tab.more) { SettingsView() }
        }
        .environment(nav).environment(templates).preferredColorScheme(.dark)
        #if DEBUG
        .task { await DebugSeed.run(store) }
        #endif
    }
}

#if DEBUG
/// Nur für automatische Tests: importiert ein echtes Video über den normalen Importweg. Wortliste = Ausgabe der echten Erkennung auf dem Mac,
/// weil der Simulator keine Spracherkennung hat.
enum DebugSeed {
    @MainActor static func run(_ store: ProjectStore) async {
        let env = ProcessInfo.processInfo.environment
        guard let v = env["SHORTME_IMPORT"], store.projects.isEmpty else { return }
        guard let id = try? await store.importVideo(from: URL(filePath: v), title: env["SHORTME_TITLE"], move: false), let p = store.project(id) else { return print("Testimport fehlgeschlagen") }
        guard let w = env["SHORTME_WORDS"], let d = try? Data(contentsOf: URL(filePath: w)), let words = try? JSONDecoder().decode([Word].self, from: d) else { return }
        let levels = try? await AudioExtractor.extract(Paths.media(p), to: URL.temporaryDirectory.appending(path: "seed.caf")) { _ in }
        try? levels?.save(Paths.levels(id))
        store.update(id) { $0.words = words; $0.transcribed = true; $0.clips = CandidateFinder.clips(words: words, levels: levels?.rms ?? [], hop: AudioLevels.hop, duration: $0.media.duration, style: TemplateStore.defaultStyle) }
    }
}
#endif

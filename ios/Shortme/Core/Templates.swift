import Foundation
import Observation

/// Untertitel-Vorlagen: eingebaute und eigene, dazu der Standard für neue Clips.
@MainActor @Observable
final class TemplateStore {
    private(set) var own: [CaptionStyle]
    private(set) var defaultID: String

    init() {
        own = Self.load()
        defaultID = UserDefaults.standard.string(forKey: "defaultStyle") ?? CaptionStyle.presets[0].id
    }

    var all: [CaptionStyle] { own + CaptionStyle.presets }

    nonisolated private static func load() -> [CaptionStyle] {
        UserDefaults.standard.data(forKey: "styles").flatMap { try? JSONDecoder().decode([CaptionStyle].self, from: $0) } ?? []
    }

    /// Stil für neu angelegte Clips.
    nonisolated static var defaultStyle: CaptionStyle {
        let id = UserDefaults.standard.string(forKey: "defaultStyle")
        return (load() + CaptionStyle.presets).first { $0.id == id } ?? CaptionStyle.presets[0]
    }

    func setDefault(_ s: CaptionStyle) { defaultID = s.id; UserDefaults.standard.set(s.id, forKey: "defaultStyle") }

    @discardableResult
    func save(_ s: CaptionStyle, name: String) -> CaptionStyle {
        var n = s
        n.id = UUID().uuidString
        n.name = name
        own.insert(n, at: 0)
        persist()
        return n
    }

    func delete(_ id: String) {
        own.removeAll { $0.id == id }
        if defaultID == id { setDefault(CaptionStyle.presets[0]) }
        persist()
    }

    private func persist() { UserDefaults.standard.set(try? JSONEncoder().encode(own), forKey: "styles") }
}

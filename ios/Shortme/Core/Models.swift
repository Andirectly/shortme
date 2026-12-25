import Foundation

/// Halboffene Zeitspanne in Sekunden der Quelle.
struct TimeSpan: Codable, Hashable, Sendable {
    var start: Double
    var end: Double
    var duration: Double { end - start }
    func contains(_ t: Double) -> Bool { t >= start && t < end }
    func overlap(_ o: TimeSpan) -> Double { max(0, min(end, o.end) - max(start, o.start)) }
}

struct Word: Codable, Identifiable, Hashable, Sendable {
    var id: Int
    var text: String
    var start: Double
    var end: Double
    var confidence: Double?
}

struct MediaInfo: Codable, Hashable, Sendable {
    /// Dateiname im Projektordner, nie ein absoluter Pfad (der App-Container wechselt bei Updates).
    var fileName: String
    var duration: Double
    /// Bildgröße nach Anwendung der Rotation.
    var width: Double
    var height: Double
    var fps: Double
    var hasAudio: Bool
}

enum OutputAspect: String, Codable, CaseIterable, Sendable {
    case vertical = "9:16", portrait = "4:5", square = "1:1", wide = "16:9"
    var size: CGSize {
        switch self {
        case .vertical: CGSize(width: 1080, height: 1920)
        case .portrait: CGSize(width: 1080, height: 1350)
        case .square: CGSize(width: 1080, height: 1080)
        case .wide: CGSize(width: 1920, height: 1080)
        }
    }
}

enum CropMode: String, Codable, CaseIterable, Sendable { case auto, manual, fit }

/// Handkorrektur im Automatik-Modus: gilt für eine Einstellung (Bereich zwischen zwei Kameraschnitten).
struct CropOverride: Codable, Hashable, Sendable {
    var span: TimeSpan
    var x: Double
}

struct CropSettings: Codable, Hashable, Sendable {
    var aspect: OutputAspect = .vertical
    var mode: CropMode = .auto
    /// Mittelpunkt des Ausschnitts, 0…1, Ursprung oben links.
    var x = 0.5
    var y = 0.5
    var zoom = 1.0
    var overrides: [CropOverride] = []
    /// Jedes zweite Stück leicht vergrößern, damit Sprungschnitte gewollt wirken.
    var punchIn = false
}

struct MusicTrack: Codable, Hashable, Sendable {
    var fileName: String
    var title: String
    var volume = 0.35
    var ducking = true
}

struct AudioSettings: Codable, Hashable, Sendable {
    var normalize = true
    var voiceVolume = 1.0
    var music: MusicTrack?
}

struct CaptionSettings: Codable, Hashable, Sendable {
    var enabled = true
    var style = CaptionStyle.presets[0]
}

/// Vollständiger Bearbeitungsstand eines Clips. Reiner Wert: Rückgängig = alten Wert wieder einsetzen.
struct ClipEdit: Codable, Hashable, Sendable {
    /// Quellstücke in Wiedergabereihenfolge.
    var segments: [TimeSpan]
    var crop = CropSettings()
    var captions = CaptionSettings()
    var audio = AudioSettings()
}

enum ReviewStatus: String, Codable, Sendable { case open, approved, rejected }

struct Clip: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var title: String
    /// 0…100, nur aus nachvollziehbaren Regeln (`CandidateFinder`), keine Viralitätsprognose. nil = von Hand angelegt.
    var score: Int?
    var reasons: [String] = []
    var edit: ClipEdit
    var review = ReviewStatus.open
}

struct FaceBox: Codable, Hashable, Sendable {
    /// Normiert, Ursprung oben links, im aufrechten Bild.
    var x: Double, y: Double, width: Double, height: Double
    var midX: Double { x + width / 2 }
    var midY: Double { y + height / 2 }
    var area: Double { width * height }
}

struct FaceSample: Codable, Hashable, Sendable {
    var time: Double
    var faces: [FaceBox]
}

/// Bildanalyse, nur für tatsächlich untersuchte Bereiche (`covered`).
struct VisualAnalysis: Codable, Hashable, Sendable {
    static let currentVersion = 1
    var version = currentVersion
    var covered: [TimeSpan] = []
    var shotCuts: [Double] = []
    var samples: [FaceSample] = []
}

struct Project: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var title: String
    var createdAt = Date()
    var updatedAt = Date()
    var media: MediaInfo
    var language = "de"
    var words: [Word] = []
    var transcribed = false
    var clips: [Clip] = []
    var visual = VisualAnalysis()
}

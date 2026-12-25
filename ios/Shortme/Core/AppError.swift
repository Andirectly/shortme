import Foundation

enum AppError: LocalizedError, Equatable {
    case noVideoTrack, unreadable, lowStorage(needed: Int64), speechUnavailable, speechLanguage(String), noAudio, exportFailed(String)

    var errorDescription: String? {
        switch self {
        case .noVideoTrack: String(localized: "Diese Datei enthält kein Video.")
        case .unreadable: String(localized: "Diese Datei kann nicht abgespielt werden. Das Format wird nicht unterstützt oder die Datei ist beschädigt.")
        case .lowStorage(let n): String(localized: "Zu wenig freier Speicher. Benötigt werden etwa \(ByteCountFormatter.string(fromByteCount: n, countStyle: .file)).")
        case .speechUnavailable: String(localized: "Die lokale Spracherkennung ist auf diesem Gerät nicht verfügbar. Schneiden, Ausschnitt und Export funktionieren weiterhin.")
        case .speechLanguage(let l): String(localized: "Für die Sprache „\(l)“ gibt es auf diesem Gerät kein Sprachmodell.")
        case .noAudio: String(localized: "Dieses Video hat keine Tonspur.")
        case .exportFailed(let m): String(localized: "Export fehlgeschlagen: \(m)")
        }
    }
}

import Foundation
import UniformTypeIdentifiers

/// Direkte Video-Links (https) laden. YouTube und Twitch geben keine Videodatei heraus; das kann nur die Desktop-App mit yt-dlp.
enum LinkDownload {
    enum Failure: LocalizedError, Equatable {
        case invalid, platform, notVideo, http(Int)
        var errorDescription: String? {
            switch self {
            case .invalid: String(localized: "Das ist kein gültiger https-Link.")
            case .platform: String(localized: "YouTube und Twitch lassen sich auf dem iPhone nicht direkt laden. Lade das Video mit Shortme am Rechner und öffne es hier über „Dateien“ oder AirDrop.")
            case .notVideo: String(localized: "Unter diesem Link liegt keine Videodatei.")
            case .http(let c): String(localized: "Der Server hat den Download abgelehnt (\(c)).")
            }
        }
    }

    static func validate(_ text: String) throws -> URL {
        guard let u = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)), u.scheme?.lowercased() == "https", let h = u.host()?.lowercased(), h.contains(".") else { throw Failure.invalid }
        if ["youtube.com", "youtu.be", "twitch.tv"].contains(where: { h == $0 || h.hasSuffix("." + $0) }) { throw Failure.platform }
        return u
    }

    static func load(_ text: String) async throws -> URL {
        let url = try validate(text)
        let (tmp, r) = try await URLSession.shared.download(from: url)
        defer { try? FileManager.default.removeItem(at: tmp) }
        if let h = r as? HTTPURLResponse, !(200..<300).contains(h.statusCode) { throw Failure.http(h.statusCode) }
        let type = r.mimeType.flatMap { UTType(mimeType: $0) }
        let ext = type?.conforms(to: .movie) == true ? type?.preferredFilenameExtension : UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) == true ? url.pathExtension : nil
        guard let ext else { throw Failure.notVideo }
        let name = (r.suggestedFilename.map { ($0 as NSString).deletingPathExtension } ?? "Video").replacingOccurrences(of: "/", with: "-")
        let dir = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let out = dir.appending(path: "\(name).\(ext)")
        try FileManager.default.moveItem(at: tmp, to: out)
        return out
    }
}

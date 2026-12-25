import AVFoundation
import Foundation
import Observation
import UniformTypeIdentifiers

enum Paths {
    static let root = URL.applicationSupportDirectory.appending(path: "Projects", directoryHint: .isDirectory)
    static func project(_ id: UUID) -> URL { root.appending(path: id.uuidString, directoryHint: .isDirectory) }
    static func media(_ p: Project) -> URL { project(p.id).appending(path: p.media.fileName) }
    static func levels(_ id: UUID) -> URL { project(id).appending(path: "levels.bin") }
    static func thumb(_ id: UUID) -> URL { project(id).appending(path: "thumb.jpg") }
    static let exports = URL.documentsDirectory.appending(path: "Exports", directoryHint: .isDirectory)

    static func size(_ url: URL) -> Int64 {
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .isRegularFileKey]
        if let v = try? url.resourceValues(forKeys: Set(keys)), v.isRegularFile == true { return Int64(v.totalFileAllocatedSize ?? 0) }
        let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys)
        return (e?.allObjects as? [URL] ?? []).reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: Set(keys)).totalFileAllocatedSize) ?? 0) }
    }

    static var freeBytes: Int64 {
        (try? URL.homeDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage).flatMap { $0 } ?? .max
    }

    static func requireFree(_ bytes: Int64) throws {
        // Im Simulator meldet die API 0; dort nicht blockieren
        let free = freeBytes
        if free > 0, free < bytes + 200_000_000 { throw AppError.lowStorage(needed: bytes) }
    }
}

/// Projekte als JSON je Ordner. Schreiben ist atomar; eine unlesbare Datei wird ausgelassen, nie überschrieben.
@MainActor @Observable
final class ProjectStore {
    private(set) var projects: [Project] = []
    /// Ordner, deren project.json nicht gelesen werden konnte (z. B. aus einer neueren App-Version).
    private(set) var unreadable = 0

    init() { load() }

    func load() {
        try? FileManager.default.createDirectory(at: Paths.root, withIntermediateDirectories: true)
        let dirs = (try? FileManager.default.contentsOfDirectory(at: Paths.root, includingPropertiesForKeys: nil)) ?? []
        var bad = 0
        projects = dirs.compactMap { d in
            guard let data = try? Data(contentsOf: d.appending(path: "project.json")) else { return nil }
            guard let p = try? JSONDecoder().decode(Project.self, from: data) else { bad += 1; return nil }
            return p
        }.sorted { $0.updatedAt > $1.updatedAt }
        unreadable = bad
    }

    func project(_ id: UUID) -> Project? { projects.first { $0.id == id } }

    func update(_ id: UUID, _ change: (inout Project) -> Void) {
        guard let i = projects.firstIndex(where: { $0.id == id }) else { return }
        var p = projects[i]
        change(&p)
        guard p != projects[i] else { return }
        p.updatedAt = .now
        projects[i] = p
        save(p)
    }

    private func save(_ p: Project) {
        do { try JSONEncoder().encode(p).write(to: Paths.project(p.id).appending(path: "project.json"), options: .atomic) } catch { print("Projekt speichern fehlgeschlagen:", error) }
    }

    func delete(_ id: UUID) {
        projects.removeAll { $0.id == id }
        try? FileManager.default.removeItem(at: Paths.project(id))
    }

    /// Video übernehmen. `move`: Datei liegt schon in unserem temporären Ordner und muss nicht kopiert werden.
    func importVideo(from url: URL, title: String? = nil, move: Bool) async throws -> UUID {
        var p = Project(title: title ?? url.deletingPathExtension().lastPathComponent, media: try await MediaProbe.info(url))
        let dir = Paths.project(p.id)
        do {
            if !move { try Paths.requireFree(Paths.size(url)) }
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            p.media.fileName = "source." + (url.pathExtension.isEmpty ? "mov" : url.pathExtension.lowercased())
            let dest = Paths.media(p)
            let useMove = move
            try await Task.detached { useMove ? try FileManager.default.moveItem(at: url, to: dest) : try FileManager.default.copyItem(at: url, to: dest) }.value
            if let jpg = await MediaProbe.poster(dest, at: min(1, p.media.duration / 3)) { try? jpg.write(to: Paths.thumb(p.id)) }
        } catch {
            try? FileManager.default.removeItem(at: dir)
            throw error
        }
        p.language = Locale.current.language.languageCode?.identifier == "de" ? "de" : "en"
        projects.insert(p, at: 0)
        save(p)
        return p.id
    }

    /// Musikdatei in den Projektordner kopieren.
    func importMusic(_ url: URL, into id: UUID) throws -> MusicTrack {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        try Paths.requireFree(Paths.size(url))
        let name = "music-\(UUID().uuidString.prefix(8)).\(url.pathExtension.lowercased())"
        try FileManager.default.copyItem(at: url, to: Paths.project(id).appending(path: name))
        return MusicTrack(fileName: name, title: url.deletingPathExtension().lastPathComponent)
    }
}

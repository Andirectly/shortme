import CoreTransferable
import PhotosUI
import SwiftUI

/// Video aus der Mediathek: in unseren temporären Ordner kopieren, der Import verschiebt es von dort.
struct PickedVideo: Transferable {
    var url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { f in
            let to = URL.temporaryDirectory.appending(path: "\(UUID().uuidString)-\(f.file.lastPathComponent)")
            try FileManager.default.copyItem(at: f.file, to: to)
            return PickedVideo(url: to)
        }
    }
}

struct ProjectsView: View {
    @Environment(ProjectStore.self) private var store
    @Binding var path: [Route]
    @State private var picked: PhotosPickerItem?
    @State private var showPhotos = false
    @State private var showFiles = false
    @State private var importing = false
    @State private var error: String?
    @State private var deleting: Project?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(alignment: .top) {
                    DuoTitle(light: "Lange Videos.", bold: "Kurze Clips.")
                    Spacer()
                    CircleButton(symbol: "gearshape", label: "Einstellungen") { path.append(.settings) }
                }
                importTile
                if let error { Label(error, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(Theme.danger) }
                if store.unreadable > 0 { Text("\(store.unreadable) Projekte konnten nicht gelesen werden. Die Dateien sind unverändert erhalten.").font(.footnote).foregroundStyle(Theme.danger) }
                if !store.projects.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 158), spacing: 12)], spacing: 12) {
                        ForEach(store.projects) { p in
                            Button { path.append(.project(p.id)) } label: { ProjectCard(project: p) }
                                .buttonStyle(PressStyle())
                                .contextMenu { Button("Projekt löschen", systemImage: "trash", role: .destructive) { deleting = p } }
                                .accessibilityIdentifier("project-card")
                        }
                    }
                }
            }
            .padding(Theme.gutter)
        }
        .background(Theme.bg).toolbar(.hidden, for: .navigationBar)
        .photosPicker(isPresented: $showPhotos, selection: $picked, matching: .videos, preferredItemEncoding: .current)
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.movie]) { r in
            guard case .success(let url) = r else { return }
            run {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                return try await store.importVideo(from: url, move: false)
            }
        }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            picked = nil
            run {
                guard let v = try await item.loadTransferable(type: PickedVideo.self) else { throw AppError.unreadable }
                defer { try? FileManager.default.removeItem(at: v.url) }
                return try await store.importVideo(from: v.url, title: String(localized: "Video vom \(Date.now.formatted(date: .abbreviated, time: .shortened))"), move: true)
            }
        }
        .confirmationDialog("Projekt löschen?", isPresented: .init(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { p in
            Button("„\(p.title)“ löschen", role: .destructive) { store.delete(p.id) }
        } message: { _ in Text("Video-Kopie, Transkript und Clips werden entfernt. Fertige Exporte und dein Original bleiben erhalten.") }
    }

    private var importTile: some View {
        VStack(spacing: 16) {
            Image(systemName: "plus").font(.title2.weight(.semibold)).frame(width: 60, height: 60).background(Theme.card, in: .circle)
                .opacity(importing ? 0 : 1).overlay { if importing { ProgressView() } }
            Text(importing ? "Video wird übernommen …" : "Neues Video").font(.headline)
            HStack(spacing: 8) {
                Button { showPhotos = true } label: { Label("Fotos", systemImage: "photo.on.rectangle") }.buttonStyle(.ink)
                Button { showFiles = true } label: { Label("Dateien", systemImage: "folder") }.buttonStyle(PillOnTile())
            }
            .disabled(importing)
        }
        .foregroundStyle(Theme.ink).frame(maxWidth: .infinity).padding(.vertical, 12).tile()
    }

    private func run(_ work: @escaping @MainActor () async throws -> UUID) {
        importing = true; error = nil
        Task {
            do { path.append(.project(try await work())) } catch { self.error = error.localizedDescription }
            importing = false
        }
    }
}

struct PillOnTile: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, 14).frame(minHeight: 44).foregroundStyle(Theme.ink).background(Theme.card, in: .capsule).scaleEffect(c.isPressed ? 0.96 : 1)
    }
}

struct ProjectCard: View {
    var project: Project
    private var image: UIImage? { UIImage(contentsOfFile: Paths.thumb(project.id).path) }
    var body: some View {
        let img = image
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.aspectRatio(1, contentMode: .fit)
                .overlay { if let img { Image(uiImage: img).resizable().scaledToFill() } else { Theme.sunken } }.clipped()
                .overlay(alignment: .topTrailing) {
                    Text(clock(project.media.duration)).font(.caption2.monospacedDigit().weight(.semibold)).padding(.horizontal, 8).padding(.vertical, 4).background(.black.opacity(0.6), in: .capsule).foregroundStyle(.white).padding(8)
                }
            VStack(alignment: .leading, spacing: 3) {
                Text(project.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(project.clips.isEmpty ? "Noch keine Clips" : project.clips.count == 1 ? "1 Clip" : "\(project.clips.count) Clips").font(.caption).foregroundStyle(Theme.ink2)
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            // Fußzeile leicht in der Bildfarbe
            .background { if let img { Image(uiImage: img).resizable().scaledToFill().blur(radius: 30).opacity(0.14) } }.clipped()
        }
        .foregroundStyle(Theme.ink).background(Theme.tile).clipShape(.rect(cornerRadius: Theme.tileRadius))
        .accessibilityElement(children: .combine)
    }
}

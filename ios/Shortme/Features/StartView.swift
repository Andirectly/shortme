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

struct StartView: View {
    @Environment(ProjectStore.self) private var store
    @Environment(Nav.self) private var nav
    @State private var picked: PhotosPickerItem?
    @State private var choosing = false
    @State private var showPhotos = false
    @State private var showFiles = false
    @State private var link = ""
    @State private var task: Task<Void, Never>?
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 12) {
                    Logo().fill(Theme.ink).frame(width: 28, height: 27)
                    Text(verbatim: "Shortme").font(.title3.weight(.semibold))
                }
                .accessibilityElement(children: .combine)
                Text("Neues Video").font(.largeTitle.weight(.bold)).tracking(-0.6).accessibilityAddTraits(.isHeader)
                importCard
                if let error { Label(error, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(Theme.danger) }
                if let p = store.projects.first {
                    Text("Weitermachen").font(.title3.weight(.semibold)).padding(.top, 6).accessibilityAddTraits(.isHeader)
                    Button { nav.open(p.id) } label: { ContinueCard(project: p) }.buttonStyle(PressStyle()).accessibilityIdentifier("continue")
                }
            }
            .foregroundStyle(Theme.ink).padding(Theme.gutter)
        }
        .scrollDismissesKeyboard(.immediately).background(Theme.bg)
        .confirmationDialog("Video auswählen", isPresented: $choosing) {
            Button("Aus Fotos") { showPhotos = true }
            Button("Aus Dateien") { showFiles = true }
        }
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
    }

    private var importCard: some View {
        VStack(spacing: 18) {
            VStack(spacing: 8) {
                Image(systemName: "icloud.and.arrow.up").font(.system(size: 34, weight: .light)).frame(height: 44).opacity(task == nil ? 1 : 0).overlay { if task != nil { ProgressView() } }
                Text(task == nil ? "Video auswählen" : "Video wird übernommen …").font(.title3.weight(.semibold))
                Text("Aus Fotos oder Dateien. Alles bleibt auf deinem iPhone.").font(.footnote).foregroundStyle(Theme.ink2).multilineTextAlignment(.center)
            }
            if task == nil {
                Button("Video auswählen") { choosing = true }.buttonStyle(.inkWide).accessibilityIdentifier("choose-video")
                HStack(spacing: 10) {
                    Image(systemName: "link").foregroundStyle(Theme.ink2).accessibilityHidden(true)
                    TextField("Video-Link einfügen", text: $link, prompt: Text("Video-Link einfügen").foregroundStyle(Theme.ink2))
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.go).onSubmit(load).accessibilityIdentifier("link")
                    if !link.isEmpty { Button(action: load) { Image(systemName: "arrow.right.circle.fill").font(.title2) }.accessibilityLabel("Laden") }
                }
                .font(.subheadline).padding(.horizontal, 16).frame(minHeight: 46).panel(14)
            } else {
                Button("Abbrechen") { task?.cancel() }.buttonStyle(PillStyle(wide: true))
            }
        }
        .frame(maxWidth: .infinity).tile(18)
    }

    private func load() {
        let text = link
        run {
            let f = try await LinkDownload.load(text)
            defer { try? FileManager.default.removeItem(at: f.deletingLastPathComponent()) }
            let id = try await store.importVideo(from: f, move: true)
            link = ""
            return id
        }
    }

    private func run(_ work: @escaping @MainActor () async throws -> UUID) {
        error = nil
        task = Task {
            do { nav.open(try await work()) } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
            task = nil
        }
    }
}

struct Poster: View {
    var project: Project
    var body: some View {
        Color.clear.overlay { if let i = UIImage(contentsOfFile: Paths.thumb(project.id).path) { Image(uiImage: i).resizable().scaledToFill() } else { Theme.sunken } }.clipped().accessibilityHidden(true)
    }
}

func clipCount(_ n: Int) -> LocalizedStringKey { n == 0 ? "Noch keine Clips" : n == 1 ? "1 Clip" : "\(n) Clips" }

struct ContinueCard: View {
    var project: Project
    var body: some View {
        VStack(spacing: 0) {
            Poster(project: project).frame(height: 158)
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(project.title).font(.headline).lineLimit(1)
                    Text(clipCount(project.clips.count)).font(.subheadline).foregroundStyle(Theme.ink2)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Theme.ink2).accessibilityHidden(true)
            }
            .padding(16)
        }
        .foregroundStyle(Theme.ink).clipShape(.rect(cornerRadius: 18)).panel(18).accessibilityElement(children: .combine)
    }
}

import SwiftUI

struct ProjectsView: View {
    @Environment(ProjectStore.self) private var store
    @Environment(Nav.self) private var nav
    @State private var deleting: Project?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Projekte").font(.largeTitle.weight(.bold)).tracking(-0.6).accessibilityAddTraits(.isHeader)
                if store.unreadable > 0 { Text("\(store.unreadable) Projekte konnten nicht gelesen werden. Die Dateien sind unverändert erhalten.").font(.footnote).foregroundStyle(Theme.danger) }
                if store.projects.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Noch keine Projekte").font(.headline)
                        Text("Wähle ein Video, dann findet Shortme die besten Stellen.").font(.subheadline).foregroundStyle(Theme.ink2)
                        Button("Neues Video") { nav.tab = .start }.buttonStyle(.ink)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).tile(18)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 158), spacing: 12)], spacing: 12) {
                    ForEach(store.projects) { p in
                        Button { nav.path.append(.project(p.id)) } label: {
                            VStack(alignment: .leading, spacing: 0) {
                                Poster(project: p).aspectRatio(1.1, contentMode: .fit).overlay(alignment: .bottomLeading) { DurationTag(seconds: p.media.duration) }
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(p.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                                    Text(clipCount(p.clips.count)).font(.caption).foregroundStyle(Theme.ink2)
                                }
                                .padding(12)
                            }
                            .foregroundStyle(Theme.ink).clipShape(.rect(cornerRadius: 16)).panel(16).accessibilityElement(children: .combine)
                        }
                        .buttonStyle(PressStyle()).accessibilityIdentifier("project-card")
                        .contextMenu { Button("Projekt löschen", systemImage: "trash", role: .destructive) { deleting = p } }
                    }
                }
            }
            .foregroundStyle(Theme.ink).padding(Theme.gutter)
        }
        .background(Theme.bg).toolbar(.hidden, for: .navigationBar)
        .confirmationDialog("Projekt löschen?", isPresented: .init(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { p in
            Button("„\(p.title)“ löschen", role: .destructive) { store.delete(p.id) }
        } message: { _ in Text("Video-Kopie, Transkript und Clips werden entfernt. Fertige Exporte und dein Original bleiben erhalten.") }
    }
}

struct DurationTag: View {
    var seconds: Double
    var body: some View {
        Label { Text(clock(seconds)).monospacedDigit() } icon: { Image(systemName: "video") }
            .font(.caption.weight(.medium)).labelIconToTitleSpacing(6).foregroundStyle(.white).padding(.horizontal, 9).padding(.vertical, 5).background(.black.opacity(0.6), in: .capsule).padding(8)
    }
}

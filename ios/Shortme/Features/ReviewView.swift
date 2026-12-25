import SwiftUI

/// Clips nacheinander ansehen und entscheiden.
struct ReviewView: View {
    var projectID: UUID
    var ids: [UUID]
    @Environment(ProjectStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var index = 0
    @State private var model: EditorModel?

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                CircleButton(symbol: "xmark", label: "Schließen") { dismiss() }
                Spacer()
                if index < ids.count { Text(verbatim: "\(index + 1) / \(ids.count)").font(.subheadline.monospacedDigit().weight(.semibold)).foregroundStyle(Theme.ink2) }
                Spacer()
                Color.clear.frame(width: 44, height: 44)
            }
            if let model, let clip = model.clip, index < ids.count {
                PlayerSurface(player: model.player).aspectRatio(model.edit.crop.aspect.size.width / model.edit.crop.aspect.size.height, contentMode: .fit)
                    .clipShape(.rect(cornerRadius: 18)).overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Theme.line) }
                    .overlay { if !model.playing { Image(systemName: "play.fill").font(.largeTitle).foregroundStyle(.white).shadow(radius: 8).allowsHitTesting(false) } }
                    .contentShape(.rect).onTapGesture { model.toggle() }.frame(maxHeight: .infinity)
                    .id(clip.id).transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading)).combined(with: .opacity))
                Text(clip.title).font(.headline).multilineTextAlignment(.center).lineLimit(2)
                HStack(spacing: 10) {
                    Button { decide(.rejected) } label: { Label("Verwerfen", systemImage: "xmark") }.buttonStyle(PillStyle(wide: true)).accessibilityIdentifier("reject")
                    Button { decide(.approved) } label: { Label("Freigeben", systemImage: "checkmark") }.buttonStyle(.inkWide).accessibilityIdentifier("approve")
                }
            } else if index >= ids.count {
                let n = store.project(projectID)?.clips.filter { $0.review == .approved }.count ?? 0
                Spacer()
                Image(systemName: "checkmark.circle").font(.system(size: 54, weight: .light))
                Text("Review abgeschlossen").font(.title2.weight(.bold))
                Text("\(n) freigegeben. Öffne einen Clip, um ihn zu exportieren.").font(.subheadline).foregroundStyle(Theme.ink2).multilineTextAlignment(.center)
                Spacer()
                Button("Fertig") { dismiss() }.buttonStyle(.inkWide).accessibilityIdentifier("review-done")
            }
        }
        .foregroundStyle(Theme.ink).padding(Theme.gutter).frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.bg)
        .task(id: index) {
            model?.close()
            model = index < ids.count ? EditorModel(store: store, projectID: projectID, clipID: ids[index]) : nil
            model?.open(autoplay: true)
        }
        .onDisappear { model?.close() }
        .sensoryFeedback(.impact, trigger: index)
    }

    private func decide(_ s: ReviewStatus) {
        let id = ids[index]
        store.update(projectID) { p in if let i = p.clips.firstIndex(where: { $0.id == id }) { p.clips[i].review = s } }
        withAnimation(Theme.spring) { index += 1 }
    }
}

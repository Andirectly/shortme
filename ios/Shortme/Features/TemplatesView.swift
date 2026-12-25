import SwiftUI

struct TemplatesView: View {
    @Environment(TemplateStore.self) private var templates
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Vorlagen").font(.largeTitle.weight(.bold)).tracking(-0.6).accessibilityAddTraits(.isHeader)
                Text("Tippe eine Vorlage an, damit neue Clips so starten. Eigene sicherst du im Editor unter „Stil“.").font(.subheadline).foregroundStyle(Theme.ink2)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 158), spacing: 12)], spacing: 12) {
                    ForEach(templates.all) { s in
                        let on = templates.defaultID == s.id
                        Button { withAnimation(Theme.spring) { templates.setDefault(s) } } label: {
                            VStack(alignment: .leading, spacing: 0) {
                                CaptionSample(style: s).aspectRatio(1.15, contentMode: .fit)
                                HStack {
                                    Text(StylePanel.name(s)).font(.subheadline.weight(.semibold)).lineLimit(1)
                                    Spacer()
                                    if on { Image(systemName: "checkmark.circle.fill") }
                                }
                                .padding(12)
                            }
                            .foregroundStyle(Theme.ink).clipShape(.rect(cornerRadius: 16)).panel(16)
                            .overlay { if on { RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.ink, lineWidth: 2) } }
                        }
                        .buttonStyle(PressStyle()).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("template-\(s.id)")
                        .contextMenu { if s.name != nil { Button("Vorlage löschen", systemImage: "trash", role: .destructive) { templates.delete(s.id) } } }
                    }
                }
            }
            .foregroundStyle(Theme.ink).padding(Theme.gutter)
        }
        .background(Theme.bg).sensoryFeedback(.selection, trigger: templates.defaultID)
    }
}

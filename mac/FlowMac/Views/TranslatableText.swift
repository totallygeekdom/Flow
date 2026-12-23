import SwiftUI
import Translation

/// Linked text with Android's Translate: in place through the viewer's server, or Apple's
/// translation popover when no server is set.
struct TranslatableText: View {
    let text: String

    @State private var translated: String?
    @State private var note: String?
    @State private var working = false
    @State private var popover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            LinkedText(text: translated ?? text)
                .fixedSize(horizontal: false, vertical: true)
            if Translator.usesServer {
                control
            } else if #available(macOS 14.4, *) {
                Button("Translate") { popover = true }
                    .modifier(ApplePopover(isPresented: $popover, text: text))
                    .buttonStyle(.link)
                    .font(.caption)
            }
        }
        .onChange(of: text) {
            translated = nil
            note = nil
        }
    }

    private var control: some View {
        HStack(spacing: 8) {
            if working {
                Text("Translating…").foregroundStyle(.secondary)
            } else if translated != nil {
                Button("Show original") {
                    translated = nil
                    note = nil
                }
            } else {
                Button("Translate", action: translate)
            }
            if let note { Text(note).foregroundStyle(.secondary) }
        }
        .buttonStyle(.link)
        .font(.caption)
    }

    private func translate() {
        working = true
        let source = text
        Task {
            let found = await Translator.translate(source)
            working = false
            guard source == text, let found else { return }
            translated = found.text
            note = found.text == nil ? "\(found.host) couldn't translate this" : "Translated by \(found.host)"
        }
    }
}

@available(macOS 14.4, *)
private struct ApplePopover: ViewModifier {
    @Binding var isPresented: Bool
    let text: String

    func body(content: Content) -> some View {
        content.translationPresentation(isPresented: $isPresented, text: text)
    }
}

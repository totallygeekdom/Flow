import FlowCore
import NaturalLanguage
import SwiftUI
import Translation

/// Linked text with Android's Translate: in place through the viewer's server, or Apple's
/// translation popover when no server is set.
struct TranslatableText: View {
    let text: String
    /// Custom emoji in `text`; a translation has none.
    var emojis: [CommentEmoji] = []
    /// Android shows Translate on a comment only when it's in another language.
    var onlyIfForeign = false
    var finds: [String] = []

    @State private var translated: String?
    @State private var note: String?
    @State private var working = false
    @State private var popover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            LinkedText(text: translated ?? text, emojis: translated == nil ? emojis : [], finds: finds)
                .fixedSize(horizontal: false, vertical: true)
            if offersTranslate {
                if Translator.usesServer {
                    control
                } else if #available(macOS 14.4, *) {
                    Button("Translate") { popover = true }
                        .modifier(ApplePopover(isPresented: $popover, text: text))
                        .buttonStyle(.link)
                        .font(.caption)
                }
            }
        }
        .onChange(of: text) {
            translated = nil
            note = nil
        }
    }

    private var offersTranslate: Bool {
        !onlyIfForeign || working || translated != nil || note != nil || ForeignLanguage.isForeign(text)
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

/// Android's ForeignLanguage: a text is foreign when the detector is at least half sure of a
/// language that isn't one of yours.
@MainActor
private enum ForeignLanguage {
    /// Kept so that scrolling back over a comment doesn't read it again.
    private static var cache: [String: Bool] = [:]

    static func isForeign(_ text: String) -> Bool {
        if let known = cache[text] { return known }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        var foreign = false
        if let guess = recognizer.languageHypotheses(withMaximum: 1).first,
           guess.value >= 0.5, guess.key != .undetermined {
            let yours = Set(Locale.preferredLanguages.map(base))
            foreign = !yours.contains(base(guess.key.rawValue))
        }
        cache[text] = foreign
        return foreign
    }

    /// "pt-BR" and "pt" are one language here.
    private static func base(_ tag: String) -> String {
        String(tag.prefix { $0 != "-" && $0 != "_" }).lowercased()
    }
}

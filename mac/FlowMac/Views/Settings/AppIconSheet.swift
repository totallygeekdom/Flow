import SwiftUI

/// Android's icon picker: a grid, and nothing changes until Apply.
struct AppIconSheet: View {
    @AppStorage(AppIconChoice.key, store: .standard) private var saved = AppIconChoice.standard.id
    @State private var picked: String?
    @Environment(\.dismiss) private var dismiss

    private var staged: String { picked ?? AppIconChoice.named(saved).id }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("App Icon").font(.headline)
            Text("Changes the Dock icon while Flow Mac is open. When it's closed, the Dock and Finder show Flow Red.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                    ForEach(AppIconChoice.all) { cell($0) }
                }
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Apply") {
                    saved = staged
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(staged == AppIconChoice.named(saved).id)
            }
        }
        .padding()
        .frame(width: 440, height: 500)
    }

    private func cell(_ choice: AppIconChoice) -> some View {
        let selected = choice.id == staged
        return Button { picked = choice.id } label: {
            VStack(spacing: 4) {
                if let image = choice.image {
                    Image(nsImage: image).resizable().frame(width: 64, height: 64)
                }
                Text(choice.name)
                    .font(.caption)
                    .multilineTextAlignment(.center)
                    .lineLimit(2, reservesSpace: true)
            }
            .frame(maxWidth: .infinity)
            .padding(8)
            .background(selected ? Color.accentColor.opacity(0.2) : .clear, in: .rect(cornerRadius: 12))
            .contentShape(.rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .help(choice.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

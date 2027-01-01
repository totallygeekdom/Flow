import SwiftUI
import FlowCore
import UniformTypeIdentifiers

/// A new profile, or an existing one: its name, colour and picture, and for a new one whether it
/// starts fresh or copies parts of the running profile.
struct ProfileEditor: View {
    /// Nil for a new profile.
    let existing: ProfileItem?
    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss
    private let model = ProfilesModel.shared
    @State private var draft: ProfileDraft
    @State private var copying = false
    @State private var picksPhoto = false
    @State private var confirmsDelete = false

    private static let nameLimit = 24

    init(existing: ProfileItem?) {
        self.existing = existing
        var draft = ProfileDraft()
        if let existing {
            draft = ProfileDraft(name: existing.name, colorKey: existing.colorKey,
                                 avatarKind: existing.avatarKind, emoji: existing.emoji)
        } else {
            draft.parts = Set(ProfilePart.allCases)
        }
        _draft = State(initialValue: draft)
    }

    private var isDefault: Bool { existing?.id == model.defaultId }
    private var isBlank: Bool { draft.name.trimmingCharacters(in: .whitespaces).isEmpty }
    private var isTaken: Bool { !isBlank && model.isTaken(draft.name, except: existing?.id) }
    // Only the default profile may have no name of its own.
    private var canSave: Bool { !model.isWorking && !isTaken && (!isBlank || isDefault) }

    private var preview: ProfileItem {
        ProfileItem(id: existing?.id ?? "new", name: isBlank ? existing?.displayName ?? "" : draft.name,
                    colorKey: draft.colorKey, avatarKind: draft.avatarKind, emoji: draft.emoji,
                    photoVersion: existing?.photoVersion ?? 0)
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    ProfileAvatar(profile: preview, size: 88, pendingPhoto: draft.avatarKind == "photo" ? draft.photo : nil)
                        .frame(maxWidth: .infinity)
                    TextField("Name", text: $draft.name)
                        .onChange(of: draft.name) { _, name in
                            if name.count > Self.nameLimit { draft.name = String(name.prefix(Self.nameLimit)) }
                        }
                    if isTaken { Text("Another profile already has this name").foregroundStyle(.red) }
                }
                Section("Color") { colors }
                Section("Picture") { pictures }
                if existing == nil {
                    Section("Start with") {
                        Picker("Start with", selection: $copying) {
                            Text("Start fresh").tag(false)
                            Text("Copy from \(model.current?.displayName ?? "")").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        if copying {
                            part(.settings, "Settings", "Theme, playback and app preferences")
                            part(.subscriptions, "Subscriptions", "Channels and channel groups")
                            part(.recommendations, "Recommendations", "What Flow has learned about your taste")
                        }
                    }
                }
                if let existing { deletion(existing) }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if let existing {
                    Button("Save") { finish { await model.save(existing, draft) } }
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button("Create profile") { finish { await create(andSwitch: false) } }
                    Button("Create and switch") { finish { await create(andSwitch: true) } }
                        .keyboardShortcut(.defaultAction)
                }
            }
            .disabled(!canSave)
            .padding()
        }
        .frame(width: 460, height: 620)
        .fileImporter(isPresented: $picksPhoto, allowedContentTypes: [.image]) { result in
            guard case .success(let url) = result else { return }
            draft.photo = url
            draft.avatarKind = "photo"
        }
        .alert("Delete \(existing?.displayName ?? "")?", isPresented: $confirmsDelete) {
            Button("Delete", role: .destructive) {
                guard let existing else { return }
                finish { await model.delete(existing.id) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Its history, subscriptions, playlists, notes and recommendations are removed from this Mac. Downloads stay. This can't be undone.")
        }
    }

    private func create(andSwitch: Bool) async {
        var draft = draft
        if !copying { draft.parts = [] }
        await model.create(draft, library: library.data, andSwitch: andSwitch)
    }

    private func finish(_ work: @escaping () async -> Void) {
        Task {
            await work()
            dismiss()
        }
    }

    private var colors: some View {
        HStack(spacing: 10) {
            ForEach(ProfileColors.all, id: \.key) { color in
                Button { draft.colorKey = color.key } label: {
                    Circle().fill(ProfileColors.color(color.key))
                        .frame(width: 28, height: 28)
                        .overlay {
                            if draft.colorKey == color.key { Image(systemName: "checkmark").foregroundStyle(.white) }
                        }
                }
                .buttonStyle(.plain)
                .tooltip(color.name)
                .accessibilityLabel(color.name)
            }
        }
    }

    private var pictures: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 34), spacing: 8)], spacing: 8) {
            cell("Choose a photo", selected: draft.avatarKind == "photo") { picksPhoto = true } content: {
                Image(systemName: "photo.badge.plus")
            }
            cell("Initial", selected: draft.avatarKind == "initial") {
                draft.avatarKind = "initial"
            } content: { Text("Aa") }
            ForEach(ProfileColors.emoji, id: \.self) { emoji in
                cell(emoji, selected: draft.avatarKind == "emoji" && draft.emoji == emoji) {
                    draft.avatarKind = "emoji"
                    draft.emoji = emoji
                } content: { Text(emoji) }
            }
        }
    }

    private func cell(_ label: String, selected: Bool, action: @escaping () -> Void,
                      @ViewBuilder content: () -> some View) -> some View {
        Button(action: action) {
            content()
                .frame(width: 34, height: 34)
                .background(selected ? Color.accentColor.opacity(0.35) : Color.secondary.opacity(0.15), in: Circle())
        }
        .buttonStyle(.plain)
        .tooltip(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func part(_ part: ProfilePart, _ title: String, _ summary: String) -> some View {
        Toggle(isOn: Binding(get: { draft.parts.contains(part) }, set: { on in
            if on { draft.parts.insert(part) } else { draft.parts.remove(part) }
        })) {
            Text(title)
            Text(summary)
        }
    }

    @ViewBuilder private func deletion(_ profile: ProfileItem) -> some View {
        Section {
            if profile.id == model.defaultId {
                Text("The main profile can't be deleted").foregroundStyle(.secondary)
            } else if profile.id == model.runningId {
                Text("Switch to another profile to delete this one").foregroundStyle(.secondary)
            } else {
                Button("Delete profile", systemImage: "trash", role: .destructive) { confirmsDelete = true }
                    .disabled(model.isWorking)
            }
        }
    }
}

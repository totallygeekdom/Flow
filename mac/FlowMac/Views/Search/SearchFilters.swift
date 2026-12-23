import SwiftUI

/// The chips over the results: the types, then "Recently uploaded" and the watched ones.
struct SearchFilterBar: View {
    let filter: QueryFilter
    let change: (QueryFilter) -> Void

    @AppStorage("shortsContentEnabled") private var shortsEnabled = true
    @AppStorage("searchShortsWhenHidden") private var shortsInSearchWhenHidden = false

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(QueryType.allCases.filter { $0 != .shorts || shortsEnabled || shortsInSearchWhenHidden }, id: \.self) { type in
                    chip(type.label, on: filter.type == type) { $0.type = type }
                }
                if filter.type.hasVideoFilters {
                    chip("Recently uploaded", on: filter.date == .week) { $0.date = $0.date == .week ? .any : .week }
                    ForEach([QueryWatched.unwatched, .watched], id: \.self) { state in
                        chip(state.label, on: filter.watched == state) { $0.watched = $0.watched == state ? .any : state }
                    }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
    }

    private func chip(_ label: String, on: Bool, _ edit: @escaping (inout QueryFilter) -> Void) -> some View {
        Toggle(label, isOn: Binding(get: { on }, set: { _ in
            var new = filter
            edit(&new)
            change(new)
        }))
        .toggleStyle(.button)
        .buttonBorderShape(.capsule)
        .clickable()
    }
}

/// Android's filter dialog: one menu per group, the features as toggles, then Cancel or Apply.
/// Nothing changes until Apply.
struct SearchFilterForm: View {
    @State private var draft: QueryFilter
    /// Nil means cancelled.
    let done: (QueryFilter?) -> Void
    @AppStorage("shortsContentEnabled") private var shortsEnabled = true
    @AppStorage("searchShortsWhenHidden") private var shortsInSearchWhenHidden = false

    init(filter: QueryFilter, done: @escaping (QueryFilter?) -> Void) {
        _draft = State(initialValue: filter)
        self.done = done
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Search filters").font(.headline)
            Picker("Type", selection: $draft.type) {
                ForEach(QueryType.allCases.filter { $0 != .shorts || shortsEnabled || shortsInSearchWhenHidden }, id: \.self) {
                    Text($0.label).tag($0)
                }
            }
            if draft.type.hasVideoFilters {
                Picker("Duration", selection: $draft.duration) {
                    ForEach(QueryDuration.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                Picker("Upload date", selection: $draft.date) {
                    ForEach(QueryDate.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                Picker("Watched", selection: $draft.watched) {
                    ForEach(QueryWatched.allCases, id: \.self) { Text($0.label).tag($0) }
                }
            }
            Picker("Sort by", selection: $draft.sort) {
                ForEach(QuerySort.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            if draft.type.hasVideoFilters {
                Divider()
                Text("Features").font(.subheadline).foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), alignment: .leading)], alignment: .leading) {
                    ForEach(QueryFeature.allCases, id: \.self) { feature in
                        Toggle(feature.label, isOn: Binding(
                            get: { draft.features.contains(feature) },
                            set: { on in
                                if on { draft.features.insert(feature) } else { draft.features.remove(feature) }
                            }
                        ))
                        .toggleStyle(.button)
                        .clickable()
                    }
                }
            }
            HStack {
                Spacer()
                Button("Cancel") { done(nil) }.keyboardShortcut(.cancelAction)
                Button("Apply") { done(draft) }.keyboardShortcut(.defaultAction)
            }
        }
        .padding()
        .frame(width: 360)
    }
}

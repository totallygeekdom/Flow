import SwiftUI
import FlowCore

/// The tab's sort menu or chips as YouTube sent them, the watched chips and search in the channel.
struct ChannelFilterBar: View {
    let filters: [PageFilterGroup]
    let selected: [Int]
    /// "ANY", "UNWATCHED" or "WATCHED"; nil on tabs without a watched state.
    let watchState: String?
    /// The Shorts tab has no search.
    let showsSearch: Bool
    @Bindable var model: ChannelModel
    let onFilter: (Int, Int) -> Void
    let onWatchState: (String) -> Void

    @FocusState private var searchFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            if model.searchActive && showsSearch {
                TextField("Search in channel", text: $model.searchQuery)
                    .searchCapsule()
                    .focused($searchFocused)
                    .onAppear { searchFocused = true }
                    .onExitCommand { model.closeSearch() }
                IconButton("Close search", systemImage: "xmark") { model.closeSearch() }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(filters.enumerated()), id: \.offset) { index, group in
                            if group.isDropdown {
                                menu(group, index: index)
                            } else {
                                ForEach(Array(group.options.enumerated()), id: \.offset) { option, value in
                                    chip(value.label, isOn: chosen(index) == option) { onFilter(index, option) }
                                }
                            }
                        }
                        if let watchState {
                            chip("Unwatched", isOn: watchState == "UNWATCHED") {
                                onWatchState(watchState == "UNWATCHED" ? "ANY" : "UNWATCHED")
                            }
                            chip("Watched", isOn: watchState == "WATCHED") {
                                onWatchState(watchState == "WATCHED" ? "ANY" : "WATCHED")
                            }
                        }
                    }
                }
                .pageRow(.leading)
                Spacer(minLength: 0)
                if showsSearch {
                    IconButton("Search in channel", systemImage: "magnifyingglass") { model.searchActive = true }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.circle)
                }
            }
        }
    }

    private func chosen(_ group: Int) -> Int { selected.indices.contains(group) ? selected[group] : -1 }

    private func menu(_ group: PageFilterGroup, index: Int) -> some View {
        let active = chosen(index) >= 0 ? chosen(index) : max(group.options.firstIndex(where: \.isSelected) ?? 0, 0)
        let label = group.title.isEmpty && group.options.indices.contains(active) ? group.options[active].label : group.title
        return Menu {
            ForEach(Array(group.options.enumerated()), id: \.offset) { option, value in
                Button { onFilter(index, option) } label: {
                    if option == active {
                        Label(value.label, systemImage: "checkmark")
                    } else {
                        Text(value.label)
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Text(label)
                Image(systemName: "chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            }
            .pillLabel()
        }
        .glassPill()
        .clickable()
    }

    private func chip(_ label: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        FlowChip(label, isSelected: isOn, action: action)
    }
}

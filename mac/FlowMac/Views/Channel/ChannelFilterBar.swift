import SwiftUI
import FlowCore

/// The tab's sort menu or chips as YouTube sent them, and the watched chips.
struct ChannelFilterBar: View {
    let filters: [PageFilterGroup]
    let selected: [Int]
    /// "ANY", "UNWATCHED" or "WATCHED"; nil on tabs without a watched state.
    let watchState: String?
    let onFilter: (Int, Int) -> Void
    let onWatchState: (String) -> Void

    var body: some View {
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

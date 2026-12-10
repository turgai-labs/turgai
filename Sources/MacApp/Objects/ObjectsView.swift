import ComposableArchitecture
import SwiftUI
import TurgaiClient
import TurgaiDesign
import TurgaiModels

/// The objects the person may see, live: they appear and leave as they check in with the
/// cluster and stop.
@ViewAction(for: ObjectsFeature.self)
struct ObjectsView: View {
    @Bindable var store: StoreOf<ObjectsFeature>
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Group {
            switch store.listing {
            case .loading:
                LoadingScreen("Waiting for Turgai")
            case .failed(let failure):
                ErrorScreen("Objects can't be listed", why: failure.words)
            case .empty:
                EmptyScreen("No objects yet", note: "Objects appear here as they join the cluster.")
            case .loaded(let rows) where rows.isEmpty:
                EmptyScreen("No objects yet", note: "Objects appear here as they join the cluster.")
            case .loaded(let rows):
                ScreenColumn(.items) {
                    ForEach(rows) { row in
                        ObjectRowView(row: row)
                            .opacity(row.reach == .available ? 1 : 0.45)
                            .disabled(row.reach == .unavailable)
                            .contextMenu {
                                if let card = store.state.card(of: row) {
                                    Button("Show Card…") { openWindow(id: WindowID.card, value: card) }
                                }
                                if let made = row.made { SharingMenu { send(.share(made, $0)) } }
                            }
                    }
                }
                .animation(.smooth, value: rows)
            }
        }
        .scrollContentBackground(.hidden)
        .alert($store.scope(\.alert, action: \.alert))
    }
}

/// Who else may use an object made here: everyone, to use it or to change it too, or no one
/// it isn't shared with otherwise.
private struct SharingMenu: View {
    let share: (ObjectSharing) -> Void

    var body: some View {
        Button("Let everyone use it") { share(.read) }
        Button("Let everyone use and change it") { share(.write) }
        Button("Stop sharing it with everyone") { share(.none) }
    }
}

private struct ObjectRowView: View {
    let row: ObjectRow

    var body: some View {
        // One object: its name, then what it is and what it answers, close under it.
        Column(.oneItem) {
            HStack(alignment: .firstTextBaseline) {
                Text(row.title)
                    .font(.strong)
                    .foregroundStyle(.primary)
                Spacer()
                Text(row.node)
                    .font(.code)
                    .foregroundStyle(.secondary)
            }
            if let summary = row.summary {
                Text(summary)
                    .font(.support)
                    .foregroundStyle(.secondary)
            }
            if !row.actions.isEmpty {
                Text(row.actions.joined(separator: " · "))
                    .font(.code)
                    .foregroundStyle(Color.signalBlue)
            }
            if !row.events.isEmpty {
                Label(row.events.joined(separator: " · "), systemImage: "dot.radiowaves.left.and.right")
                    .font(.code)
                    .foregroundStyle(Color.turgaiAccent)
            }
        }
    }
}

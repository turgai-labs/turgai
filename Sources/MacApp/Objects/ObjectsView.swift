import ComposableArchitecture
import SwiftUI
import TurgaiClient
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
                Placeholder(title: "Waiting for Turgai", message: "Objects show up once the server has started.")
            case .failed(let failure):
                ScreenFailureView(failure, what: "Objects can't be listed")
            case .loaded(let rows) where rows.isEmpty:
                Placeholder(title: "No objects yet", message: "Objects appear here as they join the cluster.")
            case .loaded(let rows):
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: Spacing.medium) {
                        ForEach(rows) { row in
                            ObjectRowView(row: row)
                                .opacity(row.available ? 1 : 0.45)
                                .disabled(!row.available)
                                .contextMenu {
                                    if let card = store.state.card(of: row) {
                                        Button("Show Card…") { openWindow(id: WindowID.card, value: card) }
                                    }
                                    if let made = row.made { SharingMenu { send(.share(made, $0)) } }
                                }
                        }
                    }
                    .padding(Spacing.large)
                    .animation(.smooth, value: rows)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .alert($store.scope(\.alert, action: \.alert))
    }
}

/// What the panel says while there are no objects to list.
private struct Placeholder: View {
    @ScaledMetric(relativeTo: .largeTitle) private var mark = Size.avatar
    let title: String
    let message: String

    var body: some View {
        ContentUnavailableView {
            Label {
                Text(title)
            } icon: {
                Image.skylark
                    .resizable()
                    .scaledToFit()
                    .frame(width: mark, height: mark)
                    .foregroundStyle(Color.turgaiAccent)
            }
        } description: {
            Text(message)
        }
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
        VStack(alignment: .leading, spacing: Spacing.small) {
            HStack(alignment: .firstTextBaseline) {
                Text(row.title)
                    .font(.headline)
                    .foregroundStyle(Color.turgaiInk)
                Spacer()
                Text(row.node)
                    .font(.caption.monospaced())
                    .foregroundStyle(Color.turgaiMuted)
            }
            if let summary = row.summary {
                Text(summary)
                    .font(.callout)
                    .foregroundStyle(Color.turgaiMuted)
            }
            if !row.actions.isEmpty {
                Text(row.actions.joined(separator: " · "))
                    .font(.caption.monospaced())
                    .foregroundStyle(Color.signalBlue)
            }
            if !row.events.isEmpty {
                Label(row.events.joined(separator: " · "), systemImage: "dot.radiowaves.left.and.right")
                    .font(.caption.monospaced())
                    .foregroundStyle(Color.turgaiAccent)
            }
        }
        .padding(.vertical, Spacing.tight)
    }
}

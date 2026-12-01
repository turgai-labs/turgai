import ComposableArchitecture
import SwiftUI
import TurgaiModels

/// How a reply's turn is shown: beside the conversation, where there's room for it; or as a sheet
/// over it, where there isn't, as an app with a narrow window says.
package enum DetailsPresentation: Sendable {
    case inspector
    case sheet
}

extension EnvironmentValues {
    @Entry package var detailsPresentation = DetailsPresentation.inspector
}

/// What the agent did for a reply, presented as the environment says: an inspector beside the
/// conversation, or a sheet over it, which keeps showing it until it's gone.
struct TurnDetailsPresentation: ViewModifier {
    @Bindable var store: StoreOf<ChatFeature>
    @Environment(\.detailsPresentation) private var presentation

    func body(content: Content) -> some View {
        switch presentation {
        case .inspector:
            content.inspector(isPresented: Binding($store.scope(\.turnDetails, action: \.turnDetails))) {
                if let details = store.scope(\.turnDetails, action: \.turnDetails.presented) {
                    TurnDetailsView(store: details)
                }
            }
        case .sheet:
            content.sheet(item: $store.scope(\.turnDetails, action: \.turnDetails)) { details in
                NavigationStack {
                    TurnDetailsView(store: details)
                        .navigationTitle("What the Agent Did")
                        .toolbarTitleDisplayMode(.inline)
                }
                .presentationDetents([.medium, .large])
            }
        }
    }
}

/// A reply's turn: what the agent did, a moment while it's read, or why it couldn't be; ✕ closes
/// it, in the inspector's bar or the sheet's.
@ViewAction(for: TurnDetails.self)
struct TurnDetailsView: View {
    let store: StoreOf<TurnDetails>

    var body: some View {
        TurnDetailsContent(steps: store.steps)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) { send(.closeTapped) } }
            }
    }
}

/// What the turn's details show: its steps once they're read.
private struct TurnDetailsContent: View {
    let steps: TurnDetails.State.Steps

    var body: some View {
        switch steps {
        case .read(let turn):
            TurnStepsView(turn: turn)
        case .failed(let why):
            ContentUnavailableView(why, systemImage: "exclamationmark.triangle")
        case .reading:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// One of the agent's turns, step by step: what the message it answered made it do, and how it
/// ended. Shown from the reply it made.
struct TurnStepsView: View {
    let turn: TurnRecord

    var body: some View {
        // Its heading and its steps scroll as one; only the steps in view are built, however many
        // the turn took.
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Spacing.medium) {
                HStack(alignment: .firstTextBaseline) {
                    Text(turn.heading)
                        .font(.headline)
                    Spacer()
                    Text(turn.summary).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
                if turn.steps.isEmpty {
                    Text("No tool calls").font(.callout).foregroundStyle(.secondary)
                }
                ForEach(Array(turn.steps.enumerated()), id: \.offset) { _, step in
                    StepRow(step: step, startedAt: turn.startedAt)
                }
                if let failure = turn.failure {
                    Text(failure).font(.callout).foregroundStyle(Color.turgaiAccent).textSelection(.enabled)
                }
            }
            .padding(Spacing.large)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

private struct StepRow: View {
    let step: TurnStep
    let startedAt: Date

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: step.symbol).foregroundStyle(step.failed ? Color.turgaiAccent : .secondary)
                Text(step.title).font(.callout.weight(.medium))
                Spacer()
                Text(step.offset(from: startedAt))
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            Text(step.detail)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(step.failed ? Color.turgaiAccent : .primary)
                .textSelection(.enabled)
                .lineLimit(12)
        }
    }
}

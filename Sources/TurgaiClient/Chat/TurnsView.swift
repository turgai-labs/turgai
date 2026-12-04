import ComposableArchitecture
import SwiftUI
import TurgaiDesign
import TurgaiModels

/// A reply's turn: what the agent did, a moment while it's read, or why it couldn't be; ✕ closes
/// it, in the inspector's bar or the sheet's.
@ViewAction(for: TurnDetails.self)
package struct TurnDetailsView: View {
    package let store: StoreOf<TurnDetails>

    package init(store: StoreOf<TurnDetails>) {
        self.store = store
    }

    package var body: some View {
        TurnDetailsContent(steps: store.steps)
            .navigationTitle("What the Agent Did")
            .toolbarTitleDisplayMode(.inline)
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
        // What it answered, apart from its steps; the steps a group; how it failed, if it did, apart
        // again at the end.
        ScreenColumn(.groups) {
            HStack(alignment: .firstTextBaseline) {
                Text(turn.heading).font(.strong)
                Spacer()
                Text(turn.summary).font(.meta).foregroundStyle(.secondary)
            }
            Column(.items) {
                if turn.steps.isEmpty {
                    Text("No tool calls").font(.support).foregroundStyle(.secondary)
                }
                ForEach(Array(turn.steps.enumerated()), id: \.offset) { _, step in
                    StepRow(step: step, startedAt: turn.startedAt)
                }
            }
            if let failure = turn.failure {
                ProblemText(failure).textSelection(.enabled)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

private struct StepRow: View {
    let step: TurnStep
    let startedAt: Date

    var body: some View {
        Column(.oneItem) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: step.symbol)
                    .font(.text)
                    .foregroundStyle(step.failed ? Color.turgaiAccent : .secondary)
                Text(step.title).font(.text)
                Spacer()
                Text(step.offset(from: startedAt))
                    .font(.meta).foregroundStyle(.secondary)
            }
            Text(step.detail)
                .font(.code)
                .foregroundStyle(step.failed ? Color.turgaiAccent : .primary)
                .textSelection(.enabled)
                .lineLimit(12)
        }
    }
}

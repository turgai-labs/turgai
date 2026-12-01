import ComposableArchitecture
import SwiftUI
import TurgaiModels

/// A reply's turn, beside the conversation, or over it where there's no room: what the agent did,
/// a moment while it's read, or why it couldn't be; ✕ closes it.
@ViewAction(for: TurnDetails.self)
struct TurnDetailsView: View {
    let store: StoreOf<TurnDetails>

    var body: some View {
        NavigationStack {
            TurnDetailsContent(steps: store.steps)
                .navigationTitle("What the Agent Did")
                .toolbarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(role: .close) { send(.closeTapped) } }
                }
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
        // Its heading and its steps scroll as one.
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.medium) {
                HStack(alignment: .firstTextBaseline) {
                    Text(turn.heading)
                        .font(.headline)
                    Spacer()
                    Text(turn.summary).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
                VStack(alignment: .leading, spacing: Spacing.medium) {
                    if turn.steps.isEmpty {
                        Text("No tool calls").font(.callout).foregroundStyle(.secondary)
                    }
                    ForEach(Array(turn.steps.enumerated()), id: \.offset) { _, step in
                        StepRow(step: step, startedAt: turn.startedAt).transition(.opacity)
                    }
                    if let failure = turn.failure {
                        Text(failure).font(.callout).foregroundStyle(Color.turgaiAccent).textSelection(.enabled)
                            .transition(.opacity)
                    }
                }
                // Each step fades in as the turn takes it.
                .animation(.smooth, value: turn.steps.count)
                .animation(.smooth, value: turn.failure)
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

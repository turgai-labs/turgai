import ComposableArchitecture
import SwiftUI

/// An object's card in a window of its own: its parts as the card says them, each block of code in
/// a monospaced box of its own.
@ViewAction(for: ObjectCardFeature.self)
package struct ObjectCardWindow: View {
    @State package var store: StoreOf<ObjectCardFeature>

    package init(address: ObjectCardAddress) {
        _store = State(
            initialValue: Store(initialState: ObjectCardFeature.State(address: address)) {
                ObjectCardFeature()
            })
    }

    package var body: some View {
        ObjectCardView(content: store.content)
            .navigationTitle(store.address.handle)
            .task { send(.appeared) }
    }
}

private struct ObjectCardView: View {
    package let content: Screen<[ObjectCardFeature.CardBlock]>

    package var body: some View {
        switch content {
        case .loading:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let failure):
            ScreenFailureView(failure, what: "This object's card can't be shown")
        case .loaded(let blocks):
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.medium) {
                    ForEach(blocks.indices, id: \.self) { index in
                        CardBlockView(block: blocks[index]).transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Spacing.large)
                // What it holds changes smoothly as it's told.
                .contentTransition(.opacity)
                .animation(.smooth, value: blocks)
            }
            .transition(.opacity)
        }
    }
}

/// One part of a card.
private struct CardBlockView: View {
    package let block: ObjectCardFeature.CardBlock

    package var body: some View {
        switch block {
        case .heading(let text):
            Text(text).font(.title2.weight(.semibold)).foregroundStyle(Color.turgaiInk)
        case .text(let text):
            Text(LocalizedStringKey(text)).font(.body).foregroundStyle(Color.turgaiMuted).textSelection(.enabled)
        case .code(let language, let code):
            VStack(alignment: .leading, spacing: Spacing.tight) {
                Text(language.uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(Color.turgaiMuted)
                ScrollView(.horizontal) {
                    Text(code)
                        .font(.callout.monospaced())
                        .foregroundStyle(Color.turgaiInk)
                        .textSelection(.enabled)
                        .padding(Spacing.small)
                }
                .background(Color.turgaiInk.opacity(0.05), in: .rect(cornerRadius: Corner.well))
            }
        }
    }
}

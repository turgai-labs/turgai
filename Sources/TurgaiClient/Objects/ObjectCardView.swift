import ComposableArchitecture
import SwiftUI
import TurgaiDesign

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
        ObjectCardView(content: store.shown)
            .navigationTitle(store.address.handle)
            .task { send(.appeared) }
    }
}

private struct ObjectCardView: View {
    package let content: LoadingState<[ObjectCardFeature.ShownBlock]>

    package var body: some View {
        switch content {
        case .loading:
            LoadingScreen()
        case .empty:
            EmptyScreen("This object's card says nothing")
        case .failed(let failure):
            ErrorScreen("This object's card can't be shown", why: failure.words)
        case .loaded(let blocks):
            // As a page reads: a heading apart from what's before it, close over what's under it.
            ReadingPage {
                PartedColumn(blocks, place: \.place.part) { (shown: ObjectCardFeature.ShownBlock) in
                    CardBlockView(block: shown.block).transition(.opacity)
                }
                // What it holds changes smoothly as it's told.
                .contentTransition(.opacity)
                .animation(.smooth, value: blocks)
            }
            .transition(.opacity)
        }
    }
}

extension ObjectCardFeature.ShownBlock.Place {
    /// Where it is, as a page's parts are placed.
    fileprivate var part: PartPlace {
        switch self {
        case .first: .first
        case .startsPart: .startsPart
        case .goesOn: .goesOn
        }
    }
}

/// One part of a card.
private struct CardBlockView: View {
    package let block: ObjectCardFeature.CardBlock

    package var body: some View {
        switch block {
        case .heading(let text):
            Text(text).font(.heading).foregroundStyle(.primary)
        case .text(let text):
            Text(LocalizedStringKey(text)).font(.text).foregroundStyle(.primary).textSelection(.enabled)
        case .code(let language, let code):
            CodeBlock(language: language, code: code)
        }
    }
}

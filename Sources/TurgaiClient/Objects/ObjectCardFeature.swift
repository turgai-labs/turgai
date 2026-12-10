import ComposableArchitecture
import Foundation
import TurgaiModels

/// Which object's card a window shows: the space it's in, and the handle it's listed by.
package struct ObjectCardAddress: Codable, Hashable, Sendable {
    package let space: SpaceID
    package let handle: String
}

/// One object's card, in a window of its own: what it is, its YAML and its Swift, once it's had.
@Reducer
package struct ObjectCardFeature {
    package init() {}

    @ObservableState
    package struct State: Equatable {
        package let address: ObjectCardAddress
        package var content: LoadingState<[CardBlock]> = .loading

        package init(address: ObjectCardAddress) {
            self.address = address
        }

        /// Its blocks as a page reads them, once they're read.
        package var shown: LoadingState<[ShownBlock]> {
            switch content {
            case .loading: .loading
            case .empty: .empty
            case .failed(let failure): .failed(failure)
            case .loaded(let blocks):
                .loaded(
                    blocks.enumerated().map { index, block in
                        ShownBlock(id: index, block: block, place: ShownBlock.place(of: block, at: index))
                    })
            }
        }
    }

    /// A block as the card reads: the first; one that starts a new part, a heading; or one going on
    /// with the part before it.
    package struct ShownBlock: Equatable, Identifiable {
        package enum Place: Equatable {
            case first
            case startsPart
            case goesOn
        }

        package let id: Int
        package let block: CardBlock
        package let place: Place

        /// Where `block`, at `index` among the card's, stands in it.
        static func place(of block: CardBlock, at index: Int) -> Place {
            if index == 0 { return .first }
            if case .heading = block { return .startsPart }
            return .goesOn
        }
    }

    /// A part of a card, in the order it says them: a heading, some text, or a block of code.
    package enum CardBlock: Equatable {
        case heading(String)
        case text(String)
        case code(language: String, String)
    }

    package enum Action: ViewAction {
        case loaded(ObjectCard)
        /// It can't be had, and why: none when the connection dropped, as it's asked again when the
        /// window appears again.
        case failed(Failure)
        case view(View)

        @CasePathable
        package enum View {
            /// The window appeared: its card is asked for.
            case appeared
        }
    }

    @Dependency(\.objects) package var objects

    package var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .view(.appeared):
                let address = state.address
                return .run { send in
                    do {
                        await send(.loaded(try await objects.card(address.space, address.handle)))
                    } catch {
                        await send(.failed(Failure(error)))
                    }
                }

            case .loaded(let card):
                state.content = .loaded(Self.blocks(of: card.markdown))
                return .none

            case .failed(.screen(let failure)):
                state.content = .failed(failure)
                return .none

            case .failed(.disconnected):
                return .none
            }
        }
    }
}

extension ObjectCardFeature {
    /// A card's Markdown as its parts: `#` headings, fenced blocks of code with their language, and
    /// the text between them, a paragraph at a time.
    package static func blocks(of markdown: String) -> [CardBlock] {
        var blocks: [CardBlock] = []
        var code: (language: String, lines: [String])?
        var text: [String] = []
        func endText() {
            let paragraph = text.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !paragraph.isEmpty { blocks.append(.text(paragraph)) }
            text = []
        }
        for line in markdown.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            if let open = code {
                if line.hasPrefix("```") {
                    blocks.append(.code(language: open.language, open.lines.joined(separator: "\n")))
                    code = nil
                } else {
                    code?.lines.append(line)
                }
            } else if line.hasPrefix("```") {
                endText()
                code = (String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces), [])
            } else if line.hasPrefix("# ") {
                endText()
                blocks.append(.heading(String(line.dropFirst(2))))
            } else if line.trimmingCharacters(in: .whitespaces).isEmpty {
                endText()
            } else {
                text.append(line)
            }
        }
        endText()
        if let open = code { blocks.append(.code(language: open.language, open.lines.joined(separator: "\n"))) }
        return blocks
    }
}

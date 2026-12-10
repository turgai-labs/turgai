import ComposableArchitecture
import Foundation
import SwiftUI
import TurgaiDesign
import TurgaiModels

extension SpacesFeature {
    /// What's over the window: asking before a space is archived or a conversation deleted, or a
    /// dialog.
    @Reducer
    package enum Destination {
        @ReducerCaseIgnored case alert(AlertState<Alert>)
        /// A conversation's or a space's new name.
        case renaming(Renaming)
        /// A space added: made, by its name and its first bot, or joined, by an invite's link.
        case addSpace(AddSpace)
        /// An invite to a space, its link to give someone.
        case inviting(Inviting)
        /// Every space, to pick one.
        case choosingSpace(ChoosingSpace)
        /// The shown space's bots, to configure.
        case bots(SpaceBots)
        /// The shown space's integrations, to configure.
        case integrations(SpaceIntegrations)
        /// The shown space's settings, its pages pushed over them.
        case settings(SpaceSettings)

        @CasePathable
        package enum Action {
            case alert(Alert)
            case renaming(Renaming.Action)
            case addSpace(AddSpace.Action)
            case inviting(Inviting.Action)
            case choosingSpace(ChoosingSpace.Action)
            case bots(SpaceBots.Action)
            case integrations(SpaceIntegrations.Action)
            case settings(SpaceSettings.Action)
        }

        @CasePathable
        package enum Alert: Equatable {
            case archiveConfirmed(SpaceID)
            case deleteConfirmed(ConversationID)
        }
    }

    /// A conversation's or a space's new name, being written.
    @Reducer
    package struct Renaming {
        package init() {}

        @ObservableState
        package struct State: Equatable {
            package enum Subject: Equatable {
                /// A conversation of the space.
                case conversation(ConversationID, in: SpaceID)
                case space(SpaceID)
            }

            package let subject: Subject
            package var name: String

            /// Whether it's a name: something more than spaces.
            package var canSave: Bool { !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

            /// What its sheet is called.
            package var title: String {
                switch subject {
                case .conversation: "Rename Conversation"
                case .space: "Rename Space"
                }
            }
        }

        package enum Action: BindableAction {
            case binding(BindingAction<State>)
        }

        package var body: some ReducerOf<Self> {
            BindingReducer()
        }
    }

    /// A space added from one field: what's written is its name, and the space is made with its
    /// first bot, pushed over it; or, when it's an invite's link, the space it invites to is joined.
    @Reducer
    package struct AddSpace {
        package init() {}

        /// What what's written adds: a space made, by that name, or the space an invite is for.
        package enum Intent: Equatable {
            case make(name: String)
            case join(SpaceInviteLink)
        }

        @ObservableState
        package struct State: Equatable {
            /// A new space's name, or an invite's link.
            package var text = ""
            /// A new space's first bot, once its name is confirmed.
            @Presents package var bot: BotForm.State?
            /// Whether it's written, or the space is being made or joined.
            package var progress = Progress.editing
            /// Why adding it failed, when it did.
            package var error: String?

            package var intent: Intent? {
                if let invite = SpaceInviteLink(written) { return .join(invite) }
                return written.isEmpty || isLink ? nil : .make(name: written)
            }
            private var written: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
            /// What's written is a link, though not an invite: it never names a space.
            private var isLink: Bool { written.contains("://") }
            /// What confirming does, as its button says.
            package var confirmTitle: String {
                if case .join = intent { "Join" } else { "Next" }
            }
            /// What the field is for, as it reads now.
            package var footer: String {
                switch intent {
                case .join: "Joins the space this invite is for."
                case .make,
                    nil where !isLink:
                    "A name for a new space, or the invite link someone sent you."
                case nil: "This link isn't an invite to a space."
                }
            }
            package var canConfirm: Bool { progress == .editing && intent != nil }
            /// Whether the space, with its bot, can be made: once the bot's written, while nothing's sent.
            package var makeReadiness: Readiness {
                progress == .editing && bot?.canSave == true ? .ready : .notYet
            }
        }

        package enum Action: BindableAction, ViewAction {
            case binding(BindingAction<State>)
            case bot(PresentationAction<BotForm.Action>)
            /// Adding it failed, and why.
            case failed(String)
            case delegate(Delegate)

            package enum Delegate: Equatable {
                /// A space made or joined.
                case added(SpaceSummary)
            }
            case view(View)

            @CasePathable
            package enum View {
                /// Next or Join, as what's written says.
                case confirmTapped
                /// Make Space, on its bot's step.
                case makeTapped
            }
        }

        @Dependency(\.server) package var server

        package var body: some ReducerOf<Self> {
            BindingReducer()
            Reduce { state, action in
                switch action {
                case .binding(\.text), .bot(.dismiss):
                    state.error = nil
                    return .none
                case .binding, .bot, .delegate:
                    return .none
                case .view(.confirmTapped):
                    guard state.canConfirm, let intent = state.intent else { return .none }
                    switch intent {
                    case .make(let name):
                        state.bot = BotForm.State(name: name)
                        return .send(.bot(.presented(.shown)))
                    case .join(let invite):
                        state.progress = .sending
                        state.error = nil
                        return .run { send in
                            do {
                                await send(.delegate(.added(try await server.joinSpace(invite))))
                            } catch {
                                await send(.failed("That link didn't work: it may be used up or out of date."))
                            }
                        }
                    }
                case .view(.makeTapped):
                    guard state.makeReadiness == .ready, case .make(let name) = state.intent, let bot = state.bot?.configuration
                    else { return .none }
                    state.progress = .sending
                    state.error = nil
                    return .run { send in
                        do {
                            await send(.delegate(.added(try await server.makeSpace(name, bot))))
                        } catch let refusal as ServerRefusal {
                            await send(.failed(refusal.error.message))
                        } catch {
                            await send(.failed("Couldn't make the space."))
                        }
                    }
                case .failed(let why):
                    state.error = why
                    state.progress = .editing
                    return .none
                }
            }
            .ifLet(\.$bot, action: \.bot) { BotForm() }
        }
    }

    /// An invite to a space, made as the dialog shows, its link copied.
    @Reducer
    package struct Inviting {
        package init() {}

        /// The invite: being made, made, with its link, or not made.
        package enum Invite: Equatable {
            case making
            case made(link: String)
            case failed
        }

        @ObservableState
        package struct State: Equatable {
            package let space: SpaceSummary
            package var invite = Invite.making

            /// Whether there's a link to copy: once it's made.
            package var canCopy: Bool { link != nil }
            /// The link, once it's made, to share.
            package var link: URL? {
                if case .made(let link) = invite { URL(string: link) } else { nil }
            }
        }

        package enum Action: ViewAction {
            /// The dialog is shown: the invite is made.
            case shown
            case made(SpaceInviteOffer)
            case failed
            case view(View)

            @CasePathable
            package enum View {
                case copyTapped
            }
        }

        @Dependency(\.server) package var server
        @Dependency(\.pasteboard) package var pasteboard

        package var body: some ReducerOf<Self> {
            Reduce { state, action in
                switch action {
                case .shown:
                    return .run { [space = state.space.id] send in
                        do {
                            await send(.made(try await server.makeInvite(space)))
                        } catch {
                            await send(.failed)
                        }
                    }

                case .made(let offer):
                    state.invite = .made(link: offer.link)
                    return .none

                case .failed:
                    state.invite = .failed
                    return .none

                case .view(.copyTapped):
                    guard case .made(let link) = state.invite else { return .none }
                    return .run { _ in await pasteboard.copy(link) }
                }
            }
        }
    }

    /// The Spaces list, with what's written to find one.
    @Reducer
    package struct ChoosingSpace {
        package init() {}

        @ObservableState
        package struct State: Equatable {
            package var search = ""

            package init(search: String = "") {
                self.search = search
            }
        }

        package enum Action: BindableAction {
            case binding(BindingAction<State>)
        }

        package var body: some ReducerOf<Self> {
            BindingReducer()
        }
    }
}

extension SpacesFeature.Destination.State: Equatable {}

extension AlertState where Action == SpacesFeature.Destination.Alert {
    package static func archive(_ space: SpaceSummary) -> Self {
        AlertState {
            TextState("Archive “\(space.name)”?")
        } actions: {
            ButtonState(role: .destructive, action: .archiveConfirmed(space.id)) { TextState("Archive") }
            ButtonState(role: .cancel) { TextState("Cancel") }
        } message: {
            TextState(
                "Its conversations can still be read, and nothing new is said in them. Its admins can unarchive it.")
        }
    }

    package static func delete(_ row: SpacesFeature.Row) -> Self {
        AlertState {
            TextState("Delete “\(row.shownTitle)”?")
        } actions: {
            ButtonState(role: .destructive, action: .deleteConfirmed(row.id)) { TextState("Delete") }
            ButtonState(role: .cancel) { TextState("Cancel") }
        } message: {
            TextState("It's deleted for everyone in it, and can't be brought back.")
        }
    }
}

@MainActor
extension Binding where Value == Store<SpacesFeature.Destination.State, SpacesFeature.Destination.Action>? {
    /// The alert over the window, for a view to show. TCA's `@Reducer` leaves an alert's case path
    /// internal when its action is declared apart, so it's handed out here.
    package var asking: Binding<Store<AlertState<SpacesFeature.Destination.Alert>, SpacesFeature.Destination.Alert>?>
    {
        self.alert
    }
}

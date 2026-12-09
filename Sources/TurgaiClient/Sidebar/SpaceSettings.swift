import ComposableArchitecture
import Foundation
import TurgaiModels

extension SidebarFeature {
    /// A space's settings, as Settings has them: what can be done with it, each that has a page of its
    /// own pushed over them (its name, its invite, its bots, its integrations); the new name saved,
    /// and archiving it, by the sidebar.
    @Reducer
    package struct SpaceSettings {
        package init() {}

        /// A page pushed over the settings.
        @Reducer
        package enum Path {
            case rename(Renaming)
            case invite(Inviting)
            case bots(SpaceBots)
            case integrations(SpaceIntegrations)
        }

        @ObservableState
        package struct State: Equatable, Identifiable {
            /// As it is now: renamed here, it's its new name.
            package var space: SpaceSummary
            /// What may be done with it, as its menu offers.
            package let items: [SpaceMenuItem]
            /// Who's in it, when it's more than one.
            package let people: Int?
            package var path = StackState<Path.State>()

            package init(
                space: SpaceSummary, items: [SpaceMenuItem], people: Int?,
                path: StackState<Path.State> = StackState()
            ) {
                self.space = space
                self.items = items
                self.people = people
                self.path = path
            }

            package var offersRename: Bool { items.contains(.rename) }
            package var offersInvite: Bool { items.contains(.invite) }
            package var offersBots: Bool { items.contains(.bots) }
            package var offersIntegrations: Bool { items.contains(.integrations) }
            /// Its agent: its bots or its integrations, as there's any to configure.
            package var offersAgent: Bool { offersBots || offersIntegrations }
            package var offersArchive: Bool { items.contains(.archive) }
            package var offersUnarchive: Bool { items.contains(.unarchive) }
            package var id: SpaceID { space.id }
            /// Its stamp, as its tile on the rail draws it.
            package var mark: SpaceChoice { SpaceChoice(space: space, isShown: true, unread: false) }
        }

        package enum Action: ViewAction {
            case path(StackActionOf<Path>)
            case view(View)
            case delegate(Delegate)

            @CasePathable
            package enum View {
                case picked(SpaceMenuItem)
                /// Save on its name's page.
                case nameSaved
            }

            @CasePathable
            package enum Delegate: Equatable {
                /// Something the sidebar does with the space: archiving or unarchiving it.
                case picked(SpaceMenuItem)
                /// Its new name, to save.
                case renamed(Renaming.State)
            }
        }

        package var body: some ReducerOf<Self> {
            Reduce { state, action in
                switch action {
                case .view(.picked(.rename)):
                    state.path.append(
                        .rename(Renaming.State(subject: .space(state.space.id), name: state.space.name)))
                    return .none
                case .view(.nameSaved):
                    guard let id = state.path.ids.last, case .rename(let renaming)? = state.path[id: id] else {
                        return .none
                    }
                    state.path.removeLast()
                    return .send(.delegate(.renamed(renaming)))
                case .view(.picked(.invite)):
                    state.path.append(.invite(Inviting.State(space: state.space)))
                    return shown(state, .invite(.shown))
                case .view(.picked(.bots)):
                    state.path.append(.bots(SpaceBots.State(space: state.space)))
                    return shown(state, .bots(.shown))
                case .view(.picked(.integrations)):
                    state.path.append(
                        .integrations(SpaceIntegrations.State(space: state.space)))
                    return shown(state, .integrations(.shown))
                case .view(.picked(let item)):
                    return .send(.delegate(.picked(item)))
                case .path, .delegate:
                    return .none
                }
            }
            .forEach(\.path, action: \.path)
        }

        /// The page just pushed, told it's shown: it reads what it shows.
        private func shown(_ state: State, _ action: Path.Action) -> Effect<Action> {
            guard let id = state.path.ids.last else { return .none }
            return .send(.path(.element(id: id, action: action)))
        }
    }
}

extension SidebarFeature.SpaceSettings.Path.State: Equatable {}

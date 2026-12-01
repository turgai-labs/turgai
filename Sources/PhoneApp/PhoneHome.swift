#if os(iOS)
    import ComposableArchitecture
    import SwiftUI
    import TurgaiClient
    import TurgaiModels

    /// Someone's spaces, as on a Mac: the spaces with the shown one's pages and conversations in the
    /// sidebar, and beside them what's open. Where the two don't fit side by side, what's opened
    /// comes over the sidebar, and goes back.
    @ViewAction(for: PhoneFeature.self)
    struct PhoneHome: View {
        let session: Session
        @Bindable var store: StoreOf<PhoneFeature>
        /// The window's width: read here, outside the split view, whose sidebar is narrow even on an
        /// iPad.
        @Environment(\.horizontalSizeClass) private var width

        var body: some View {
            NavigationSplitView(preferredCompactColumn: $store.compactColumn.sending(\.view.compactColumnChanged)) {
                // The spaces, as a Mac's panel, as tall as the screen: each opens beside them; and the
                // account at the rail's end. Along the foot, in reach of a thumb, where the window is
                // narrow; down the side where there's room, as on a Mac.
                SpacesPanel(
                    store: store.scope(\.app.sidebar, action: \.app.sidebar),
                    pages: store.scope(\.app.pages, action: \.app.pages),
                    rail: width == .compact ? .horizontal : .vertical,
                    openConversation: { send(.conversationTapped($0)) },
                    openPage: { send(.pageTapped($0)) }
                ) {
                    AccountButton(initial: store.app.profile.initial) { send(.accountShown(true)) }
                }
                // Rows a finger's worth tall.
                .environment(\.rowInset, Spacing.medium)
                // A ground of its own, apart from what's open, its cards standing out on it: light, and
                // the space's field showing through.
                .containerBackground(.ultraThinMaterial, for: .navigation)
            } detail: {
                // What's open: the page opened from the spaces, or else the open conversation.
                Group {
                    if let page = store.scope(\.app.openPage, action: \.app.openPage) {
                        PageContentView(content: page.content, pressRefused: page.pressRefused) {
                            page.send(.view(.acted($0, $1)))
                        }
                        .navigationTitle(page.address.page.rawValue)
                    } else {
                        ChatView(
                            title: store.app.sidebar.openTitle, store: store.scope(\.app.chat, action: \.app.chat))
                    }
                }
                .safeAreaInset(edge: .top) {
                    if let reason = store.app.sessionNotKept {
                        SessionNotKeptNote(reason: reason) { store.send(.app(.view(.sessionNotKeptDismissed))) }
                    }
                }
                .navigationBarTitleDisplayMode(.inline)
                // A reply's turn over the conversation where the window is narrow; beside it where it isn't.
                .environment(\.detailsPresentation, width == .compact ? .sheet : .inspector)
                .containerBackground(.clear, for: .navigation)
                // The space's field, as the split view's own ground: it runs behind both sides, as
                // behind a Mac's whole window.
                .containerBackground(for: .navigationSplitView) {
                    WorkingField(hue: store.app.sidebar.shownSpaceHue)
                }
            }
            .modifier(SidebarDialogs(store: store.scope(\.app.sidebar, action: \.app.sidebar)))
            .modifier(
                RequestDialog(store: store.scope(\.app.requests, action: \.app.requests))
            )
            .sheet(isPresented: $store.accountShown.sending(\.view.accountShown)) {
                // The profile, over the spaces, with ✕ to close it, as the phone's other sheets have.
                NavigationStack {
                    ProfileView(store: store.scope(\.app.profile, action: \.app.profile)) {
                        send(.accountShown(false))
                    }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(role: .close) { send(.accountShown(false)) }
                        }
                    }
                }
            }
        }
    }

    /// The account, as the Mac's: the person's initial on a stamp of their messages' yellow.
    private struct AccountButton: View {
        @ScaledMetric(relativeTo: .headline) private var side = Size.mark
        let initial: String
        let open: () -> Void

        var body: some View {
            Button(action: open) {
                Text(initial)
                    .font(.headline.weight(.heavy))
                    .foregroundStyle(Color.inkOnSignal)
                    .frame(width: side, height: side)
                    .background(StampBackground(color: .bubbleYours, lean: Lean(degrees: 4)))
                    .tapArea(around: side)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Account")
        }
    }
#endif

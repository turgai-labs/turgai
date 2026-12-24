import Elementary
import Foundation

extension Topic {
    static var colour: Topic {
        let kits = RealThing(
            name: "Football kits",
            teaches: "Every club owns its colours. The law fixes only that the roles can be told apart, and that is checked for each match.",
            fact: "“The two teams must wear colours that distinguish them from each other and the match officials” (IFAB, Laws of the Game, Law 4).",
            sources: [
                Link(
                    title: "https://www.theifab.com/laws/latest/the-players-equipment/",
                    url: URL(string: "https://www.theifab.com/laws/latest/the-players-equipment/")!)
            ],
            photo: Photo(
                file: "colour-football-kits",
                credit: Credit(
                    author: "Omar Ramadan",
                    link: URL(string: "https://unsplash.com/photos/man-in-black-long-sleeve-shirt-holding-yellow-plastic-cup-uZMVhlbUb54"),
                    licence: "Unsplash License")))
        let tube = RealThing(
            name: "The Tube map",
            teaches: "A colour for each line works because the lines are few. Things without number cannot each have one.",
            fact:
                "A 1907 map “was the first map to use a different colour for each line”. Earlier maps were “limited by the number of colours available that could be clearly distinguished in print” (Wikipedia: Tube map).",
            sources: [Link(title: "Tube map", url: URL(string: "https://en.wikipedia.org/wiki/Tube_map")!)],
            photo: Photo(
                file: "colour-tube-map",
                credit: Credit(
                    author: "Laura Chouette", link: URL(string: "https://unsplash.com/photos/text-FZS9kYXpH0I"), licence: "Unsplash License")))

        return Topic(
            chapter: .colour,
            opening: "One thing leads.",
            status: "draft 7",
            realThings: [kits, tube],
            learnings: [
                Learning(lesson: "Owners can have their own colours if the roles are checked to stay distinguishable each time.", from: kits),
                Learning(lesson: "Colour is identity only for a few things; unlimited things need a name and a form.", from: tube),
            ],
            inTurgai: [
                Section(
                    label: "Design proposal",
                    body: Proposals([
                        "Add the check: after an owner changes colours, the roles are tested to still differ, and an alternative is offered.",
                        "A thing’s identity is its name and face form, not a colour.",
                    ])),
                Section(label: "The brand plan’s six roles, and the colour we already have for each", body: ColourRoles()),
                Section(
                    label: "The brand plan’s rules for colour",
                    body: HTMLGroup {
                        Quotes([
                            "“Use a quiet light or dark base with vibrant accents.”",
                            "“Choose one dominant accent for a composition and use a second only when it contributes.”",
                            "“Maintain consistent action and status meanings across the application.”",
                            "“Light mode can carry daylight and an open horizon; dark mode can carry distance and the warmth of something present within it.”",
                            "“Warm steppe colors may appear as supporting tones where they suit the composition.”",
                            "“Keep the energy in both light and dark themes. Select text and background pairs for contrast; do not assume a vibrant color is readable as small text.”",
                        ])
                        Foot("From the Turgai brand and typography plan.")
                    }),
                Section(
                    label: "The principles that colour has to serve",
                    body: HTMLGroup {
                        Quotes([
                            ("“One thing leads. Give it room and make it bold.”", "It’s clear"),
                            ("“Show what matters now. Put the rest away, within reach.”", "It’s clear"),
                            (
                                "“Every thing is itself: its own name and its own state. You can tell things apart at a glance.”",
                                "Ask for it. Keep it."
                            ),
                            ("“Keep what they shaped. One person’s looks like no one else’s.”", "It’s yours"),
                            ("“It comes to you when the decision is yours, and you can step in at any moment.”", "It works with you"),
                        ])
                        Foot("From Turgai’s design principles.")
                    }),
                Section(label: "The palette, as defined", body: PaletteGroups()),
                Section(
                    label: "What this changes in what we build",
                    body: Rules([
                        (
                            "Roles, not colours",
                            "A maker picks a role (canvas, ink, signal, supporting, secondary, status), never a colour: the roles are the brand plan’s."
                        ),
                        (
                            "One signal",
                            "The yellow is the signal: the thing that leads, or the primary action. One dominant accent per screen; the cobalt only when it adds something (brand plan)."
                        ),
                        ("Status is for status", "Red, amber and green only say error, warning and success, always with a word or a sign (brand plan)."),
                        ("Quiet base", "Most of every screen is paper or ink; things are white or a dark surface unless they lead."),
                        ("Readable pairs", "Words on a colour are checked for contrast; vibrant colours are not used for small text (brand plan)."),
                        ("An owner’s colours", "An owner may replace the colours; the roles stay (It’s yours). The film’s two owners’ sets are examples."),
                        (
                            "Taken from the owner’s photo",
                            "The one place where no role is picked: words over the owner’s own photo (the lock screen, the wallpaper). The system computes the big line’s colour from the photo by one rule, every time the photo, the device or the words change: the photo’s main colours at their own hue and strength, made light or dark until they read under the letters. The small words take a second colour from the same photo (Pictures). Nobody picks it by hand; the owner can change it."
                        ),
                    ])),
                Section(label: "Filled widgets in these colours", body: FilledWidgets()),
            ],
            open: [
                Section(
                    label: "What neither says yet",
                    body: Quotes(
                        [
                            "Whether a thing has a colour of its own. “Tell things apart at a glance” and “one dominant accent” pull in different directions.",
                            "What an owner may change: the accents, or the whole set, as the film’s two owners have.",
                            "Vivid violet. The plan names it as a direction; the palette has none.",
                            "Salmon, mint and the lighter and darker steps: the plan gives them no role.",
                            "The token called “signal” is the red. The plan’s Signal role is filled by the yellow.",
                        ], plain: true)),
                Section(
                    label: "Looked for and not found",
                    body: Statements(
                        ["Which shape goes with each safety colour: not in the text read.", "How Braun used colour: nothing read."], regular: true)),
            ],
            readings: ["Turgai brand and typography plan", "Turgai design tokens"]
        )
    }
}

/// The brand plan's six roles, each with the colours the project already has for it.
private struct ColourRoles: HTML {
    static let roles: [(name: String, says: String, swatches: [TokenSwatch])] = [
        (
            "Canvas", "“A neutral or lightly sky-tinted background that gives content room.”",
            [
                TokenSwatch(token: "paper-100", colour: Tokens.paper100, note: "light"),
                TokenSwatch(token: "ink-900", colour: Tokens.ink900, note: "dark"),
            ]
        ),
        (
            "Ink", "“Deep blue-gray or near-black text in light mode, with a readable light equivalent in dark mode.”",
            [
                TokenSwatch(token: "ink-800", colour: Tokens.ink800, note: "on light"),
                TokenSwatch(token: "white", colour: Tokens.white, note: "on dark"),
            ]
        ),
        (
            "Signal", "“A saturated color for focal points, primary actions, and selected geometric forms.”",
            [TokenSwatch(token: "yellow-500", colour: Tokens.yellow500)]
        ),
        (
            "Supporting color", "“An optional second accent that gives a composition contrast.”",
            [TokenSwatch(token: "cobalt-500", colour: Tokens.cobalt500)]
        ),
        (
            "Secondary text and rules", "“Readable neutrals that organize information without competing with the focal point.”",
            [
                TokenSwatch(token: "ink-500", colour: Tokens.ink500), TokenSwatch(token: "ink-400", colour: Tokens.ink400),
                TokenSwatch(token: "ink-300", colour: Tokens.ink300),
            ]
        ),
        (
            "Status", "“Consistent colors for errors, warnings, and success, supported by words or symbols.”",
            [
                TokenSwatch(token: "signal-500", colour: Tokens.signal500, note: "error"),
                TokenSwatch(token: "key-warning", colour: Tokens.keyWarning, note: "warning"),
                TokenSwatch(token: "green-500", colour: Tokens.green500, note: "success"),
            ]
        ),
    ]

    var body: some HTML {
        div(.class("roles")) {
            for role in Self.roles {
                div {
                    h3 { role.name }
                    p { role.says }
                }
                div(.class("sws")) { for swatch in role.swatches { swatch } }
            }
        }
        Foot("The role names and descriptions are quoted from the Turgai brand and typography plan. The colours are the existing ones.")
    }
}

/// Every colour the tokens define, in its family.
private struct PaletteGroups: HTML {
    static let groups: [(name: String, says: String, swatches: [(String, String)])] = [
        (
            "Paper", "The warm light ground and its steps.",
            [("paper-100", Tokens.paper100), ("paper-200", Tokens.paper200), ("paper-300", Tokens.paper300), ("paper-400", Tokens.paper400)]
        ),
        (
            "Ink", "The dark ground, surfaces on it, and greys for quieter words.",
            [
                ("ink-950", Tokens.ink950), ("ink-900", Tokens.ink900), ("ink-800", Tokens.ink800), ("ink-700", Tokens.ink700),
                ("ink-600", Tokens.ink600), ("ink-500", Tokens.ink500), ("ink-400", Tokens.ink400), ("ink-300", Tokens.ink300),
            ]
        ),
        ("Yellow", "The main accent. The highlight.", [("yellow-300", Tokens.yellow300), ("yellow-500", Tokens.yellow500), ("yellow-700", Tokens.yellow700)]),
        ("Cobalt", "The second accent.", [("cobalt-300", Tokens.cobalt300), ("cobalt-500", Tokens.cobalt500), ("cobalt-700", Tokens.cobalt700)]),
        (
            "Signal and salmon", "Red for alerts; salmon as its soft form.",
            [("signal-200", Tokens.signal200), ("signal-300", Tokens.signal300), ("signal-500", Tokens.signal500), ("signal-700", Tokens.signal700)]
        ),
        ("Green and mint", "", [("green-200", Tokens.green200), ("green-500", Tokens.green500), ("mint-400", Tokens.mint400)]),
        (
            "The device", "The body, and the orange camera button: the one colour the hardware has.",
            [
                ("device-body", Tokens.deviceBody), ("device-edge", Tokens.deviceEdge), ("device-button", Tokens.deviceButton),
                ("device-shutter", Tokens.deviceShutter),
            ]
        ),
        (
            "Companion accents", "The looks an owner can give the companion.",
            [
                ("accent-lime", Tokens.accentLime), ("accent-silver", Tokens.accentSilver), ("accent-orange", Tokens.accentOrange),
                ("accent-mint", Tokens.accentMint), ("accent-gold", Tokens.accentGold),
            ]
        ),
    ]

    var body: some HTML {
        div(.class("grp")) {
            for group in Self.groups {
                div {
                    h3 { group.name }
                    p { group.says }
                }
                div(.class("sws")) { for (token, colour) in group.swatches { TokenSwatch(token: token, colour: colour) } }
            }
        }
        Foot(
            "Read from the tokens when this page is built. The names are the token names. The owners’ sets from the film (the metalhead’s reds, the nerd’s greens) are also in that file and not shown here."
        )
    }
}

/// The same five widgets on a board, in three of the palette's arrangements.
private struct FilledWidgets: HTML {
    struct Widget {
        let value: String, label: String, width: Double, height: Double
    }
    struct Board {
        let title: String, says: String, ground: String, fills: [String]
    }

    static let widgets = [
        Widget(value: "Stays in Garmisch", label: "3 places from €140", width: 343, height: 190),
        Widget(value: "12 min", label: "Train to Central", width: 343, height: 120),
        Widget(value: "3 to buy", label: "Shopping", width: 165.5, height: 150),
        Widget(value: "Rest", label: "Workout", width: 165.5, height: 150),
        Widget(value: "Anna · 34 today", label: "", width: 343, height: 77),
    ]
    static let boards = [
        Board(
            title: "Dark, as in the renders", says: "Dark surfaces for most, yellow and cobalt for two, paper for one.", ground: Tokens.ink900,
            fills: [Tokens.ink700, Tokens.yellow500, Tokens.ink700, Tokens.cobalt500, Tokens.paper100]),
        Board(
            title: "Light", says: "White for most, the same yellow and cobalt, ink for one.", ground: Tokens.paper200,
            fills: [Tokens.white, Tokens.yellow500, Tokens.white, Tokens.cobalt500, Tokens.ink800]),
        Board(
            title: "Dark, with salmon", says: "A third colour, as the old Workout marks used.", ground: Tokens.ink900,
            fills: [Tokens.ink700, Tokens.yellow500, Tokens.signal300, Tokens.ink700, Tokens.cobalt500]),
    ]

    var body: some HTML {
        div(.class("set")) {
            for board in Self.boards {
                figure {
                    div(.class("bd"), .style("background:\(board.ground)")) {
                        for (widget, fill) in zip(Self.widgets, board.fills) {
                            div(
                                .class("wd"),
                                .style(
                                    "width:\(widget.width.cssNumber)px;height:\(widget.height.cssNumber)px;background:\(fill);color:\(Tokens.text(on: fill))"
                                )
                            ) {
                                b { widget.value }
                                small { widget.label }
                            }
                        }
                    }
                    figcaption {
                        b { board.title }
                        board.says
                    }
                }
            }
        }
        Foot(
            "The same five filled shapes as before, now in the existing colours, placed the way the renders do it: most widgets on a neutral surface, and one or two in yellow or cobalt."
        )
    }
}

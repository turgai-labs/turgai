import Elementary
import Foundation

extension Topic {
    static var controls: Topic {
        let calculator = RealThing(
            name: "The Braun ET 66 calculator",
            teaches: "One key is yellow: the one that gives the result. Every other key is quiet, and told apart by a darker or lighter tone.",
            fact:
                "The “ET 66 calculator, 1987, by Dietrich Lubs for Braun”. Rams: good design “clarifies the product’s structure … At best, it is self-explanatory” (Vitsœ: Good design). Which key has which colour is read from the photo.",
            sources: [Link(title: "Vitsœ: Good design", url: URL(string: "https://www.vitsoe.com/gb/about/good-design")!)],
            photo: Photo(
                file: "controls-braun-et66",
                credit: Credit(
                    author: "Kippelboy",
                    link: URL(string: "https://commons.wikimedia.org/wiki/File:Dieter_Rams_i_Dieter_Lubs-_Calculator_Braun_ET66-1987.dhub.jpg"),
                    licence: "CC BY-SA 3.0 (cropped)")))
        let keyboard = RealThing(
            name: "The NeXT keyboard",
            teaches: "Power, louder, quieter, brighter, dimmer: all are keys under your hand. The machine itself has no switch and no light.",
            fact:
                "“A key on the keyboard switches the system’s power on or off so you don’t have to touch the main unit at all.” On the cube, “There are no switches, and no indicator lights.” (Byte, November 1988: The NeXT Computer).",
            sources: [
                Link(title: "Byte, page 2", url: URL(string: "https://simson.net/ref/next2/byte_article_page_2.htm")!),
                Link(title: "Byte, page 5", url: URL(string: "https://simson.net/ref/next2/byte_article_page_5.htm")!),
                Link(title: "NeXT brochure", url: URL(string: "https://simson.net/ref/NeXT/brochure_systeml.htm")!),
            ],
            photo: Photo(
                file: "controls-next-keyboard",
                credit: Credit(
                    author: "DiFronzo", link: URL(string: "https://commons.wikimedia.org/wiki/File:NeXTstation_keyboard.jpg"),
                    licence: "CC BY 2.0 (cropped)")))
        let fitts = AlsoRead(
            name: "Fitts’s law",
            text:
                "Fitts’s law: the time to reach a target “is a function of the ratio between the distance to the target and the width of the target” (Wikipedia: Fitts’s law).",
            sources: [Link(title: "Fitts’s law", url: URL(string: "https://en.wikipedia.org/wiki/Fitts%27s_law")!)])

        return Topic(
            chapter: .controls,
            opening: "Within reach.",
            status: "draft 1",
            realThings: [calculator, keyboard],
            alsoRead: fitts,
            learnings: [
                Learning(lesson: "One control on the whole face takes the strong colour: the one that gives the result.", from: calculator),
                Learning(lesson: "The other controls are told apart by tone and by place, not by more colours.", from: calculator),
                Learning(lesson: "On and off have their own small signs (green and red), away from the keys.", from: calculator),
                Learning(
                    lesson: "The controls for the whole system sit in one place, under the hand. The machine itself carries none.", from: keyboard),
                Learning(lesson: "What you turn up and down comes as a pair: one key for more, one for less.", from: keyboard),
                Learning(lesson: "A target is reached faster the bigger and nearer it is (Fitts’s law)."),
            ],
            inTurgai: controlsInTurgai,
            open: [
                Section(
                    label: "Your calls",
                    body: Quotes(
                        [
                            "Yellow: one per screen (the new rule), or yellow for every selected and switched-on control (the old system). Five of the ten controls depend on this.",
                            "Week marks: keep “adjusted” as a fourth Patterns state, or drop it.",
                            "The keyboard is the system’s and is left as it is; not checked here.",
                        ], plain: true)),
                Section(
                    label: "Looked for and not found",
                    body: Statements(
                        [
                            "Why Braun gave the equals key its yellow: no page read says it. The lesson is read from the photo, and is my reading.",
                            "A physical fader or dial: nothing read.",
                            "Why NeXT put power on the keyboard: NeXT’s own pages do not say. The reason quoted is the Byte writers’ own.",
                            "The keyboard in the photo stood with a later NeXTstation. That it is the same keyboard as in 1988 is my reading.",
                        ], regular: true)),
            ],
            readings: ["Turgai’s earlier control designs"]
        )
    }

    private static var controlsInTurgai: [Section] {
        [
            Section(
                label: "Design proposal",
                body: Proposals([
                    "Reserve yellow for the main action. Show selection with a change in tone, a check mark or the position of a switch.",
                    "The primary action is also the largest and the nearest to the thumb.",
                    "The controls for the whole system live in one place on every Turgai device, at the key: on and off, louder and quieter, brighter and dimmer. A screen or a companion device carries none of its own.",
                ])),
            Section(
                label: "The design problem",
                body: p(.class("lead")) {
                    "One set of controls that every maker’s things and the companion use, so a control works and looks the same everywhere. The old design system already has them, in use on real screens. This page checks each one against the principles and the new basics, and changes only what conflicts."
                }),
        ]
            + OldControl.all.map { Section(label: $0.name, body: $0) }
            + [
                Section(label: "All of them", body: AllControls()),
                Section(
                    label: "What this changes in what we build",
                    body: Rules([
                        (
                            "The set",
                            "The old system’s controls, kept: buttons, chips, icon buttons, the object row, search, toggle, segmented, the list with a check. A maker uses these and nothing else."
                        ),
                        ("Pressable", "Every control can be pressed in an area of at least 44 pt, even where it looks smaller (Apple 44 pt)."),
                        (
                            "Two quiet buttons",
                            "Besides the primary, one quiet button (fill) and one outlined; Secondary and Paper are the same role in dark and light."
                        ),
                        ("Marks", "Week marks are the Patterns mark."),
                        ("Navigation", "The Board · Apps pill is replaced by the big words (Navigation)."),
                        ("Yellow", "The calculator suggests one yellow action per screen. The examples below explore how that affects selected controls."),
                    ])),
            ]
    }
}

/// What the check says about a part of a control.
private enum Verdict: String, CaseIterable {
    case keep = "Keep", change = "Change", yourCall = "Trade-off", replaced = "Replaced"

    var colour: String {
        switch self {
        case .keep: Tokens.green500
        case .change: Tokens.cobalt500
        case .yourCall: Tokens.yellow500
        case .replaced: Tokens.ink500
        }
    }
}

/// A control from the old design system, as it was drawn there, with what the check says about each part of it.
private struct OldControl: HTML {
    let name: String
    let picture: String
    let verdicts: [(Verdict, String)]

    /// The strongest verdict: one that needs a call, then a change, then keep.
    var overall: Verdict {
        if verdicts.count == 1 { return verdicts[0].0 }
        for verdict in [Verdict.yourCall, .change] where verdicts.contains(where: { $0.0 == verdict }) { return verdict }
        return .keep
    }

    static let all = [
        OldControl(
            name: "Buttons", picture: "buttons",
            verdicts: [
                (.keep, "Round ends, the primary in yellow: the Signal role, one that leads (Colour, Shape)."),
                (.change, "Small buttons are 36 pt high: keep the look, make the area you can press 44 pt (Apple 44 pt)."),
                (.change, "Secondary, Paper and Ghost: one quiet role in dark and light, plus Ghost as the outlined one. Three names for two jobs."),
                (.change, "Use Geist for button labels, as in the Type chapter."),
            ]),
        OldControl(
            name: "Chips", picture: "chips",
            verdicts: [
                (.keep, "Round ends; default and paper as before."),
                (.yourCall, "Selected is yellow. With “one yellow per screen”, a selected chip and a yellow button cannot share a screen."),
            ]),
        OldControl(
            name: "Icon buttons", picture: "chips",
            verdicts: [
                (.keep, "Ring, filled and paper forms; signs from the existing icon set (Icons)."),
                (.change, "40 pt: make the area you can press 44 pt."), (.yourCall, "The yellow “+” competes with a yellow primary button."),
            ]),
        OldControl(
            name: "Week marks", picture: "weekmarks",
            verdicts: [
                (
                    .change,
                    "Use circles for the week so the marks are easy to tell apart from checkboxes. Fill completed days, leave upcoming days open and mark today in yellow."
                ),
                (.yourCall, "“Adjusted” (salmon) has no place in Patterns yet: keep it as a fourth state, or drop it."),
            ]),
        OldControl(
            name: "Object row", picture: "row",
            verdicts: [
                (
                    .keep,
                    "Sign, name, what it is, its value, a chevron: “its own name and its own state”, and how it stands without opening it (principles)."
                )
            ]),
        OldControl(
            name: "Search", picture: "search",
            verdicts: [(.keep, "Round ends, the search sign, and the microphone: “by hand or by asking” (It’s yours).")]),
        OldControl(
            name: "Toggle", picture: "toggle",
            verdicts: [
                (.keep, "Shape and size."),
                (
                    .yourCall,
                    "On is yellow. The old Private & safe screen has two yellow toggles at once: against “one yellow per screen” and Braun’s colour only where it signals. On could be ink instead."
                ),
            ]),
        OldControl(
            name: "Segmented", picture: "seg", verdicts: [(.keep, "A sunken track, the chosen one raised (Layers: the wall height).")]),
        OldControl(
            name: "Choosing from a list", picture: "listcheck",
            verdicts: [
                (.keep, "Rows with a sign, a name and a line, the chosen one checked."),
                (.yourCall, "The chosen row has a yellow play button and a yellow check: two yellows for one choice."),
            ]),
        OldControl(
            name: "Board · Apps pill", picture: "navpill",
            verdicts: [(.replaced, "By Navigation: the two big words on the phone, the bar on tablet and PC.")]),
    ]

    var body: some HTML {
        div(.class("old")) {
            figure {
                ConceptImage(file: "controls-old-\(picture)", fallback: "png")
                figcaption { "The old design system" }
            }
            div {
                for (verdict, text) in verdicts {
                    div(.class("verdict")) {
                        b(.style("border-left-color:\(verdict.colour)")) { verdict.rawValue }
                        span { text }
                    }
                }
            }
        }
    }
}

private struct AllControls: HTML {
    var body: some HTML {
        div(.class("all")) {
            for control in OldControl.all {
                h3 { control.name }
                p {
                    let named = Verdict.allCases.filter { verdict in control.verdicts.contains { $0.0 == verdict } }
                    b(.style("border-left-color:\(control.overall.colour)")) { named.map(\.rawValue).joined(separator: ", ") }
                }
            }
        }
    }
}

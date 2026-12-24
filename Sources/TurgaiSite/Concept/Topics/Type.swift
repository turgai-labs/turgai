import Elementary
import Foundation

extension Topic {
    static var type: Topic {
        get throws {
            let underground = RealThing(
                name: "The London Underground’s lettering",
                teaches: "One face for everything, from a station sign to a poster. Many writers, one voice, and you know who is speaking.",
                fact:
                    "Commissioned in 1913 by Frank Pick “as part of his plan to strengthen the company’s corporate identity”. Today it is “the one-fits-all standard font for virtually every application” (Wikipedia: Johnston).",
                sources: [Link(title: "Johnston (typeface)", url: URL(string: "https://en.wikipedia.org/wiki/Johnston_(typeface)")!)],
                photo: Photo(
                    file: "type-underground-sign",
                    credit: Credit(
                        author: "Kyle Bushnell",
                        link: URL(string: "https://unsplash.com/photos/a-red-and-white-sign-on-the-side-of-a-building-AUFWB3OC7M8"),
                        licence: "Unsplash License")))
            let clock = RealThing(
                name: "A digital clock at night",
                teaches: "Four digits in fixed places, in one line that never moves as the time changes.",
                fact: "“most digital clocks use a seven-segment LED, VFD, or LCD for each of the four digits” (Wikipedia: Digital clock).",
                sources: [Link(title: "Digital clock", url: URL(string: "https://en.wikipedia.org/wiki/Digital_clock")!)],
                photo: Photo(file: "type-clock-night", credit: Credit(author: "Hadi Samadzad", link: nil, licence: "Unsplash")))
            let tatar = AlsoRead(
                name: "The Tatar alphabets",
                text:
                    "Tatar in Cyrillic “requires the Russian alphabet plus 6 extra letters: Әә, Өө, Үү, Җҗ, Ңң, Һһ”, and “Three scripts are currently used for the Tatar language” (Wikipedia: Tatar alphabets).",
                sources: [Link(title: "Tatar alphabet", url: URL(string: "https://en.wikipedia.org/wiki/Tatar_alphabet")!)])

            return Topic(
                chapter: .type,
                opening: "The time, at a glance.",
                status: "draft 3",
                realThings: [underground, clock],
                alsoRead: tatar,
                learnings: [
                    Learning(lesson: "One face for everything makes many writers one voice.", from: underground),
                    Learning(lesson: "The face can also say who is speaking; ours does not yet.", from: underground),
                    Learning(lesson: "“Has Cyrillic” is not enough for Tatar: six more letters, and a Latin script too.", from: tatar),
                    Learning(lesson: "Figures that change in place keep the line still (the digital clock, below)."),
                    Learning(
                        lesson:
                            "Few sizes with big jumps: among 200 winning posters, hierarchy comes from scale, not from many steps (Pictures, our count)."
                    ),
                ],
                inTurgai: try typeInTurgai,
                open: [
                    Section(
                        label: "Not decided",
                        body: Quotes(
                            [
                                "Labels: the kept rule writes them in capitals, the plan asks for sentence case in the interface.",
                                "Code: no monospace is chosen. The pages fall back to the system’s.",
                                "Brand display: the plan asks to explore heavy or condensed type; we have one bold weight.",
                                "One typeface for everything, where the plan suggests a system font for body text.",
                                "The big numbers in the design system: the clock is now the display size; the calendar day still has no role.",
                                "The reading distances behind “one scale” (35 cm phone, 45 cm tablet, 65 cm PC, 1–2 m home device) are assumptions, not measured; the home device’s x 1.45 matches the phone only up to about 70 cm.",
                                "Whether 128 also serves the brand display (the plan’s “strongest scale”), or brand moments get their own.",
                                "Two typefaces: Archivo for the glance line, Geist for everything else. Archivo’s Tatar letters are not checked; it sets digits only, so it does not need them yet.",
                                "Explored, not chosen: weight that follows the day, a yellow colon, minutes small and raised, two weights in one line, Geist stretched taller (its horizontals thicken). Stretching was dropped for a real condensed face.",
                                "The type on the key’s own small screen.",
                                "The Tatar words here need checking by a Tatar speaker. The reading distance behind the smallest size is from memory, not checked.",
                            ], plain: true)),
                    Section(
                        label: "Looked for and not found",
                        body: Statements(
                            [
                                "How a newspaper’s named styles work for many writers: not researched.",
                                "How road sign letter sizes follow reading distance: found only in a summary, not read.",
                                "A definition of tabular figures: not on the page read.",
                                "A free photo of a British road sign.",
                            ], regular: true)),
                ],
                readings: ["Turgai brand and typography plan"]
            )
        }
    }

    private static var typeInTurgai: [Section] {
        get throws {
            [
                Section(
                    label: "Design proposal",
                    body: Proposals([
                        "Decide how the system’s own words are told from a maker’s or the companion’s.",
                        "Test Tatar in Latin letters, not only the six Cyrillic ones.",
                    ])),
                Section(
                    label: "What the brand plan says about type",
                    body: HTMLGroup {
                        Quotes([
                            "“Typography gives Turgai confidence through scale, weight, spacing, and placement.”",
                            "“Explore an assertive sans serif for brand statements, including heavy or condensed directions.”",
                            "“Use a readable system font for body text, labels, and controls, with a monospace face for code.”",
                            "“A display face should earn its place through recognizable character and reliable language support.”",
                            "“Use sentence case in the interface. Short poster statements may use capitals when the composition benefits.”",
                            "“Essential text must remain complete and readable; reserve cropping for decorative type or shapes.”",
                        ])
                        Foot("From the Turgai brand and typography plan.")
                    }),
                Section(
                    label: "The principles that type has to serve",
                    body: HTMLGroup {
                        Quotes([
                            ("“One thing leads. Give it room and make it bold.”", "It’s clear"),
                            (
                                "“Every thing is itself: its own name and its own state. You can tell things apart at a glance.”",
                                "Ask for it. Keep it."
                            ),
                            ("“Say what a thing really does. A shopping list can stay a shopping list.”", "Ask for it. Keep it."),
                            ("“The companion and the person use the same things and the same actions.”", "Little things, big possibilities"),
                        ])
                        Foot("From Turgai’s design principles.")
                    }),
                Section(label: "The eight roles", body: TypeRoles()),
                Section(label: "Tatar", body: TatarSamples()),
                Section(label: "On a thing", body: OnAThing()),
                Section(label: "Display · 128", body: try DisplaySize()),
                Section(
                    label: "The glance line · Archivo",
                    body: WideFigure(
                        file: "type-glance-archivo",
                        title: "Archivo at width 62 / 72 / 85 / 100 % and weight 600 / 800 / 900, tabular, filling the line",
                        text:
                            "Its tabular 1 has a foot, so 11:11 has an even rhythm and the line never moves. At 62 % the cap height is 139–156 pt, 1.5–1.7 × Geist’s 91. Chosen: 800, tracking −0.05, between 62 % and 72 %. Why Archivo: of the 34 candidates it narrows furthest (62 %) with weight 900 and tabular figures; Noto Sans narrows as far and has Tatar but is neutral; Mona and Hubot Sans narrow only to 75 %."
                    )),
                Section(label: "One scale on every device", body: try OneScale()),
                Section(
                    label: "What this changes in what we build",
                    body: Rules([
                        ("Design tokens", "Its twenty type styles, named after another system’s, become the eight roles. Nothing else gets a size."),
                        (
                            "The typeface",
                            "The proposed type system uses Geist for everyday text and Archivo for large numbers you read at a glance."
                        ),
                        (
                            "Big and small",
                            "Two levels, with nothing between: the brand size (68) for the navigation words and for the one value that leads; everything else small. Hierarchy comes from the contrast, as on a poster (brand plan: “strong differences in scale”)."
                        ),
                        (
                            "Display",
                            "One more size, 128, above the brand size and only for a screen you glance at: the one thing that leads there (a thing in its moment, a picture made of type). The system sets it; a maker never does."
                        ),
                        (
                            "The glance line",
                            "The lock screen’s clock is set in Archivo 800, narrowed to 62–72 %, with tabular figures and tracking −0.05, filling the line from margin to margin. Narrower is taller; how narrow is set per photo (Adapting). Digits only: words stay in Geist."
                        ),
                        (
                            "Figures",
                            "Numbers that change in place (the clock, a timer, a count) use tabular figures, so the line never moves as they change. Archivo’s tabular 1 has a foot and fills its cell; Geist’s leaves a hole beside every 1."
                        ),
                        (
                            "One scale on every device",
                            "Phone, tablet and PC use the same sizes: a PC point is bigger and further away, and the two roughly cancel. The home device, read from across a room, shows the phone’s column enlarged to its width (x 1.45), so every size grows together."
                        ),
                        (
                            "Navigation words",
                            "On a phone, Board and Apps appear at 68 pt. The current title is bright. Part of the other title peeks in from the edge to suggest a swipe."
                        ),
                        (
                            "Widgets",
                            "A widget uses three roles at most: its label, one line that leads, and metadata. The value that matters takes the brand size (68) when it is the thing that leads, the page-title size otherwise."
                        ),
                        ("The companion", "Writes into the same roles as everyone else. It has no type of its own."),
                        ("Things made at runtime", "A maker chooses roles, never sizes, so a thing from any maker reads like the rest."),
                    ])),
            ]
        }
    }
}

/// The brand plan's roles, each with its words, the step that fills it, and a line set in it.
private struct TypeRoles: HTML {
    static let roles: [(role: String, says: String, step: TypeStep, filled: String, sample: String, quiet: Bool)] = [
        ("Brand display", "“Short statements and major brand moments, with the strongest scale and weight.”", .hero, "Hero · 68 pt · bold", "Ask for it. Keep it.", false),
        ("Page title", "“A clear statement of the screen’s purpose.”", .headline, "Headline · 34 pt · bold", "Trip to Garmisch", false),
        ("Section title", "“A major group of related content.”", .title, "Title · 24 pt · regular", "The train", false),
        ("Body", "“Descriptions and entered values.”", .text, "Text · 17 pt · regular", "Leaves at 17:02 from platform 2.", false),
        ("Label", "“The name of a field or control.”", .sign, "Sign · 14 pt · bold", "SEATS", false),
        ("Helper", "“Instructions that explain a choice.”", .small, "Small · 14 pt · regular", "Window seats, unless you say otherwise.", true),
        ("Metadata", "“Secondary facts such as status or filename.”", .small, "Small · 14 pt · regular", "Changed by the companion · 16:40", true),
        ("Code", "“Scripts, URLs, headers, and variables.”", .code, "Not chosen yet", "turgai://trip/garmisch", false),
    ]

    var body: some HTML {
        div(.class("roles")) {
            for role in Self.roles {
                h3 { role.role }
                div(.class("d")) {
                    role.says
                    b { role.filled }
                }
                div(.style("\(role.step.css);color:\(role.quiet ? "var(--sheet-quiet)" : "currentColor")")) { role.sample }
            }
        }
        Foot(
            "Role names and descriptions are quoted from the Turgai brand and typography plan. This example maps the eight roles to five sizes of Geist (68, 34, 24, 17 and 14 pt) in two weights. Helper text and metadata share 14 pt regular."
        )
    }
}

/// The six letters Tatar adds to Cyrillic, and some words, at the roles' sizes.
private struct TatarSamples: HTML {
    static let samples: [(caption: String, step: TypeStep, text: String)] = [
        ("The twelve letters, bold", .headline, "Әә Өө Үү Җҗ Ңң Һһ"),
        ("The twelve letters, regular", .title, "Әә Өө Үү Җҗ Ңң Һһ"),
        ("Words, at the page-title size", .headline, "Сәлам! Рәхмәт."),
        ("Words, at the text size", .text, "Хәерле иртә. Әйе, рәхмәт."),
        ("Label, in capitals", .sign, "ҮТӘЛДЕ · ӘЙЕ"),
        ("Small", .small, "Сәлам · 16:40"),
    ]

    var body: some HTML {
        div(.class("ta")) {
            for sample in Self.samples {
                div {
                    small { sample.caption }
                    div(.style(sample.step.css)) { sample.text }
                }
            }
        }
        Foot(
            "The plan: “Test English and Tatar/Cyrillic content, including ә, ө, ү, җ, ң, and һ.” Geist has all twelve letters, checked in the font file. Of the 34 candidate fonts in the project, these also have them: Commissioner, Fira Sans, Golos Text, IBM Plex Sans, Inter Tight, Libre Franklin, Noto Sans, Onest, Open Sans, Source Sans 3. The words are common ones and still need checking by a Tatar speaker."
        )
    }
}

/// An opened thing and two widgets at true size, each line tagged with its role.
private struct OnAThing: HTML {
    /// A line on the opened thing: its step, its words, its role's name, and the room under it.
    static let lines: [(step: TypeStep, text: String, role: String, quiet: Bool, after: Double)] = [
        (.headline, "Trip to Garmisch", "Page title", false, 4),
        (.small, "Changed by the companion · 16:40", "Metadata", true, 24),
        (.title, "The train", "Section title", false, 8),
        (.text, "Leaves at 17:02 from platform 2.", "Body", false, 20),
        (.sign, "SEATS", "Label", false, 2),
        (.text, "Two, by the window", "Body", false, 2),
        (.small, "Window seats, unless you say otherwise.", "Helper", true, 20),
        (.code, "turgai://trip/garmisch", "Code", true, 0),
    ]

    var body: some HTML {
        div(.class("set")) {
            div(.class("scr")) {
                for line in Self.lines {
                    div(.style("\(line.step.css);color:\(line.quiet ? Tokens.ink500 : Tokens.ink800);margin-bottom:\(line.after.cssNumber)px")) {
                        line.text
                        i(.class("tag")) { line.role }
                    }
                }
            }
            div(.class("stage")) {
                TaggedWidget(
                    width: 343, height: 165.5, fill: Tokens.yellow500,
                    label: ("WORKOUT", "Label"), value: ("Rest for 3 days", "Page title"), meta: ("3 of 7 this week", "Metadata"))
                TaggedWidget(width: 165.5, height: 165.5, fill: Tokens.white, label: ("TRAIN", nil), value: ("12 min", nil), meta: ("17:02 · platform 2", nil))
            }
        }
        Foot(
            "An opened thing and two widgets at true size. Each line is tagged with its role on the opened thing; the widgets use the same roles. The trip and its wording are made up."
        )
    }
}

/// A widget at true size: a label, one line that leads, and metadata at the foot, each tagged with its role if given.
private struct TaggedWidget: HTML {
    let width: Double
    let height: Double
    let fill: String
    let label: (text: String, role: String?)
    let value: (text: String, role: String?)
    let meta: (text: String, role: String?)

    var body: some HTML {
        div(.class("wd"), .style("width:\(width.cssNumber)px;height:\(height.cssNumber)px;background:\(fill)")) {
            div(.style("\(TypeStep.sign.css);opacity:.75")) {
                label.text
                if let role = label.role { i(.class("tag")) { role } }
            }
            div(.style("\(TypeStep.headline.css);margin-top:4px")) {
                value.text
                if let role = value.role { i(.class("tag")) { role } }
            }
            div(.style("\(TypeStep.small.css);margin-top:auto;opacity:.75")) {
                meta.text
                if let role = meta.role { i(.class("tag")) { role } }
            }
        }
    }
}

/// The display size: "00:00" from margin to margin of the phone's column, then the two lock screens it sets.
private struct DisplaySize: HTML {
    let clock: LockScreen
    let thing: LockScreen

    init() throws {
        clock = try LockScreen(
            device: .phone,
            backdrop: LockScreen.Backdrop(file: "lock-valley", cutout: "lock-valley-front", ink: "#143143", clockInk: "#011D2E"),
            lead: .clock("16:42", stretch: 62), lines: ["Wednesday 25 November", "Train in 32 min · rest day"], shownWidth: 270)
        thing = try LockScreen(
            device: .phone,
            backdrop: LockScreen.Backdrop(file: "lock-eibsee", ink: "#25312E", clockInk: "#0E1916"),
            lead: .thing(name: "Train to Garmisch", value: "12 min", progress: .bar(0.4)),
            lines: ["Wednesday 25 November", "Platform 2 · leaves 17:02"], status: "16:42", shownWidth: 270)
    }

    var body: some HTML {
        p(.class("lead")) {
            "One more size, only for the one thing that leads on a screen you glance at. It is the line “00:00” from margin to margin of the phone’s column (Geist Bold, tabular figures: 2.655 em; 343 ÷ 2.655 = 129, so 128)."
        }
        Figures {
            Figure(
                title: "On the phone’s column",
                text: "16 margins and 48 above (blue), as the Board’s header; the date line 16 under the baseline. Every time of day is the same width."
            ) {
                div(.class("col")) {
                    i(.class("g l")) {}
                    i(.class("g r")) {}
                    i(.class("t48")) {}
                    div(.class("cl")) { "16:42" }
                    div(.class("dt")) { "Wednesday 25 November" }
                }
            }
            Figure(
                title: "The lock screen", text: "The clock at 128; the subtitle at 24.",
                note: "Every part reads on this photo (measured on the letters; see Pictures)."
            ) { clock }
            Figure(
                title: "A thing in its moment", text: "Its value takes the clock’s size; a longer value gets smaller, never cut.",
                note: "Every part reads on this photo (measured on the letters; see Pictures)."
            ) { thing }
        }
    }
}

/// How big a point looks on each device, and the same column on the home device and a PC.
private struct OneScale: HTML {
    static let devices: [[String]] = [
        ["Phone 375 × 667, 5″", "0.17 mm", "35 cm", "0.92°"],
        ["Tablet 1180 × 820, ~11″", "0.19 mm", "45 cm", "0.84°"],
        ["PC 2560 × 1440, 27″", "0.23 mm", "65 cm", "0.70°"],
        ["Home device 544 × 544, 7″ square, x 1.45", "0.23 mm", "1–2 m", "0.65–0.33°"],
    ]
    let home: LockScreen
    let pc: LockScreen

    init() throws {
        let ridge = LockScreen.Backdrop(file: "lock-zugspitze-ridge", ink: "#232A2E", clockInk: "#10171B")
        let lines = ["Wednesday 25 November", "Train in 32 min · rest day"]
        home = try LockScreen(device: .home, backdrop: ridge, lead: .clock("16:42", stretch: 72), lines: lines, shownWidth: 326)
        pc = try LockScreen(device: .pc, backdrop: ridge, lead: .clock("16:42", stretch: 62), lines: lines, shownWidth: 410)
    }

    var body: some HTML {
        DataTable(head: ["Device", "1 pt is", "Read from (assumed)", "34 pt looks"], rows: Self.devices)
        p(.class("foot")) {
            "How big a size looks depends on the point’s real size and how far away you are. Phone, tablet and PC stay within about 25 % of each other, so they keep one scale. The home device is read from further: it shows the phone’s column enlarged to its width (544 ÷ 375 = 1.45), which matches the phone up to about 70 cm; further away only the display line reads well. The distances are assumptions; the point sizes are the project’s device sizes (the tablet’s 11″ is assumed too). "
            OwnerPhotos()
        }
        Figures {
            Figure(
                title: "Home device · 544 × 544", text: "The phone’s column at x 1.45: clock 186, subtitle 35.",
                note: "Every part reads on this photo (measured on the letters; see Pictures)."
            ) { home }
            Figure(
                title: "PC · 2560 × 1440", text: "The same column, same sizes, at the top left.",
                note: "Every part reads on this photo (measured on the letters; see Pictures)."
            ) { pc }
        }
    }
}

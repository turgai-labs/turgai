import Elementary
import Foundation

extension Topic {
    static var icons: Topic {
        let airport = RealThing(
            name: "Signs in an airport",
            teaches: "No words, and you know where to go. The set was collected from signs people already used, and each was rated.",
            fact:
                "For the 1974 set “the designers conducted an exhaustive survey of pictograms already in use around the world” and “rated these pictograms based on criteria such as their legibility”. It began with “34 meanings” (Wikipedia: DOT pictograms).",
            sources: [Link(title: "DOT pictograms", url: URL(string: "https://en.wikipedia.org/wiki/DOT_pictograms")!)],
            photo: Photo(
                file: "icons-airport-signs",
                credit: Credit(
                    author: "Markus Spiske", link: URL(string: "https://unsplash.com/photos/white-and-gray-concrete-building-EFfH1T4ALDc"),
                    licence: "Unsplash License"), focus: "top"))
        let iso = AlsoRead(
            name: "Public information symbols (ISO 7001)",
            text:
                "Public information symbols “have met the criteria for comprehensibility set up by the ISO” before they are accepted (Wikipedia: ISO 7001).",
            sources: [Link(title: "ISO 7001", url: URL(string: "https://en.wikipedia.org/wiki/ISO_7001")!)])

        return Topic(
            chapter: .icons,
            opening: "Without a word.",
            status: "draft 1",
            realThings: [airport],
            alsoRead: iso,
            learnings: [
                Learning(lesson: "A set that works starts from signs people already know, each one rated, and is small.", from: airport),
                Learning(lesson: "It is one set for everyone: free to use, so nobody draws their own.", from: airport),
                Learning(lesson: "A sign may stand without its word only after it has passed a test.", from: iso),
            ],
            inTurgai: iconsInTurgai,
            open: [
                Section(
                    label: "Not decided",
                    body: HTMLGroup {
                        Quotes(
                            [
                                "Which of the current signs pass a recognition test; none has been tested.",
                                "Whether the set follows the 45° and 90° rule; not yet checked sign by sign.",
                                "Whether some signs can go: a sign that always carries its word may not be needed at all.",
                                "How the companion’s key shows its states: signs, or its own look (companion identity).",
                            ], plain: true)
                        p(.class("foot")) {
                            "Read: "
                            for (index, (title, url)) in [
                                (
                                    "Smithsonian: Susan Kare",
                                    "https://www.smithsonianmag.com/innovation/how-susan-kare-designed-user-friendly-icons-for-first-macintosh-180973286/"
                                ),
                                ("Stanford: interview with Susan Kare", "https://web.stanford.edu/dept/SUL/sites/mac/primary/interviews/kare/trans.html"),
                                ("MoMA: Kare’s sketchbook", "https://www.moma.org/collection/works/188382"),
                                (
                                    "Smithsonian: Aicher’s pictograms",
                                    "https://www.smithsonianmag.com/innovation/this-graphic-artists-olympic-pictograms-changed-urban-design-forever-180978256/"
                                ),
                                ("Poster House: Munich 1972", "https://www.posterhouse.org/wp-content/uploads/2024/04/PH_Exh_Munich-Olympics_Archive.pdf"),
                                ("ISO 7001", "https://www.iso.org/standard/77442.html"),
                                ("NN/g: icon usability", "https://www.nngroup.com/articles/icon-usability/"),
                            ].enumerated() {
                                if index > 0 { " · " }
                                a(.href(url)) { title }
                            }
                            "."
                        }
                    }),
                Section(
                    label: "Looked for and not found",
                    body: Statements(
                        [
                            "Photos of Aicher’s and Kare’s own signs: none free to use was found, so they are described without a picture.",
                            "A study of misunderstood symbols (care labels): the page read has none.",
                            "The pass mark of the comprehension test: not on the page read.",
                        ], regular: true)),
            ],
            readings: ["Turgai icon set"]
        )
    }

    private static var iconsInTurgai: [Section] {
        [
            Section(
                label: "Design proposal",
                body: Proposals([
                    "Rate the \(IconSet.signs.count) signs, starting from what people already know, and cut the set; none has been tested.",
                    "A sign stands without its word only after a test.",
                ])),
            Section(
                label: "The question only Turgai has",
                body: HTMLGroup {
                    p(.class("lead")) {
                        "The same few signs are used by the system, by every maker’s things, and by the companion. How do they stay one family that people understand, when nobody checks each use?"
                    }
                    Quotes([
                        ("“Every thing says what it can do, and they all connect the same way.”", "Little things, big possibilities"),
                        ("“The companion and the person use the same things and the same actions.”", "Little things, big possibilities"),
                        ("“Say what a thing really does.”", "Ask for it. Keep it."),
                    ])
                }),
            Section(label: "What the project already has: \(IconSet.signs.count) signs", body: SignsWeHave()),
            Section(label: "Proposed: the grid we have, and five rules", body: SignGrid()),
            Section(label: "On things", body: SignsOnThings()),
            Section(
                label: "What this changes in what we build",
                body: Rules([
                    ("One set", "The \(IconSet.signs.count) signs shown here form a shared set for makers and the companion."),
                    ("With a word", "Every sign carries its word, except home and search."),
                    ("Grown carefully", "A new sign is drawn on the grid as a real object and joins only after people recognise it."),
                    ("App icons", "Not here: how an app shows itself is a separate question, for the Apps list."),
                ])),
        ]
    }
}

/// One of the project's signs, drawn at a size in ink.
struct Sign: HTML {
    let name: String
    var size = 32.0
    var ink = "currentColor"

    var body: some HTML {
        HTMLRaw(
            "<svg width=\"\(size.cssNumber)\" height=\"\(size.cssNumber)\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"\(ink)\" stroke-width=\"2\" stroke-linejoin=\"round\" stroke-linecap=\"round\">\(IconSet.shapes(name))</svg>"
        )
    }
}

/// The signs almost everyone recognises without a word (NN/g names these two).
private let recognised: Set<String> = ["home", "search"]

private struct SignsWeHave: HTML {
    var body: some HTML {
        div(.class("signs")) {
            for (name, _) in IconSet.signs {
                div(.class(recognised.contains(name) ? "sign known" : "sign")) {
                    Sign(name: name)
                    span { name }
                }
            }
        }
        Foot(
            "Drawn from the project’s icon set when this page is built: 24-unit grid, 2-unit line. Bold: the two NN/g names as recognised by almost everyone."
        )
    }
}

private struct SignGrid: HTML {
    static var paper: String {
        let lines = (1..<24).map { "<path d=\"M\($0) 0 V24 M0 \($0) H24\" stroke=\"\(Tokens.ink800)\" stroke-opacity=\".12\" stroke-width=\".04\"/>" }
            .joined()
        return
            "<svg width=\"288\" height=\"288\" viewBox=\"0 0 24 24\">\(lines)<rect x=\"2\" y=\"2\" width=\"20\" height=\"20\" fill=\"none\" stroke=\"\(Tokens.signal500)\" stroke-width=\".06\" stroke-dasharray=\".3 .3\"/></svg>"
    }

    var body: some HTML {
        div(.class("set grid-rules")) {
            Figure(title: "The grid we have", text: "24 units, a 2-unit line, round joins. The dashed square: 2 units clear.") {
                div(.class("paper")) {
                    HTMLRaw(Self.paper)
                    Sign(name: "train", size: 288)
                }
            }
            Quotes(
                [
                    "Keep the grid and the line the project already has: 24 units, 2 units.",
                    "Draw each sign as the real object it stands for, seen straight on (Kare).",
                    "Straight lines only at 0°, 45° and 90° (Aicher). Not yet checked against the set.",
                    "One set, owned by the system. Makers and the companion use it; they never draw their own signs.",
                    "A sign joins the set only after a comprehension test, as ISO does.",
                ], plain: true)
        }
    }
}

private struct SignsOnThings: HTML {
    var body: some HTML {
        div(.class("set")) {
            Figure(title: "With their word", text: "Every sign but the few universal ones carries its word.") {
                div(.class("signed")) {
                    for name in ["undo", "mic", "lock", "bell", "settings", "history"] {
                        div(.class("signed-row")) {
                            Sign(name: name, size: 24)
                            span { name.prefix(1).uppercased() + name.dropFirst() }
                        }
                    }
                }
            }
            Figure(title: "Alone", text: "Only the signs almost everyone recognises.") {
                div(.class("alone")) {
                    Sign(name: "home", size: 24)
                    Sign(name: "search", size: 24)
                    span { "home and search alone" }
                }
            }
        }
    }
}

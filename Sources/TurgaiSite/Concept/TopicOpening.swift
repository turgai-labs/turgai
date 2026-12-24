import Elementary

struct TopicOpening: HTML {
    let topic: Topic

    var body: some HTML {
        h2(.class("big chapter-opening")) { topic.opening }
        switch topic.chapter {
        case .type:
            p(.class("chapter-time")) { "16:42" }
        case .colour:
            div(.class("chapter-signal"), .init(name: "aria-hidden", value: "true")) {
                for _ in 0..<7 { span {} }
            }
        case .space:
            ChapterScene(name: "space-pair", alt: "Three identical dots. The middle dot moves closer to the first, forming a pair.")
        case .shape:
            div(.class("chapter-row chapter-shapes"), .init(name: "aria-hidden", value: "true")) {
                for _ in 0..<3 { span {} }
            }
        case .patterns:
            div(.class("chapter-row chapter-week"), .init(name: "role", value: "img"),
                .init(name: "aria-label", value: "Two weeks of progress. Filled circles show completed days.")) {
                Marks(marks: Marks.week(done: 2), ink: "currentColor", radius: 13, pitch: 40)
                Marks(marks: Marks.week(done: 4), ink: "currentColor", radius: 13, pitch: 40)
            }
        case .states:
            ChapterScene(name: "states-delay", alt: "The departure changes from 17:02 to 17:12. Platform 2 stays the same.")
        case .adapting:
            div(.class("chapter-row chapter-clocks")) {
                for file in ["lock-eibsee", "lock-munich-night"] {
                    div {
                        ConceptImage(file: file)
                        span { "07:15" }
                    }
                }
            }
        case .texture:
            div(.class("chapter-row")) {
                span(.class("hl"), .style("--clip:\(HighlightStroke.outlines(1, seed: 5)[0])")) { "Under your fingertips." }
            }
        case .pictures:
            div(.class("chapter-photo")) {
                ConceptImage(file: "principles-sky", alt: "An open sky above the hills.")
                span { "Above the hills." }
            }
        case .motion:
            ChapterScene(name: "motion-departure", alt: "The 17:12 departure opens in place to show Platform 2 and a ten-minute delay.")
        case .layers:
            ChapterScene(name: "layers-sheets", alt: "Three overlapping sheets separate. Yellow is in front, blue in the middle and navy at the back.")
        case .icons:
            div(.class("chapter-row chapter-icons"), .init(name: "role", value: "img"),
                .init(name: "aria-label", value: "Search, calendar, train and home")) {
                for name in ["search", "calendar", "train", "home"] { Sign(name: name, size: 96) }
            }
        case .controls:
            div(.class("chapter-row chapter-controls")) { span { "Cancel" }; strong { "Save" } }
        case .navigation:
            p(.class("chapter-row chapter-places")) { span { "Board" }; strong { "Apps" }; span { "Companion" } }
        }
    }
}

/// The still is also the fallback when scripts or motion are disabled.
private struct ChapterScene: HTML {
    let name: String
    let alt: String

    var body: some HTML {
        div(.class("chapter-scene")) {
            div(.init(name: "role", value: "img"), .init(name: "aria-label", value: alt)) {
                img(.src(ConceptPath.picture(name + "-still", "svg")), .alt(""))
                HTMLRaw("<template><!--scene:\(name)--></template>")
            }
            button(.init(name: "type", value: "button"), .init(name: "hidden", value: "")) { "Replay" }
        }
    }
}

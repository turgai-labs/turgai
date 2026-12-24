import Elementary
import Foundation

/// One page of the concept: what real things teach, and what that changes in Turgai.
/// It is read in four parts: References, Lessons, In Turgai, Sources. A part with nothing in it is left out.
struct Topic {
    /// The page's name: its title, its link in the titles and, lowercased, its anchor.
    enum Chapter: String {
        case type, colour, space, shape, patterns, states, adapting, texture, pictures, motion, layers, icons, controls, navigation
    }
    let chapter: Chapter
    var name: String { chapter.rawValue.capitalized }
    /// The chapter title is already in the strip. Its opening shows the idea in use.
    let opening: String
    /// Where the page stands, after its name in the line above the title: "draft 7".
    let status: String
    /// 1 · References: the real things, each with its photo.
    let realThings: [RealThing]
    /// Read too, without a picture: said under the real things.
    var alsoRead: AlsoRead? = nil
    /// 1 · References, after the real things: what the research says.
    var research: [Section] = []
    /// 2 · Learnings.
    let learnings: [Learning]
    /// 3 · In Turgai.
    let inTurgai: [Section]
    /// Editorial questions kept with the research and omitted from the public page.
    let open: [Section]
    /// 4 · Sources: what was read without a link on the page. Every link on the page is added to it.
    let readings: [String]
}

/// Something in the world that already does what the page is about.
struct RealThing {
    let name: String
    /// What it teaches, as the page reads it: the big line.
    let teaches: String
    /// What the sources say, quoted.
    let fact: String
    let sources: [Link]
    let photo: Photo
}

/// What was read about a real thing there's no picture of.
struct AlsoRead {
    /// The thing, as a learning names it: "The Tatar alphabets".
    let name: String
    let text: String
    let sources: [Link]
}

struct Learning {
    let lesson: String
    /// What it was learnt from, by name. It is only ever set from a thing the page shows, so it can't name one it doesn't.
    let from: String?

    init(lesson: String) {
        self.lesson = lesson
        self.from = nil
    }

    init(lesson: String, from thing: RealThing) {
        self.lesson = lesson
        self.from = thing.name
    }

    init(lesson: String, from read: AlsoRead) {
        self.lesson = lesson
        self.from = read.name
    }
}

/// A photo, which can't be shown without saying whose it is.
struct Photo {
    /// The file's name in the site's resources, without its extension: a JPEG, and an AVIF beside it.
    let file: String
    let credit: Credit
    /// Which part of the photo stays in a crop, as CSS's object-position.
    var focus = "center"
    /// Taller than wide, as a poster: a row of them is drawn tall.
    var portrait = false
}

struct Credit {
    /// Who took it, as the page names them; with more than one photo, which is whose.
    let author: String
    let link: URL?
    let licence: String
    /// A second photographer, when the picture is two photos side by side under one licence.
    var alongside: (author: String, link: URL?)? = nil
}

struct Link {
    let title: String
    let url: URL
}

/// A part of a page: its label, then what it shows.
struct Section {
    let label: String
    let body: any HTML
    /// The ground it sits on. Left out, sections take turns on the page's two grounds.
    var ground: Ground? = nil
}

/// The backgrounds the concept's pages are drawn on.
enum Ground: String, CaseIterable {
    case paper, sunken, night, ink, black

    var colour: String {
        switch self {
        case .paper: Tokens.paper100
        case .sunken: Tokens.paper200
        case .night: Tokens.ink900
        case .ink: Tokens.ink950
        case .black: Tokens.black
        }
    }

    var text: String {
        switch self {
        case .paper, .sunken: Tokens.ink800
        case .night, .ink, .black: Tokens.white
        }
    }
}

// MARK: - Drawing a topic

/// A topic as a page: the title, then its parts in order, numbered, on alternating grounds.
struct TopicSheet {
    let topic: Topic

    /// The parts, in reading order, with what each holds. Empty ones are left out of the page and its links.
    private var parts: [(name: String, sections: [Section])] {
        var references: [Section] = []
        if !topic.realThings.isEmpty || topic.alsoRead != nil {
            references.append(Section(label: "Everyday examples", body: RealThings(things: topic.realThings, alsoRead: topic.alsoRead)))
        }
        references += topic.research
        var learnings: [Section] = []
        if !topic.learnings.isEmpty {
            learnings.append(Section(label: "What we can learn", body: Learnings(learnings: topic.learnings)))
        }
        return [
            ("References", references),
            ("Lessons", learnings),
            ("In Turgai", topic.inTurgai),
        ]
    }

    /// The page's sections as they're drawn, each with its id, label and ground.
    var sections: [SheetSection] {
        let slug = topic.name.slug
        var drawn: [SheetSection] = [
            SheetSection(
                id: nil, ground: .paper,
                body: TopicOpening(topic: topic))
        ]
        for part in numberedParts {
            for (index, section) in part.sections.enumerated() {
                drawn.append(
                    SheetSection(
                        id: index == 0 ? "\(slug)-\(part.number)" : nil,
                        ground: section.ground ?? (drawn.count % 2 == 1 ? .sunken : .paper),
                        label: "\(part.number) · \(part.name) — \(section.label)",
                        body: section.body))
            }
        }
        return drawn
    }

    /// Parts 1 to 3 as they are, then the Sources: the readings and every link the other parts make.
    private var numberedParts: [(number: Int, name: String, sections: [Section])] {
        let filled = parts.filter { !$0.sections.isEmpty }
        let links = Self.links(in: filled.flatMap(\.sections) + topic.open)
        let sources = Section(label: "Read and used", body: Sources(readings: topic.readings, links: links))
        return (filled + [("Sources", [sources])]).enumerated().map { ($0.offset + 1, $0.element.name, $0.element.sections) }
    }

    /// The outside links in the sections, in order, once each; photo credits are said with their photos.
    private static func links(in sections: [Section]) -> [String] {
        var found: [String] = []
        for section in sections {
            let html = section.body.render()
            for match in html.matches(of: /href="(https?:\/\/[^"]+)"/) {
                let url = String(match.output.1).replacingOccurrences(of: "&amp;", with: "&")
                if !url.contains("unsplash.com"), !found.contains(url) { found.append(url) }
            }
        }
        return found
    }
}

/// A section as drawn on a page.
struct SheetSection {
    let id: String?
    let ground: Ground
    var label: String? = nil
    let body: any HTML
}

/// Everyday examples side by side, up to four in a row, each a large photo, its name, the lesson and one short fact.
private struct RealThings: HTML {
    let things: [RealThing]
    let alsoRead: AlsoRead?

    var body: some HTML {
        if things.isEmpty {
            p(.class("st-lead")) { "No real thing with a picture yet." }
        }
        for row in things.chunked(by: 4) {
            div(.class("st-cols st-n\(row.count)\(row.allSatisfy(\.photo.portrait) ? " st-tall" : "")")) {
                for thing in row {
                    div {
                        ConceptImage(photo: thing.photo)
                        span(.class("st-src")) { thing.name }
                        p(.class("st-lead")) { thing.teaches }
                        p(.class("st-fact")) { thing.fact }
                    }
                }
            }
        }
        if let alsoRead {
            p(.class("st-fact st-also")) {
                b { "Further reading." }
                " \(alsoRead.text)"
            }
        }
        p(.class("st-foot")) {
            "These lessons are our interpretation."
            let sources = things.flatMap(\.sources) + (alsoRead?.sources ?? [])
            if !sources.isEmpty {
                " Sources: "
                for (index, source) in sources.enumerated() {
                    if index > 0 { " · " }
                    a(.href(source.url.absoluteString)) { source.title }
                }
                "."
            }
            if !things.isEmpty {
                " Photos: "
                for (index, thing) in things.enumerated() {
                    if index > 0 { " · " }
                    "\(thing.name): "
                    CreditLine(credit: thing.photo.credit)
                }
                "."
            }
        }
    }
}

/// Whose a photo is, and under which licence.
struct CreditLine: HTML {
    let credit: Credit

    var body: some HTML {
        for (index, person) in ([(credit.author, credit.link)] + (credit.alongside.map { [$0] } ?? [])).enumerated() {
            if index > 0 { " and " }
            if let link = person.1 {
                a(.href(link.absoluteString)) { person.0 }
            } else {
                person.0
            }
        }
        ", \(credit.licence)"
    }
}

private struct Learnings: HTML {
    let learnings: [Learning]

    var body: some HTML {
        ul(.class("st-l")) {
            for learning in learnings {
                li {
                    learning.lesson
                    if let from = learning.from { small { "From: \(from)" } }
                }
            }
        }
    }
}

private struct Sources: HTML {
    let readings: [String]
    let links: [String]

    var body: some HTML {
        div(.class("st-s")) {
            if readings.isEmpty && links.isEmpty {
                "No outside sources: this page is built from the project’s own files."
            }
            for (index, reading) in readings.enumerated() {
                if index > 0 { br() }
                reading
            }
            for (index, url) in links.enumerated() {
                if index > 0 || !readings.isEmpty { br() }
                a(.href(url)) { url }
            }
        }
    }
}

/// A photo of the concept, as AVIF where the browser shows it and JPEG where it doesn't, loaded once it's near.
struct ConceptImage: HTML {
    let file: String
    /// The format for browsers without AVIF: JPEG for photos, PNG where the picture keeps its transparency.
    var fallback = "jpg"
    var focus = "center"
    var alt = ""
    var classes: String? = nil

    init(photo: Photo, alt: String = "", classes: String? = nil) {
        self.file = photo.file
        self.focus = photo.focus
        self.alt = alt
        self.classes = classes
    }

    init(file: String, fallback: String = "jpg", focus: String = "center", alt: String = "", classes: String? = nil) {
        self.file = file
        self.fallback = fallback
        self.focus = focus
        self.alt = alt
        self.classes = classes
    }

    var body: some HTML {
        picture {
            source(.init(name: "srcset", value: ConceptPath.picture(file, "avif")), .init(name: "type", value: "image/avif"))
            img(
                .src(ConceptPath.picture(file, fallback)), .alt(alt), .init(name: "loading", value: "lazy"),
                .init(name: "decoding", value: "async"), .style("object-position:\(focus);background-position:\(focus)")
            )
            .attributes(.class(classes ?? ""), when: classes != nil)
        }
    }
}

extension String {
    /// The form a name takes in an address: lowercased, spaces as dashes.
    var slug: String { lowercased().replacingOccurrences(of: " ", with: "-") }
}

extension Array {
    func chunked(by size: Int) -> [ArraySlice<Element>] {
        stride(from: 0, to: count, by: size).map { self[$0..<Swift.min($0 + size, count)] }
    }
}

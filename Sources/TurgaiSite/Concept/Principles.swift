import Elementary
import Foundation

/// What Turgai's design stands on: the things that already help people, the belief, the goals and the five principles.
struct Principles {
    let status: String
    let statement: String
    let inspirations: [Inspiration]
    /// Inspiration named but not yet confirmed.
    let unconfirmed: [String]
    let belief: String
    let goals: [(String, String)]
    let principles: [DesignPrinciple]
    let dropped: [Dropped]
    let toWrite: [String]
    let note: String
    /// Photos found for inspiration not yet confirmed, kept for when it is.
    let photosForLater: [(name: String, credit: Credit)]
}

/// Something in the world that already helps people, and what it does.
struct Inspiration {
    let name: String
    let says: String
    let photo: Photo
}

struct DesignPrinciple {
    let name: String
    let points: [String]
}

/// What a draft took out, and why.
struct Dropped {
    let what: String
    let why: String
}

extension Principles {
    var sections: [SheetSection] {
        var drawn: [SheetSection] = [
            SheetSection(id: "principles-start", ground: .paper, label: nil,
                body: HTMLGroup {
                    h1(.class("big chapter-opening")) { statement }
                    p(.class("sub")) {
                        "Ask for a timetable. Keep it on your screen. Show only the trains you take. Connect it to your calendar."
                    }
                    p(.class("concept-intent")) { "Here’s how we imagine Turgai could look and feel." }
                })
        ]
        for inspiration in inspirations {
            drawn.append(SheetSection(id: nil, ground: .black, body: InspirationView(inspiration: inspiration)))
        }
        drawn.append(
            SheetSection(
                id: nil, ground: .paper, label: "What we believe",
                body: p(.class("big belief")) { belief }))
        for goal in goals {
            drawn.append(SheetSection(id: nil, ground: .sunken, body: p(.class("goal")) { span { goal.0 }; span { goal.1 } }))
        }
        for (index, principle) in principles.enumerated() {
            drawn.append(
                SheetSection(
                    id: nil, ground: index % 2 == 0 ? .sunken : .paper, label: "Principle \(index + 1) of \(principles.count)",
                    body: PrincipleView(principle: principle)))
        }
        drawn.append(
            SheetSection(
                id: nil, ground: .sunken, label: "Photographs",
                body: PhotoCredits(credits: inspirations.map { ($0.name, $0.photo.credit) })))
        return drawn
    }
}

private struct InspirationView: HTML {
    let inspiration: Inspiration

    var body: some HTML {
        ConceptImage(photo: inspiration.photo, classes: "insp-photo")
        div(.class("cap")) {
            h3 { inspiration.name }
            p { inspiration.says }
        }
    }
}

private struct PrincipleView: HTML {
    let principle: DesignPrinciple

    var body: some HTML {
        h2 { principle.name }
        ul { for point in principle.points { li { point } } }
    }
}

private struct PhotoCredits: HTML {
    let credits: [(name: String, credit: Credit)]

    var body: some HTML {
        p(.class("credits")) {
            "Photos: "
            for (index, credit) in credits.enumerated() {
                if index > 0 { " · " }
                "\(credit.name): "
                CreditLine(credit: credit.credit)
            }
        }
    }
}

extension Principles {
    /// Draft 12, after reading the brand strategy.
    static let draft12 = Principles(
        status: "draft 12",
        statement: "Software you can make your own.",
        inspirations: [
            Inspiration(
                name: "The highlighter",
                says: "It marks what matters, and you can still read through it.",
                photo: unsplash("principles-highlighter", "Aaron Burden", "https://unsplash.com/photos/white-book-page-on-top-of-table-Hzi7U2SZ2GE")),
            Inspiration(
                name: "The 606 shelving system",
                says: "One track on the wall. Start small, add to it, rearrange it, take it with you.",
                photo: unsplash("principles-606-desk", "Thanos Pal", "https://unsplash.com/photos/a-desk-with-a-laptop-on-it-NXjBX_DaZuo")),
            Inspiration(
                name: "The modular synthesizer",
                says: "One socket, one voltage, one size. Parts from any maker work together, and connecting them differently changes what it does.",
                photo: unsplash("principles-modular-synthesizer", "Adi Goldstein", "https://unsplash.com/photos/black-and-red-audio-mixer-Tmc0wu2kf-s")),
            Inspiration(
                name: "The Penguin cover grid",
                says: "A third for the type, two thirds for the picture. Every book is itself, and still a Penguin.",
                photo: unsplash("principles-penguin", "Tanya Paquet", "https://unsplash.com/photos/a-row-of-books-sitting-on-top-of-a-wooden-table-zrdd5I5psBs")),
            Inspiration(
                name: "The steppe",
                says: "Nothing stands in the way. You see all of it at once, and one small thing stands out from far off.",
                photo: unsplash("principles-steppe", "Charlotte Venema", "https://unsplash.com/photos/person-riding-horse-dL-NYHFuwJI")),
            Inspiration(
                name: "The prairie",
                says: "Open, but not empty. It is full of life once you look closer.",
                photo: unsplash("principles-prairie", "Sergey Kvint", "https://unsplash.com/photos/a-field-of-tall-grass-4MV4Kkjqqb4")),
            Inspiration(
                name: "The sky",
                says: "Most of what you see is sky. It gives a small thing room, and it is never the same twice: daylight, dusk, night.",
                photo: unsplash("principles-sky", "Carmine Savarese", "https://unsplash.com/photos/landscape-photography-of-green-land-under-bluesky-KVVpx8M10OY")),
            Inspiration(
                name: "The sequencer",
                says: "The machine plays by itself, and a light on every step shows what it is doing now.",
                photo: unsplash("principles-sequencer", "Steve Harvey", "https://unsplash.com/photos/gray-rhythm-composer-tr-808-machine-_b35lgEvMtw", focus: "center 85%")),
            Inspiration(
                name: "The open kitchen",
                says: "The work is done for you, in plain view.",
                photo: unsplash("principles-open-kitchen", "Angelina Kusznirewicz", "https://unsplash.com/photos/a-black-and-white-photo-of-a-restaurant-h3JLBMq7haM")),
        ],
        unconfirmed: [
            "A sticky note on the thing itself", "The pill organiser", "The shadow board", "Key hooks by the door", "A printed timetable",
            "A wall calendar page", "The cycle path", "The platform’s yellow line", "A waiter repeating the order",
            "For finding your way: a book’s contents, page numbers and index", "A “you are here” map", "A lift panel", "A library catalogue",
            "A signature on a line", "A passport and its stamps",
        ],
        belief: "Being independent should never mean settling for less.",
        goals: [("Made for you.", "Shaped by you."), ("Less clutter.", "More you.")],
        principles: [
            DesignPrinciple(
                name: "It’s yours",
                points: [
                    "Start from the person, and fit it to them.", "Let them change anything, by hand or by asking.",
                    "Let them choose what it runs on and what it connects to, and let them leave with what is theirs.",
                    "Keep what they shaped. One person’s looks like no one else’s.",
                ]),
            DesignPrinciple(
                name: "Ask for it. Keep it.",
                points: [
                    "Ask for a shopping list today. Tomorrow it’s still there, just as you left it.",
                    "Each tool has a name and remembers where you left off.",
                    "You can open a thing and see how it works.", "Say what a thing really does. A shopping list can stay a shopping list.",
                ]),
            DesignPrinciple(
                name: "Little things, big possibilities",
                points: [
                    "Start small: a counter, a list, a routine. Each thing does one job well.",
                    "Each object describes what it can do. Connect a timetable to your calendar and your next departure can appear beside a meeting.",
                    "Together they do what none does alone. What you have grows with what you need.",
                    "Your companion can use the same tools and actions you do.",
                ]),
            DesignPrinciple(
                name: "It’s clear",
                points: [
                    "Show what matters now. Put the rest away, within reach.", "You can see how a thing stands without opening it.",
                    "You always know where you are, and can get anywhere: by going there, or by asking for it.",
                    "One thing leads. Give it room and make it bold.",
                ]),
            DesignPrinciple(
                name: "It works with you",
                points: [
                    "It does the work, and you can see it working.", "It says what it will run and what it can reach before it does.",
                    "It comes to you when the decision is yours, and you can step in at any moment.",
                    "What it did stays on the thing, and can be undone.",
                ]),
        ],
        dropped: [
            Dropped(what: "Show the person’s own things, not the software.", why: "dropped: principle 1 now says it (\"start from the person\")"),
            Dropped(
                what: "Let words lead, and draw a shape only where the data is a shape.",
                why: "dropped from principle 3: a style rule from flat-type thinking"),
            Dropped(what: "Group with space before using a box.", why: "dropped from principle 3: a style rule; grouping belongs to the basics"),
            Dropped(what: "Leave decoration out.", why: "dropped from principle 3: it ruled out the visual part altogether"),
            Dropped(
                what: "Make each kind of thing look the same wherever it comes from.",
                why: "dropped from principle 5: it is what made every object look alike"),
            Dropped(
                what: "Let surfaces, not labels, tell areas apart.", why: "dropped from principle 5: from the architecture examples, which were set aside"),
            Dropped(
                what: "“Nothing behind your back” as a name, and “Only the system asks for your yes, and that never looks like anything else.”",
                why: "dropped from principle 4: defensive; how consent looks is for the basics and the device"),
            Dropped(what: "Measure success by how soon the person is done.", why: "dropped in the merge: a test, not an instruction"),
            Dropped(
                what: "The “Everything fits together” slide",
                why: "covered by principle 3; “fix little, and fix it exactly” opens the basics"),
            Dropped(what: "“Highlight one thing at a time”", why: "now “One thing leads. Give it room and make it bold.”"),
            Dropped(what: "Six separate principles", why: "merged into three; “Everything fits together” moved to the basics"),
            Dropped(what: "Three principles only (draft 12)", why: "extended to five in draft 12, after reading the brand strategy"),
            Dropped(
                what: "The five themes, and the statement paragraph", why: "removed: both were Metro’s own structure with our words in it"),
        ],
        toWrite: [
            "Confirm or drop the inspiration still listed as unconfirmed",
            "A sequencer photo that shows the step lights",
            "The basics: the object’s anatomy, the mount, the connection, type, marks, change",
            "Before and after pairs, once a new design exists",
            "The device section: the phone and the key",
        ],
        note: "Draft for discussion. Structure after the 2012 Metro principles talk; the content is Turgai’s own.",
        photosForLater: [
            (
                "The pill organiser",
                Credit(
                    author: "NIAID",
                    link: URL(string: "https://commons.wikimedia.org/wiki/File:Pill_Box_for_Spanish_or_French_Speakers_(32518630336).jpg"),
                    licence: "CC BY 2.0")
            ),
            (
                "The cycle path",
                Credit(
                    author: "Fons Heijnsbroek",
                    link: URL(
                        string:
                            "https://commons.wikimedia.org/wiki/File:Young_woman_is_cycling_over_the_bike_path_along_the_car_traffic_on_the_road_Weesperpstraat;_free_photo_Amsterdam,_Fons_Heijnsbroek,_July_2022.tif"
                    ),
                    licence: "CC0")
            ),
            (
                "The platform’s yellow line",
                Credit(
                    author: "Kgbo",
                    link: URL(
                        string:
                            "https://commons.wikimedia.org/wiki/File:%E2%80%98Stay_behind_yellow_line%E2%80%99_sign_at_railway_platforms_in_Queensland,_Australia_01.jpg"
                    ),
                    licence: "CC BY-SA 4.0")
            ),
            (
                "The platform",
                Credit(
                    author: "John Robert McPherson",
                    link: URL(
                        string:
                            "https://commons.wikimedia.org/wiki/File:TGSIs_and_Yellow_line_on_raised_section_of_Platform_2,_Fortitude_Valley_Station_IMGP7167.jpg"
                    ),
                    licence: "CC BY-SA 4.0")
            ),
            (
                "The shadow board, maybe",
                Credit(author: "unknown", link: URL(string: "https://collections.museumsvictoria.com.au/items/1251569"), licence: "CC BY 4.0")
            ),
        ]
    )
}

/// A photo from Unsplash, under the Unsplash License.
private func unsplash(_ file: String, _ author: String, _ page: String, focus: String = "center") -> Photo {
    Photo(file: file, credit: Credit(author: author, link: URL(string: page), licence: "Unsplash License"), focus: focus)
}

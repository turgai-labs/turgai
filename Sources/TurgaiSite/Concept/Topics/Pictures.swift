import Elementary
import Foundation

extension Topic {
    static var pictures: Topic {
        get throws {
            let covers = RealThing(
                name: "A magazine’s covers",
                teaches: "The name stays in one place and one form on every picture. Only its colour changes with the picture.",
                fact:
                    "“the colour of the masthead will change to match the palette of each issue”; “if the publication is well-known, the masthead might be obscured by the main image” (Media Studies: magazine cover analysis).",
                sources: [
                    Link(title: "Media Studies, magazine cover analysis", url: URL(string: "https://media-studies.com/magazine-cover-analysis/")!)
                ],
                photo: Photo(
                    file: "pictures-magazines",
                    credit: Credit(
                        author: "Rhamely", link: URL(string: "https://unsplash.com/photos/a-bunch-of-magazine-covers-on-a-wall-ICXtOnNlxqY"),
                        licence: "Unsplash License")))
            let readCovers = AlsoRead(
                name: "the covers read",
                text:
                    "Covers read without a picture here: Penguin’s grid (type a third, picture two thirds), Alvin Lustig (type and symbol as one picture), Willy Fleckhaus (“No one ran pictures bigger, cropped them tighter”), David Pearson (type only), Moholy-Nagy’s typophoto.",
                sources: [
                    Link(title: "Eye: Penguin Crime", url: URL(string: "https://eyemagazine.com/feature/article/penguin-crime-text-in-full")!),
                    Link(title: "Wikipedia: Germano Facetti", url: URL(string: "https://en.wikipedia.org/wiki/Germano_Facetti")!),
                    Link(title: "Eye: Alvin Lustig", url: URL(string: "https://eyemagazine.com/feature/article/born-modern")!),
                    Link(title: "Cooper Hewitt: Lustig", url: URL(string: "https://www.cooperhewitt.org/tag/alvin-lustig")!),
                    Link(title: "Eye: Fleckhaus", url: URL(string: "https://eyemagazine.com/feature/article/paint-it-black")!),
                    Link(title: "Readymag: Fleckhaus close-ups", url: URL(string: "https://readymag.com/designstories/willy-fleckhaus/closeups")!),
                    Link(title: "Design Museum: Penguin", url: URL(string: "https://designmuseum.org/penguin-books")!),
                    Link(
                        title: "Eye: type-only Penguins",
                        url: URL(string: "https://eyemagazine.com/opinion/article/type-only-penguins-sell-a-million-shock-extract")!),
                    Link(
                        title: "Letterform Archive: typophoto",
                        url: URL(
                            string:
                                "https://exhibitions.letterformarchive.org/bauhaus/walkthroughs/typophoto-in-moholy-nagy-s-painting-photography-film")!
                    ),
                ])

            return Topic(
                chapter: .pictures,
                opening: "Where do the words belong?",
                status: "draft 1",
                realThings: [covers],
                alsoRead: readCovers,
                research: [
                    Section(label: "What posters do · 200 winners counted", body: PostersCounted()),
                    Section(label: "What posters do · the 40", body: PosterGrid()),
                    Section(label: "Small words over a photo · what research says", body: SmallWordsResearch()),
                ],
                learnings: [
                    Learning(
                        lesson: "A name can stay in one place and one form on every picture while its colour follows the picture (the magazine covers)."),
                    Learning(
                        lesson:
                            "A cover joins its picture and its words in one of a few ways: fields on one grid, the type as the picture, a hard crop with small exact type, type and picture as one figure (the covers read)."
                    ),
                    Learning(
                        lesson:
                            "Of about 40 winning posters built on an image, almost none puts small text on a busy photo: they change the image, stage it, use its calm areas, or take the text off it (200 winners, our count)."
                    ),
                    Learning(
                        lesson:
                            "Texture hurts small text, and only when its contrast is low; it has to be measured under the letters (Scharff and Ahumada)."
                    ),
                    Learning(lesson: "A picture the owner chose cannot be staged or cut, so framing and treatment are the system’s work."),
                ],
                inTurgai: try picturesInTurgai,
                open: [
                    Section(
                        label: "Not decided",
                        body: Quotes(
                            [
                                "When locked (not processed) every word reads on all 14 photos tested; the processed photo (the moment you go in) reads on far fewer, and kept things (17 pt) fail on half the photos when locked.",
                                "Framing (the system crops and places the photo) is proposed, not built (Adapting).",
                                "Depth is on for few photos: where the photo has a clear subject (the domes) it sits right where the clock is and would hide most of it, so it goes behind. Framing could move it.",
                                "Joining 2 uses 112 pt here; the Type basic now has a display size (128) for this. Not redrawn yet.",
                                "How the companion finds an outline (the ridge here was traced by hand from the photo).",
                                "Which joinings work at S and Slim sizes.",
                                "The Garmisch photo’s source is not recorded in the project; it needs one before any use.",
                            ], plain: true))
                ],
                readings: []
            )
        }
    }

    private static var picturesInTurgai: [Section] {
        get throws {
            [
                Section(
                    label: "The question only Turgai has",
                    body: HTMLGroup {
                        p(.class("lead")) {
                            "How do a picture and its words become one thing, as on a good cover, when the picture comes from anywhere and nobody designs each thing?"
                        }
                        Quotes([
                            ("“Every thing is itself: its own name and its own state. You can tell things apart at a glance.”", "Ask for it. Keep it."),
                            ("“One thing leads. Give it room and make it bold.”", "It’s clear"),
                            ("“One person’s looks like no one else’s.”", "It’s yours"),
                        ])
                    }),
                Section(label: "Five joinings, on real things", body: Joinings()),
                Section(
                    label: "Who picks the joining",
                    body: HTMLGroup {
                        div(.class("pick")) {
                            for heading in ["What the companion finds in the picture", "The joining", "Here"] { h3 { heading } }
                            for (finds, joining, here) in [
                                ("A strong detail worth cropping to", "3 · a huge crop, small type on the dark", "One lemon."),
                                ("A clear subject with a clean outline", "5 · the name behind it", "The mountains’ ridge."),
                                ("An even texture, no single subject", "4 · the picture inside the letters", "Many lemons."),
                                ("A busy picture, nowhere calm", "1 · fields on one grid", "The train in the station."),
                                ("No picture", "2 · the type is the picture", "Any thing without one."),
                            ] {
                                p { b { finds } }
                                p { joining }
                                p { here }
                            }
                        }
                        Foot(
                            "A designer chose one per cover. In Turgai the companion can look at the actual picture and pick. That is the proposal; what it finds here was judged by eye."
                        )
                    }),
                Section(label: "Words on your own photo · which colour reads", body: try WhichColourReads()),
                Section(
                    label: "Changing the image at runtime",
                    body: Rules([
                        (
                            "While locked",
                            "The photo is not processed: lifted, softened, less colour (States). The regular screen and a moment read on all 14 photos tested, on every device; kept things on half. It is the posters’ most common move, made by a rule."
                        ),
                        (
                            "Framing",
                            "The owner chooses the photo; the system chooses the crop, the position and up to 1.3 × zoom, so the horizon sits low and the subject is not cut (proposed, not built: Adapting)."
                        ),
                        (
                            "Depth",
                            "The photo’s subject may stand in front of the clock if it hides at most a quarter of it (Pictures’ joining 5, the Zürcher poster, the iPhone)."
                        ),
                        (
                            "Colour per state",
                            "The words take one colour for the locked photo and one for the processed photo, and cross-fade (Adapting)."
                        ),
                    ])),
                Section(
                    label: "What this changes in what we build",
                    body: Rules([
                        ("Five joinings, fixed", "A thing’s picture and words are joined in one of these five ways, and no other."),
                        (
                            "The companion picks, per picture",
                            "It looks at the actual picture: a calm area, a clean outline, an even texture, or none. Then it picks the joining, and the owner can change it."
                        ),
                        (
                            "Words must stay readable",
                            "Check the contrast of each letter against the image beneath it. If a label is hard to read, use the first layout. For personal photos, choose a text colour that keeps the photo visible."
                        ),
                        (
                            "A colour taken from the photo",
                            "On the owner’s photo the big line (the clock, a thing’s value) takes a colour from the photo itself: one of its main colours at its own hue and strength, made light or dark until it reads under 98 % of the letters at 3 : 1. A photo with no real colour (night sky, fog, snow) falls back to our white or ink. The system computes it every time; the owner can change it."
                        ),
                        (
                            "The small words",
                            "The subtitle (24) and kept things take a second colour from the same photo, not the clock’s: the subtitle at 3 : 1 (large text), a kept thing’s 17 pt words at 4.5 : 1 (WCAG 1.4.3)."
                        ),
                        (
                            "In the picture’s depth",
                            "Where the photo has a subject, it may stand in front of the clock (joining 5), as long as it hides at most a quarter of the clock’s letters; otherwise it goes behind. The subject is cut out by one rule: a subject if the picture has one (a building, a person), else the land under the sky. The quarter is a setting, not sourced."
                        ),
                        ("Type stays ours", "Every joining uses our type roles and colours; only the arrangement changes."),
                        ("Which picture", "A picture of the thing itself, never a stock mood picture (Say what a thing really does)."),
                    ])),
            ]
        }
    }
}

// MARK: - Posters

private struct PostersCounted: HTML {
    var body: some HTML {
        p(.class("lead")) {
            "All 200 winners of 100 Beste Plakate 2024 and 2025, not a selection. About 40 are built on a photograph or painting; this is what those do with their small text."
        }
        DataTable(
            head: ["What they do", "Posters", "Examples (number in the grid)"],
            rows: [
                [
                    "Change the image: duotone, monochrome, blurred, faded, flattened", "~14",
                    "002 Dario Argento · 184 Marlene Dietrich · 047 Lausanne Underground · 129 Mona Lisa",
                ],
                [
                    "Shoot or cut out the subject on a plain background", "~11",
                    "089 Zürcher Theater Spektakel · 055 MK&G · 138 mudac · 139 Exil · 068 Mac DeMarco",
                ],
                ["Text on a calm area of a natural photo", "~7", "099 Staatstheater Braunschweig · 025 the clouds · 163 Arab Film Festival · 172 the plane"],
                ["Text off the image: band, frame, label", "~4", "061 Hodler · 019 Ballett Basel · 146 Black Movie · 168 UdK Rundgang"],
                ["An even texture behind the text", "2", "100 sand · 104 skin"],
                ["Big or heavy text over a busy, untouched photo", "~4", "124 Grönland · 102 50.000 Menschen · 051 · 090"],
            ])
        p(.class("foot")) {
            "We grouped the posters by looking at small reproductions. A poster can appear in several groups. Almost none set small thin text over a busy, untouched full-colour photo. The most common move is to change the image; the second, a picture made for the type; the third, a calm area. Source: "
            a(.href("https://100-beste-plakate.de/")) { "100-beste-plakate.de" }
            ": titles, designers and years under each poster in the grid."
        }
    }
}

/// The winning posters built on an image, each by its number, designers and year, linked to its page.
private struct PosterGrid: HTML {
    static let posters: [(number: String, title: String, designers: String, year: String, page: String)] = [
        ("002", "Dario Argento, Filmpodium Zürich", "Michel Domeisen, Emily Horrolt, Hannah Klarer", "2025", "dario-argento-filmpodium-zuerich-2"),
        ("013", "Fotoatelier Wolgensinger – Mit vier Augen", "Bonbon", "2025", "fotoatelier-wolgensinger-mit-vier-augen"),
        ("018", "Anna Fasshauer: Done!", "Balmer Hählen", "2025", "anna-fasshauer-done"),
        ("019", "Der Liebhaber – Theater Basel", "Claudiabasel Grafik + Interaktion", "2025", "der-liebhaber-theater-basel"),
        ("024", "Fünf Freunde", "PARAT.cc", "2025", "fuenf-freunde"),
        ("025", "Die unendliche Geschichte", "Neue Gestaltung", "2025", "die-unendliche-geschichte"),
        ("038", "Alf Lechner 100 – Materie Stahl", "OFF OFFICE", "2025", "alf-lechner-100-materie-stahl"),
        (
            "041", "Imagined Swiss Landscapes: Perspectives and Edges in Image Collage", "Shiping Sheng", "2025",
            "imagined-swiss-landscapes-perspectives-and-edges-in-image-collage"
        ),
        (
            "047", "Lausanne Underground Film & Music Festival 2025", "Martial Grin, Alix Debraine", "2025",
            "lausanne-underground-film-music-festival-2025"
        ),
        ("051", "SCHNÄLL", "Sino Borando", "2025", "schnaell"),
        ("055", "Hello Image", "strobo B M", "2025", "hello-image"),
        ("061", "Hodler. Un modèle pour l’art suisse", "SUPERO", "2025", "hodler-un-modele-pour-lart-suisse"),
        ("065", "Sichtbar", "Noel Grüter", "2025", "sichtbar"),
        ("068", "Oooohhh", "Viktor Briestensky", "2025", "oooohhh"),
        ("074", "keep cool", "Matter Of", "2025", "keep-cool"),
        ("078", "Sign of the Times", "Thomas Ferraro", "2025", "sign-of-the-times"),
        ("086", "Window 2011 – 2022", "Sino Borando, Gwendoline Niederer, Serafina Räber", "2025", "window-2011-2022"),
        ("089", "Zürcher Theater Spektakel ’25", "Studio Marcus Kraft", "2025", "zuercher-theater-spektakel-25"),
        ("090", "Vanessa Safavi: Metaphors of Gravity", "Balmer Hählen", "2025", "vanessa-safavi-metaphors-of-gravity"),
        (
            "099", "Staatstheater Braunschweig „Die Hölle ist leer, alle Teufel sind hier“",
            "Grafik Staatstheater Braunschweig, Running Water Creative Group, Studio Max Kuwertz", "2024",
            "staatstheater-braunschweig-die-hoelle-ist-leer-alle-teufel-sind-hier"
        ),
        ("100", "Doppelausstellung Jota Mombaça & Steffani Jemison", "Robert Huber", "2024", "doppelausstellung-jota-mombaca-steffani-jemison"),
        ("102", "Jetzt Wärme spenden", "klotz – studio für gestaltung", "2024", "jetzt-waerme-spenden"),
        ("104", "Fischermätteli Hood Gäng Turbo-Tour", "Yves Krähenbühl", "2024", "fischermaetteli-hood-gaeng-turbo-tour"),
        ("105", "Design Week St.Gallen", "Alessio Borando, Sino Borando", "2024", "design-week-st-gallen"),
        (
            "110", "Lausanne Underground Film & Music Festival (LUFF) 2024", "Alix Debraine, Martial Grin", "2024",
            "lausanne-underground-film-music-festival-luff-2024"
        ),
        ("124", "Grönland. Alles wird anders", "Upset", "2024", "groenland-alles-wird-anders"),
        ("129", "25 Years Robert Johnson", "Jonas Huhn, Dominik Keller, Michael Satter", "2024", "25-years-robert-johnson"),
        (
            "133", "Giovanni Carmine & Cory Arcangel: ALL I EAT IN A DAY", "HAMMER", "2024",
            "giovanni-carmine-cory-arcangel-all-i-eat-in-a-day"
        ),
        ("136", "Scène Ella Fitzgerald", "Neo Neo", "2024", "scene-ella-fitzgerald"),
        ("138", "Surréalisme & Design", "Daniela Droz & Tonatiuh Ambrosetti, Neo Neo", "2024", "surrealisme-design"),
        ("139", "Exil – Mizmorim Kammermusik Festival Basel", "Tristesse", "2024", "exil-mizmorim-kammermusik-festival-basel"),
        ("146", "Black Movie", "Neo Neo", "2024", "black-movie"),
        ("149", "Staatstheater Mainz – Was ihr wollt", "Neue Gestaltung", "2024", "staatstheater-mainz-was-ihr-wollt"),
        ("163", "7th Arab Film Festival Zurich", "Nune Hovhannisyan", "2024", "7th-arab-film-festival-zurich"),
        ("168", "Rundgang UdK Berlin 2024", "Gerrit Ludwig, Mélan Rouillon", "2024", "rundgang-udk-berlin-2024"),
        ("172", "Guided Tour of Blécherette Airport", "David Zwicker", "2024", "guided-tour-of-blecherette-airport"),
        ("180", "Amanda Tröndle-Engel & Oskar Tröndle", "Raffinerie AG für Gestaltung", "2024", "amanda-troendle-engel-oskar-troendle"),
        ("181", "Experimenteller Filmabend Dunst", "Max Diemair, Uma Grotrian-Steinweg", "2024", "experimenteller-filmabend-dunst"),
        ("184", "Filmpodium: Marlene Dietrich", "Elektrosmog", "2024", "filmpodium-marlene-dietrich"),
        ("194", "Feel/Fire", "Balmer Hählen", "2024", "feel-fire"),
    ]

    var body: some HTML {
        div(.class("posters")) {
            for poster in Self.posters {
                figure {
                    ConceptImage(file: "pictures-poster-\(poster.number)", alt: poster.title)
                    figcaption {
                        a(.href("https://100-beste-plakate.de/plakate/\(poster.page)/")) { poster.number }
                        " · \(poster.designers), \(poster.year)"
                    }
                }
            }
        }
    }
}

/// What research says about small words over a photo, each finding with the address it is from.
private struct SmallWordsResearch: HTML {
    static let findings: [(name: String, says: String, url: String)] = [
        (
            "Texture hurts small text, and only when its contrast is low",
            "At high enough contrast, textured and plain backgrounds read almost the same; “background variation (texture) effects are more apparent for the low contrast stimuli” (Scharff & Ahumada 2002). So a secondary line must keep full contrast; making it grey or thin to look secondary is exactly what texture punishes.",
            "https://webarchive.library.unt.edu/eot2008/20080916150003/http:/vision.arc.nasa.gov/personnel/al/papers/02jov/scharff.pdf"
        ),
        (
            "Measure under the letters, at the letters’ size",
            "Whole-image measures mispredict: “background RMS contrast may not be the best predictor for readability” (2002); a contrast index “performed poorly at predicting readability differences on two different patterned backgrounds” (2003). Masking comes from detail near the letters’ own size (about 1.5–6 cycles per letter, Scharff 1999 citing Solomon & Pelli). For 24 pt words that is photo detail a few points across (leaves, gravel, crowds): far smaller than the clock’s letters, which is why the clock survives and the subtitle fails. Apple’s patent on text over images also measures only the area under the text.",
            "https://laurenscharff.com/research/spie99.html"
        ),
        (
            "Light words need more than dark words",
            "“Responses to light text were slower and less accurate for a given contrast” (Scharff & Ahumada 2005); light text on dark under dark surroundings was the least legible (Dobres 2017). The worst case to test is white words on a night photo.",
            "https://pubmed.ncbi.nlm.nih.gov/28166901/"
        ),
        (
            "Bigger reads better at a glance",
            "“larger text was more legible than smaller text”; “wider leading did not fully counteract decrements in legibility at smaller text sizes” (Dobres 2018, glance reading).",
            "https://pubmed.ncbi.nlm.nih.gov/29866314/"
        ),
        (
            "Fixed places, not floating",
            "“Single-word stimuli presented with random positioning were more difficult to read than stationary counterparts” (Dobres 2018). Text near the image edge, or over its least textured area, helps (NN/g; Scharff 2002).",
            "https://www.nngroup.com/articles/text-over-images/"
        ),
        (
            "A shadow on the letters is the one aid that is not a band",
            "Among aids that hug the letters, “results favouring drop-shadows” (Sawyer et al. 2020, glanceable type over complex backgrounds; abstract only). Blur and a semi-transparent scrim were best overall, but those are a field.",
            "https://pubmed.ncbi.nlm.nih.gov/32425139/"
        ),
        (
            "Judge by numbers, not by eye",
            "Preference ratings and measured readability correlate “consistently near zero” (cited in Scharff 1999). Test the worst-case photo (NN/g).",
            "https://laurenscharff.com/research/spie99.html"
        ),
        (
            "Hierarchy by size and place",
            "“A cue can be spatial (indent, line spacing, placement) or graphic (size, style, color)”; “try using no more than three cues for each level” (Lupton, Thinking with Type). Müller-Brockmann aligned the small lines with the letters of the big word (Grid Systems).",
            "http://web.archive.org/web/20160114110227/http://www.thinkingwithtype.com:80/contents/text/"
        ),
        (
            "The jury gives no legibility rule",
            "100 Beste Plakate publishes no criteria; jurors call their first reactions “meist intuitiv” and the 2025 chair asks whether the message “auch bei denen ankommt, die wir ansprechen wollen”.",
            "https://100-beste-plakate.de/wp-content/uploads/2026/05/100bp25_jury_statements.pdf"
        ),
    ]

    var body: some HTML {
        div(.class("aff")) {
            for finding in Self.findings {
                h3 { finding.name }
                p {
                    finding.says
                    a(.class("ref"), .href(finding.url)) { finding.url }
                }
            }
        }
        Foot(
            "For Sawyer (2020), Dobres and Hall & Hanna, we reviewed only the abstracts. The studies are on screens, HUDs and AR, not lock screens; what they mean here is our reading. Nothing on how poster designers place small text over busy photos was found beyond the Müller-Brockmann and Peter Knapp remarks."
        )
    }
}

// MARK: - Five joinings

/// Progress as dots: done ones filled, the current one in the signal colour, the rest open.
private struct Dots: HTML {
    let count: Int
    let done: Int
    var current: Int? = nil
    var ink = Tokens.ink800
    var radius = 7.0
    var gap = 6.0

    var body: some HTML {
        let pitch = 2 * radius + gap
        let circles = (0..<count).map { index -> String in
            let x = (radius + 1 + Double(index) * pitch).cssNumber
            let y = (radius + 1).cssNumber
            if index == current { return "<circle cx=\"\(x)\" cy=\"\(y)\" r=\"\(radius.cssNumber)\" fill=\"\(Tokens.yellow500)\"/>" }
            if index < done { return "<circle cx=\"\(x)\" cy=\"\(y)\" r=\"\(radius.cssNumber)\" fill=\"\(ink)\"/>" }
            return
                "<circle cx=\"\(x)\" cy=\"\(y)\" r=\"\((radius - 1).cssNumber)\" fill=\"none\" stroke=\"\(ink)\" stroke-width=\"2\" opacity=\".5\"/>"
        }.joined()
        HTMLRaw(
            "<svg width=\"\((Double(count) * pitch - gap + 2).cssNumber)\" height=\"\((2 * radius + 2).cssNumber)\" style=\"display:block\">\(circles)</svg>")
    }
}

/// A line of a thing: a name on the left, its value on the right, under a hairline.
private struct ValueRow<Name: HTML>: HTML {
    let name: Name
    let value: String
    var light = false

    init(value: String, light: Bool = false, @HTMLBuilder name: () -> Name) {
        self.value = value
        self.light = light
        self.name = name()
    }

    var body: some HTML {
        div(.class(light ? "row light" : "row")) {
            span { name }
            b { value }
        }
    }
}

private struct Joinings: HTML {
    /// The Garmisch ridge, traced by hand on the 343 square: what stands in front of the name.
    static let ridge: [(Int, Int)] = [
        (0, 142), (7, 128), (14, 141), (21, 147), (28, 140), (35, 140), (42, 139), (49, 134), (56, 128), (63, 127), (70, 126), (77, 129),
        (84, 127), (91, 137), (98, 147), (105, 137), (112, 138), (119, 135), (126, 151), (133, 138), (140, 140), (147, 134), (154, 134),
        (161, 133), (168, 129), (175, 128), (182, 126), (189, 126), (196, 134), (203, 132), (210, 138), (217, 134), (224, 128), (231, 126),
        (238, 123), (245, 168), (252, 170), (259, 173), (266, 145), (273, 137), (280, 132), (287, 129), (294, 158), (301, 164), (308, 190),
        (315, 186), (322, 188), (329, 198), (336, 200), (342, 205),
    ]

    static var front: String {
        "polygon(" + (ridge.map { "\($0.0)px \($0.1)px" } + ["343px 343px", "0px 343px"]).joined(separator: ", ") + ")"
    }

    var body: some HTML {
        div(.class("set joinings")) {
            joining("1 · Fields on one grid", after: "Penguin", "Picture and words each in their own field.") {
                div(.class("j j1")) {
                    div(.class("photo"), .style("background-image:\(ConceptPath.imageSet("pictures-harbour", "jpg"))")) {}
                    div(.class("fields")) {
                        span(.class("lb")) { "TRIP · SAT 14 JUNE" }
                        b { "Ferry to the island" }
                        div(.class("line")) {
                            small { "9:40 · pier 3 · 2 tickets" }
                            Dots(count: 4, done: 2, current: 2)
                        }
                    }
                }
            }
            joining("2 · The type is the picture", after: "Pearson, Fleckhaus", "No photo needed: the word, very large, in the thing’s colour.") {
                div(.class("j j2")) {
                    div(.class("top")) {
                        span(.class("lb")) { "TRIP" }
                        span(.class("lb")) { "SAT 14 JUNE" }
                    }
                    span(.class("word")) { "Island" }
                    div(.class("rows")) {
                        ValueRow(value: "9:40 → 10:25") { "Ferry, pier 3" }
                        ValueRow(value: "2 · €18") { "Tickets" }
                    }
                }
            }
            joining(
                "3 · A huge crop, small exact type", after: "Fleckhaus",
                "The picture cropped hard to one detail and run off the edges; small exact words in its calm, dark part."
            ) {
                div(.class("j j3")) {
                    div(.class("photo"), .style("background-image:\(ConceptPath.imageSet("pictures-lemons", "jpg"))")) {}
                    div(.class("list")) {
                        span(.class("lb")) { "SHOPPING" }
                        b { "3 of 6" }
                        div(.class("items")) {
                            for (name, bought) in [
                                ("Lemons", true), ("Oat milk", true), ("Bread", true), ("Eggs", false), ("Basil", false), ("Rice", false),
                            ] {
                                div(.class(bought ? "item" : "item open")) {
                                    Dots(count: 1, done: bought ? 1 : 0, ink: Tokens.white, radius: 6)
                                    name
                                }
                            }
                        }
                    }
                }
            }
            joining("4 · One figure", after: "Lustig, typophoto", "The picture lives inside the letters.") {
                div(.class("j j4")) {
                    div(.class("top")) {
                        span(.class("lb")) { "SHOPPING" }
                        Dots(count: 6, done: 3)
                    }
                    span(.class("word"), .style("background-image:\(ConceptPath.imageSet("pictures-lemons", "jpg"))")) { "Lemons" }
                    div(.class("rows")) {
                        ValueRow(value: "Lemons · oat milk · bread") { "Bought" }
                        ValueRow(value: "Eggs · basil · rice") { "Still to get" }
                    }
                }
            }
            joining("5 · In the picture’s depth", after: "Bergferien", "The name stands behind what is in the picture.") {
                div(.class("j j5")) {
                    div(.class("photo"), .style("background-image:\(ConceptPath.imageSet("photo-garmisch", "jpg"))")) {}
                    span(.class("lb left")) { "STAYS" }
                    span(.class("lb right")) { "24–28 DEC" }
                    span(.class("name")) { "Garmisch" }
                    div(
                        .class("photo"),
                        .style("background-image:\(ConceptPath.imageSet("photo-garmisch", "jpg"));clip-path:\(Self.front)")
                    ) {}
                    div(.class("stays")) {
                        small {
                            b { "2 guests" }
                            " · a night"
                        }
                        for (name, rating, price) in [
                            ("Chalet by the ski lift", "4.8", "€140"), ("Guesthouse, old town", "4.6", "€165"), ("Hotel with a spa", "4.7", "€190"),
                        ] {
                            ValueRow(value: price, light: true) {
                                name
                                span(.class("rating")) { " ★ \(rating)" }
                            }
                        }
                    }
                }
            }
        }
        p(.class("foot")) {
            "L widgets at true size. Photos: "
            a(.href("https://commons.wikimedia.org/wiki/File:Early_evening_on_the_Cork_Harbour_Ferry_-_geograph.org.uk_-_1384127.jpg")) {
                "Early evening on the Cork Harbour Ferry"
            }
            ", John M, CC BY-SA 2.0 · "
            a(.href("https://commons.wikimedia.org/wiki/File:Close-up_of_the_lemons_on_a_wooden_table.jpg")) {
                "Close-up of the lemons on a wooden table"
            }
            ", Shixart1985, CC BY 2.0 · the Garmisch photo is the Bergferien one, its source not recorded."
        }
    }

    private func joining<Thing: HTML>(_ title: String, after: String, _ text: String, @HTMLBuilder _ thing: () -> Thing) -> some HTML {
        Figure(title: title, text: text, note: "After: \(after)") { div(.class("stage")) { thing() } }
    }
}

// MARK: - Which colour reads

/// The clock on one owner photo in four colours, each with the share of its letters that reads, as measure_lock.py
/// measured it: letter pixels at 3 : 1 or more against the photo right under them.
private struct WhichColourReads: HTML {
    let screens: [(LockScreen, String, Int)]

    init() throws {
        let colours: [(String, String, String, Int)] = [
            ("White", Tokens.white, Tokens.white, 0), ("Ink", Tokens.ink800, Tokens.ink800, 100), ("Yellow", Tokens.yellow500, Tokens.yellow500, 0),
            ("Taken from the photo", "#25312E", "#0E1916", 100),
        ]
        screens = try colours.map { name, ink, clockInk, reads in
            (
                try LockScreen(
                    device: .phone, backdrop: LockScreen.Backdrop(file: "lock-eibsee", ink: ink, clockInk: clockInk),
                    lead: .clock("16:42", stretch: 72), lines: ["Wednesday 25 November", "Train in 32 min · rest day"], shownWidth: 225),
                name, reads
            )
        }
    }

    var body: some HTML {
        div(.class("set")) {
            for (screen, name, reads) in screens {
                Figure(title: name, text: "Clock: \(reads) % of its letters read.") { screen }
            }
        }
        p(.class("foot")) {
            "The lock screen on the phone, one owner photo, four ways for the clock, measured on the letters: the share of letter pixels at 3 : 1 or more against the photo right under them. The small words take a second colour from the photo. "
            OwnerPhotos()
        }
    }
}

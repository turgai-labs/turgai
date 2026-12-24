import Elementary
import Foundation

extension Topic {
    static var patterns: Topic {
        let dice = RealThing(
            name: "Dice",
            teaches: "You read six and five at once, without counting. Up to four is seen at a glance; more needs a pattern.",
            fact:
                "Seeing a number at a glance works “typically when there are four or fewer items”. Dice “split quantities into subitizable groups with recognizable patterns” (Wikipedia: Subitizing).",
            sources: [Link(title: "Subitizing", url: URL(string: "https://en.wikipedia.org/wiki/Subitizing")!)],
            photo: Photo(
                file: "patterns-dice",
                credit: Credit(
                    author: "William Warby",
                    link: URL(string: "https://unsplash.com/photos/two-white-dices-sitting-on-top-of-a-black-surface-Ud2YdGYZajk"),
                    licence: "Unsplash License")))
        let postmark = RealThing(
            name: "A postmark",
            teaches: "What was done is marked on the thing itself. It stays, and it says when and where.",
            fact:
                "A postmark shows “the place, date and time that the item was delivered into the care of a postal service”, and marks the stamp “as having been used” (Wikipedia: Postmark).",
            sources: [Link(title: "Postmark", url: URL(string: "https://en.wikipedia.org/wiki/Postmark")!)],
            photo: Photo(
                file: "patterns-postmark",
                credit: Credit(
                    author: "Tolga deniz Aran",
                    link: URL(string: "https://unsplash.com/photos/german-stamp-featuring-a-suspension-bridge-over-water-e3rLrrs2BQE"),
                    licence: "Unsplash License")))

        return Topic(
            chapter: .patterns,
            opening: "Learn it once.",
            status: "draft 3",
            realThings: [dice, postmark],
            learnings: [
                Learning(lesson: "People take in up to four marks at a glance; more must be grouped or counted.", from: dice),
                Learning(lesson: "What was done is marked on the thing, stays, and says who and when.", from: postmark),
            ],
            inTurgai: [
                Section(
                    label: "Design proposal",
                    body: Proposals([
                        "Group the row of marks: no more than four in a group (a week as five and two).",
                        "Keep a lasting “who · when” line on the thing, beside the point that only says “new”.",
                    ]))
            ] + PatternCard.all.enumerated().map { index, card in
                Section(label: "\(index + 1) of \(PatternCard.all.count) · \(card.name)", body: card)
            } + [
                Section(
                    label: "What this changes in what we build",
                    body: Rules([
                        (
                            "The row of marks",
                            "One element, built once: counts, steps, work under way and waiting all use it. The old week checkboxes and the step dots become this."
                        ),
                        ("The bar", "One element for every amount. The signal bars in Mood and the battery fill become this."),
                        ("The ring", "Reserved. Nothing else on any screen may be a ring in the signal colour."),
                        ("The corner point", "Reserved for “changed since you looked”. Badges with numbers are not used for this."),
                        (
                            "The signal colour",
                            "Inside a pattern it means “now” only. So a thing filled with the signal colour cannot also carry these marks in it: see the Workout widget."
                        ),
                        ("The key", "Shows the same mark, ring and point as the thing it is about, so the two always agree."),
                    ])),
            ],
            open: [
                Section(
                    label: "Not decided",
                    body: Quotes(
                        [
                            "The Workout widget is yellow in the renders, and the “now” mark is yellow too. One of them has to give.",
                            "Whether “waiting for you” should be the signal colour or one of its own.",
                            "Whether seven is the right limit for a row of marks.",
                            "How each of these is spoken and read aloud, since colour and shape may not work alone.",
                        ], plain: true)),
                Section(
                    label: "Looked for and not found",
                    body: Statements(
                        [
                            "A washing machine’s dial as “work under way”: the page read does not say its position shows progress, so it is not used. “Work under way” has no real thing yet."
                        ], regular: true)),
            ],
            readings: ["Turgai design principles"]
        )
    }
}

/// One of the five states every thing shows: the principle it answers, the rule, the pattern drawn alone and on a thing.
private struct PatternCard: HTML {
    /// How the pattern is drawn: alone, large, and on a thing, small.
    enum Drawing {
        case marks([Marks.Mark])
        case bar(filled: Double)
        case point
    }

    struct Thing {
        let label: String, title: String, line: String
        let width: Double
        var fill = Tokens.white
    }

    let name: String
    let principle: String
    let quote: String
    let rule: String
    let drawing: Drawing
    let thing: Thing
    let elements: String

    static let all = [
        PatternCard(
            name: "How many of how many", principle: "It’s clear", quote: "“You can see how a thing stands without opening it.”",
            rule: "One mark for each. Filled is done, open is still to come. Seven at most; past that, use “how full”.",
            drawing: .marks([.done, .done, .done, .open, .open, .open, .open]),
            thing: Thing(label: "Workout", title: "Rest for 3 days", line: "3 of 7 this week", width: 343, fill: Tokens.yellow500),
            elements: "Workout’s week · a shopping list’s items · the steps of a routine · pages of a set-up"),
        PatternCard(
            name: "How full", principle: "It’s clear", quote: "“You can see how a thing stands without opening it.”",
            rule: "One bar. The filled part is how much there is. Never more than one bar for one amount.",
            drawing: .bar(filled: 0.62),
            thing: Thing(label: "Battery", title: "11 h left", line: "62 %", width: 165.5),
            elements: "Battery · storage · a download · a budget · time left on a timer"),
        PatternCard(
            name: "Work under way", principle: "It works with you", quote: "“It does the work, and you can see it working.”",
            rule: "The same row of marks. The one being worked on takes the signal colour, and it is the only one that does.",
            drawing: .marks([.done, .done, .now, .open, .open, .open, .open]),
            thing: Thing(label: "Trip to Garmisch", title: "Booking the train", line: "Step 3 of 5 · stays found, dates set", width: 343),
            elements: "Any thing the companion is working on · the key shows the same mark"),
        PatternCard(
            name: "Waiting for you", principle: "It works with you",
            quote: "“It comes to you when the decision is yours, and you can step in at any moment.”",
            rule: "The work stops, and the mark it stopped on becomes a ring. A ring always means: yours to decide.",
            drawing: .marks([.done, .done, .done, .waiting, .open, .open, .open]),
            thing: Thing(label: "Trip to Garmisch", title: "Pay €186?", line: "Step 4 of 5 · the 17:02, two seats", width: 343),
            elements: "Any thing that needs a decision · the key shows the same ring · a notice on the lock screen"),
        PatternCard(
            name: "What was done", principle: "It works with you", quote: "“What it did stays on the thing, and can be undone.”",
            rule: "A point in the signal colour on the thing’s corner, until you have looked. Nothing else on the thing changes place.",
            drawing: .point,
            thing: Thing(label: "Shopping", title: "6 items", line: "Oat milk added", width: 165.5),
            elements: "Any thing the companion changed while you were away · a thing changed by another thing"),
    ]

    var body: some HTML {
        div(.class("st")) {
            div {
                span(.class("src")) { "Principle · \(principle)" }
                p(.class("q")) { quote }
                span(.class("src")) { "Proposed rule" }
                p(.class("rule")) { rule }
            }
            figure {
                div(.class("pbox")) { PatternDrawing(drawing: drawing, small: false, width: 300) }
                figcaption { "The pattern" }
            }
            figure {
                div(.class("ebox")) { PatternThing(card: self) }
                figcaption { "On a thing" }
            }
        }
        p(.class("foot")) {
            b { "Elements it changes:" }
            " \(elements)"
        }
    }
}

/// A pattern drawn alone, large, or small on a thing.
private struct PatternDrawing: HTML {
    let drawing: PatternCard.Drawing
    let small: Bool
    /// How wide the bar is.
    let width: Double

    var body: some HTML {
        switch drawing {
        case .marks(let marks):
            Marks(
                marks: marks, radius: small ? 9 : 14, pitch: small ? 26 : 40, openStroke: 2, openOpacity: 0.45, waitingStroke: 2,
                waitingDot: small ? 4 : 9)
        case .bar(let filled):
            let height = small ? 10.0 : 20.0
            HTMLRaw(
                "<svg width=\"\(width.cssNumber)\" height=\"\(height.cssNumber)\" aria-hidden=\"true\"><rect width=\"\(width.cssNumber)\" height=\"\(height.cssNumber)\" fill=\"\(Tokens.ink800)\" opacity=\".18\"/><rect width=\"\((width * filled).rounded(to: 2).cssNumber)\" height=\"\(height.cssNumber)\" fill=\"\(Tokens.ink800)\"/></svg>"
            )
        case .point:
            HTMLRaw(
                "<svg width=\"200\" height=\"110\" aria-hidden=\"true\"><rect x=\"0\" y=\"10\" width=\"190\" height=\"100\" fill=\"\(Tokens.ink800)\"/><circle cx=\"190\" cy=\"10\" r=\"10\" fill=\"\(Tokens.yellow500)\"/></svg>"
            )
        }
    }
}

/// The pattern on a thing: a widget with its label, its title, a line, and the pattern at its foot or its corner.
private struct PatternThing: HTML {
    let card: PatternCard

    var body: some HTML {
        let thing = card.thing
        div(.class("wd"), .style("width:\(thing.width.cssNumber)px;height:165.5px;background:\(thing.fill);color:\(Tokens.ink800)")) {
            if case .point = card.drawing { i(.class("mk")) {} }
            span(.class("lb")) { thing.label }
            b { thing.title }
            small { thing.line }
            div(.class("pt")) {
                if case .marks(let marks) = card.drawing {
                    // the trip has five steps; a week has seven days
                    PatternDrawing(drawing: .marks(thing.line.hasPrefix("Step") ? Array(marks.prefix(5)) : marks), small: true, width: 0)
                }
                if case .bar = card.drawing { PatternDrawing(drawing: card.drawing, small: true, width: thing.width - 32) }
            }
        }
    }
}

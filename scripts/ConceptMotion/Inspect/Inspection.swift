import Blink
@_spi(Reading) import BlinkLayout

/// What a finished composition's text does that whoever watches it would trip over, found by looking at its pictures
/// and not by eye. It reads a composition and changes nothing: the scene says nothing of it, and whoever asks says what
/// matters where the film's shown. A finding is for as long as it holds, so one that lasts is told from one in passing.
public enum Inspection {
    public enum Check: Hashable, Sendable {
        /// Two texts over each other, both there to be read.
        case textOverlap
        /// Text drawn with its letters less than so many of the scene's points high, every scale it's in counted.
        case minimumTextSize(Double)
        /// Text resting partly past an edge of the scene, with nothing it shows through to cut it there.
        case textPastFrame
    }

    public struct Finding: Sendable {
        public enum Kind: Hashable, Sendable {
            /// How much of the smaller of the two the other covers at most, of 1.
            case overlap(String, String, most: Double)
            /// How high its letters are at their smallest.
            case small(String, height: Double)
            case pastFrame(String)
        }
        public let kind: Kind
        public let from: Moment
        public let until: Moment
        /// When it's at its worst: most covered, or smallest. The moment to look at.
        public let worstAt: Moment

        public var seconds: Double { until.since(from) / .seconds(1) }
    }

    /// What's found of a composition, looked at every so often from its start to its end: each finding once, from
    /// when it's first so until it no longer is, to the nearest step. Only text there to be read counts, not text
    /// that's fading or turned, and only text drawn as text, by the frames its lines are set in: two lines set close
    /// can share some of those with no letter on another. `ignoring` leaves out of one check what's meant to be as it
    /// is, by what it is in the scene: small text on a small screen that's shown, say, which can still be over other
    /// text. Of several smallest sizes the biggest counts.
    public static func inspect(
        _ composition: Composition, lasting length: Length, in size: Size, for checks: Set<Check>,
        every step: Length = .milliseconds(100), ignoring isIgnored: (Identity, Check) -> Bool = { _, _ in false }
    ) -> [Finding] {
        // A step that takes no time would never get to the end.
        let step = max(step, .milliseconds(1))
        struct Key: Hashable {
            let check: Int
            let texts: [Identity]
        }
        struct Open {
            let from: Moment
            var last: Moment
            var kind: Finding.Kind
            var worstAt: Moment
        }
        let frame = Rect(origin: .zero, size: size)
        let smallest: Double? = checks.compactMap { if case .minimumTextSize(let size) = $0 { size } else { nil } }.max()
        var (open, found, before): ([Key: Open], [Finding], [Identity: Rect]) = ([:], [], [:])
        var moment = Moment.start
        let end = Moment.start + length
        while moment < end {
            // Every text there to be read, with its frame, and whether something it shows through cuts it.
            var texts: [(text: Picture.Text, frame: Rect, isCut: Bool)] = []
            func add(_ items: Picture.Items, isCut: Bool) {
                for item in items.all {
                    switch item {
                    // What's drawn after a text, solid and all over it, hides it: it isn't there to be read.
                    case .rectangle(let box)
                    where box.opacity.value >= 0.99 && box.rotation == .zero && box.stroke == nil && box.isSolid:
                        let (width, height) = (box.size.width.points, box.size.height.points)
                        let cover = Rect(
                            origin: Point(x: box.center.x - width / 2, y: box.center.y - height / 2), size: box.size)
                        texts.removeAll { cover.holds($0.frame) }
                    case .text(let text)
                    where text.opacity.value >= 0.9 && !text.string.isEmpty && text.rotation == .zero:
                        let (width, height) = (text.size.width.points, text.size.height.points)
                        let origin = Point(x: text.center.x - width / 2, y: text.center.y - height / 2)
                        texts.append((text, Rect(origin: origin, size: text.size), isCut))
                    case .masked(let masked):
                        // Only what shows through: what's all outside it isn't there.
                        let count = texts.count
                        add(masked.items, isCut: true)
                        // What's in it may have hidden some of what was there before it: fewer than there were.
                        let first = min(count, texts.count)
                        // Through one box, only the part of each that's in it; through anything else, as far as it
                        // reaches.
                        let boxes = masked.mask.all.compactMap { item -> Rect? in
                            guard case .rectangle(let box) = item, box.rotation == .zero else { return nil }
                            let (width, height) = (box.size.width.points, box.size.height.points)
                            return Rect(origin: Point(x: box.center.x - width / 2, y: box.center.y - height / 2), size: box.size)
                        }
                        if boxes.count == 1, masked.mask.all.count == 1 {
                            texts.replaceSubrange(
                                first...,
                                with: texts[first...].compactMap { text in
                                    text.frame.part(in: boxes[0]).map { (text.text, $0, true) }
                                })
                        } else if let through = Picture.bounds(of: masked.mask) {
                            texts.replaceSubrange(first..., with: texts[first...].filter { $0.frame.meets(through) })
                        }
                    case .filtered(let filtered): add(filtered.items, isCut: isCut)
                    case .text, .rectangle, .path: break
                    }
                }
            }
            add(composition.picture(at: moment).items, isCut: false)
            var now: [Key: Finding.Kind] = [:]
            for (place, (text, rect, isCut)) in texts.enumerated() {
                if let smallest, !isIgnored(text.identity, .minimumTextSize(smallest)) {
                    let height = text.font.size.points * text.scale
                    if height < smallest { now[Key(check: 0, texts: [text.identity])] = .small(text.string, height: height) }
                }
                // Resting there: where it was a moment ago.
                if checks.contains(.textPastFrame), !isCut, !isIgnored(text.identity, .textPastFrame),
                    before[text.identity] == rect, rect.meets(frame),
                    !frame.holds(rect)
                {
                    now[Key(check: 1, texts: [text.identity])] = .pastFrame(text.string)
                }
                guard checks.contains(.textOverlap), !isIgnored(text.identity, .textOverlap) else { continue }
                for (other, otherRect, _) in texts[(place + 1)...] where !isIgnored(other.identity, .textOverlap) {
                    let smaller = min(rect.area, otherRect.area)
                    let shared = rect.shared(otherRect)
                    // Lines set close share a little of their height: only more than that is one over another.
                    guard smaller > 0, shared > 0.2 * smaller else { continue }
                    // The same words drawn again where they are look like themselves.
                    if text.string == other.string, shared > 0.9 * smaller { continue }
                    now[Key(check: 2, texts: [text.identity, other.identity])] = .overlap(
                        text.string, other.string, most: shared / smaller)
                }
            }
            for (key, kind) in now {
                var kept = open[key] ?? Open(from: moment, last: moment, kind: kind, worstAt: moment)
                kept.last = moment
                if kind.isWorse(than: kept.kind) { (kept.kind, kept.worstAt) = (kind, moment) }
                open[key] = kept
            }
            for (key, kept) in open where now[key] == nil {
                found.append(Finding(kind: kept.kind, from: kept.from, until: kept.last + step, worstAt: kept.worstAt))
                open[key] = nil
            }
            before = Dictionary(texts.map { ($0.text.identity, $0.frame) }, uniquingKeysWith: { first, _ in first })
            moment = moment + step
        }
        found += open.values.map {
            Finding(kind: $0.kind, from: $0.from, until: min(end, $0.last + step), worstAt: $0.worstAt)
        }
        return found.sorted { ($0.from, $0.until) < ($1.from, $1.until) }
    }
}

extension Inspection.Finding.Kind {
    /// Whether it's further from right than the same finding at another moment.
    fileprivate func isWorse(than other: Self) -> Bool {
        switch (self, other) {
        case (.overlap(_, _, let most), .overlap(_, _, let otherMost)): most > otherMost
        case (.small(_, let height), .small(_, let otherHeight)): height < otherHeight
        default: false
        }
    }
}

extension Picture.Rectangle {
    /// Whether it's painted in one colour that nothing shows through.
    fileprivate var isSolid: Bool {
        switch paint {
        case .color(let color): color.alpha.value >= 0.99
        // A photograph or a film has no holes.
        case .picture: true
        case .gradient: false
        }
    }
}

extension Rect {
    fileprivate var area: Double { size.width.points * size.height.points }
    fileprivate var right: Double { origin.x + size.width.points }
    fileprivate var bottom: Double { origin.y + size.height.points }
    /// How much of it is in another.
    fileprivate func shared(_ other: Rect) -> Double {
        let width = min(right, other.right) - max(origin.x, other.origin.x)
        let height = min(bottom, other.bottom) - max(origin.y, other.origin.y)
        return width > 0 && height > 0 ? width * height : 0
    }
    /// The part of it that's in another; none when they don't meet.
    fileprivate func part(in other: Rect) -> Rect? {
        let (left, top) = (max(origin.x, other.origin.x), max(origin.y, other.origin.y))
        let (width, height) = (min(right, other.right) - left, min(bottom, other.bottom) - top)
        guard width > 0, height > 0 else { return nil }
        return Rect(
            origin: Point(x: left, y: top), size: Size(width: Distance(clamping: width), height: Distance(clamping: height)))
    }
    fileprivate func holds(_ other: Rect) -> Bool {
        other.origin.x >= origin.x && other.origin.y >= origin.y && other.right <= right && other.bottom <= bottom
    }
}

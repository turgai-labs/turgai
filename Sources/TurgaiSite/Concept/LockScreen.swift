import Elementary

/// A lock screen as the concept draws it: the owner's photo, and over it, in the phone's column, the one thing that
/// leads, the clock or a thing in its moment, and under it the subtitle's lines. The sizes are the type scale's,
/// grown with the device; the leading line is measured to fill the column when the page is built.
struct LockScreen: HTML {
    /// What the lock screen is on: its size, its corners, and where the phone's column sits on it.
    enum Device {
        case phone, tablet, home, pc

        var width: Double {
            switch self {
            case .phone: 375
            case .tablet: 1180
            case .home: 544
            case .pc: 2560
            }
        }

        var height: Double {
            switch self {
            case .phone: 667
            case .tablet: 820
            case .home: 544
            case .pc: 1440
            }
        }

        var radius: Double {
            switch self {
            case .phone: 39
            case .tablet, .home: 29
            case .pc: 0
            }
        }

        /// How much bigger everything is than on the phone: the home device is read from across a room, so it shows
        /// the phone's column enlarged to its width.
        var growth: Double { self == .home ? width / 375 : 1 }

        /// Where the column starts: the screen's margins, the phone's proportion rounded to the space scale; the home
        /// device's are the phone's, grown.
        var columnLeft: Double {
            switch self {
            case .phone, .home: 16 * growth
            case .tablet: 48
            case .pc: 96
            }
        }

        var columnTop: Double {
            switch self {
            case .phone, .home: 48 * growth
            case .tablet: 64
            case .pc: 96
            }
        }
        var columnWidth: Double { 343 * growth }
    }

    /// The owner's photo, how it's treated so the words read on it, and the two inks the words take from it.
    struct Backdrop {
        /// The photo, in the site's resources: a JPEG with an AVIF beside it; none at night, when only the words show.
        let file: String?
        /// What stands in front of the clock, cut out of the photo: a PNG with an AVIF beside it.
        var cutout: String? = nil
        /// Locked, the photo is not processed: lifted, softened, less colour (States). Recognised, it is shown as it is.
        var treatment: String? = Backdrop.locked
        static let locked = "contrast(.36) saturate(.6) brightness(1.27)"
        /// The words' colour, and the clock's.
        let ink: String
        let clockInk: String
    }

    /// The line that leads.
    enum Lead {
        /// The time, in Archivo narrowed to `stretch` %, filling the column.
        case clock(String, stretch: Double)
        /// A thing in its moment: its name, its value at the clock's size (smaller if longer, never cut), how far it is.
        case thing(name: String, value: String, progress: Progress)
    }

    /// How far a thing in its moment has come: a bar, a row of marks with the ring where it waits for you, or nothing.
    enum Progress {
        case bar(Double)
        case waiting(done: Int, of: Int)
        case none
    }

    /// A thing the owner keeps on the lock screen, under the subtitle: its name, its value, and a line.
    struct Kept {
        enum Value {
            case number(String)
            /// Patterns' row of marks, set on the value's cap height.
            case marks(done: Int, of: Int)
        }

        let name: String
        let value: Value
        let line: String
    }

    let device: Device
    let backdrop: Backdrop
    let lead: Lead
    let lines: [String]
    /// What the owner keeps there, two to a row.
    var kept: [Kept] = []
    /// The time in the status bar, on a phone showing a thing in its moment.
    var status: String? = nil
    /// How wide it's drawn on the page.
    let shownWidth: Double
    /// The leading line's size and how far it hangs left, measured when the page is built.
    private let leadSize: Double
    private let leadHang: Double

    init(
        device: Device, backdrop: Backdrop, lead: Lead, lines: [String], kept: [Kept] = [], status: String? = nil, shownWidth: Double
    ) throws {
        self.device = device
        self.backdrop = backdrop
        self.lead = lead
        self.lines = lines
        self.kept = kept
        self.status = status
        self.shownWidth = shownWidth
        switch lead {
        case .clock(let time, let stretch):
            // "00:00" fills the column, so every time of day is the same width
            leadSize =
                try TextFit.size(filling: device.columnWidth, with: "00:00", in: .archivo, weight: 800, stretch: stretch, tracking: -0.05)
                * 0.998
            leadHang = try TextFit.leftBearing(of: time, in: .archivo, weight: 800, stretch: stretch)
        case .thing(_, let value, _):
            // the clock's size, made smaller a point at a time until the value fits the column
            var size = TypeStep.display.size * device.growth
            while size > 20, try TextFit.advance(of: value, in: .geist, size: size, weight: 700) - 0.04 * size * Double(value.count) > device.columnWidth {
                size -= 1
            }
            leadSize = size
            leadHang = try TextFit.leftBearing(of: value, in: .geist, weight: 700)
        }
    }

    var body: some HTML {
        let scale = shownWidth / device.width
        let grow = device.growth
        div(.style("width:\((device.width * scale).cssNumber)px;height:\((device.height * scale).cssNumber)px;overflow:hidden")) {
            div(.style("transform:scale(\(scale.cssNumber));transform-origin:0 0")) {
                div(
                    .class("ls ls-\(device)"),
                    .style(
                        "width:\(device.width.cssNumber)px;height:\(device.height.cssNumber)px;border-radius:\(device.radius.cssNumber)px;--c:\(backdrop.ink);--cc:\(backdrop.clockInk)"
                    )
                ) {
                    let filter = backdrop.treatment.map { ";filter:\($0)" } ?? ""
                    if let file = backdrop.file {
                        div(.class("ls-photo"), .style("background-image:\(ConceptPath.imageSet(file, "jpg"))\(filter)")) {}
                    }
                    if let cutout = backdrop.cutout {
                        div(.class("ls-front"), .style("background-image:\(ConceptPath.imageSet(cutout, "png"))\(filter)")) {}
                    }
                    if let status { span(.class("ls-t ls-status")) { status } }
                    div(
                        .class("ls-ink"),
                        .style("left:\(device.columnLeft.cssNumber)px;top:\(device.columnTop.cssNumber)px;width:\(device.columnWidth.cssNumber)px")
                    ) {
                        LockLead(lead: lead, size: leadSize, hang: leadHang, grow: grow)
                        div(.class("ls-sub ls-up"), .style("margin-top:\((32 * grow).cssNumber)px;row-gap:\((12 * grow).cssNumber)px")) {
                            for line in lines {
                                span(.class("ls-t"), .style("font-size:\((TypeStep.title.size * grow).cssNumber)px")) { line }
                            }
                        }
                        if !kept.isEmpty { LockKept(kept: kept, grow: grow) }
                    }
                }
            }
        }
    }
}

private struct LockLead: HTML {
    let lead: LockScreen.Lead
    let size: Double
    let hang: Double
    let grow: Double

    var body: some HTML {
        switch lead {
        case .clock(let time, let stretch):
            div(
                .class("ls-clock ls-arch ls-t ls-back"),
                .style(
                    "font-size:\(size.rounded(to: 1).cssNumber)px;font-variation-settings:'wdth' \(stretch.cssNumber);margin-left:-\(hang.rounded(to: 4).cssNumber)em"
                )
            ) { time }
        case .thing(let name, let value, let progress):
            div(.class("ls-name ls-t"), .style("font-size:\((TypeStep.headline.size * grow).cssNumber)px")) { name }
            div(
                .class("ls-clock ls-t ls-back"),
                .style("font-size:\(size.cssNumber)px;margin-top:\((16 * grow).cssNumber)px;margin-left:-\(hang.rounded(to: 3).cssNumber)em")
            ) { value }
            switch progress {
            case .bar(let part):
                div(.class("ls-bar ls-back"), .style("height:\((8 * grow).cssNumber)px;margin-top:\((16 * grow).cssNumber)px")) {
                    i(.style("width:\((part * 100).cssNumber)%")) {}
                }
            case .waiting(let done, let count):
                div(.class("ls-back"), .style("margin-top:\((16 * grow).cssNumber)px")) {
                    span(.class("ls-marks ls-lead-marks"), .style("gap:\((8 * grow).cssNumber)px")) {
                        for index in 0..<count {
                            i(
                                .class(index < done ? "ls-mk on" : index == done ? "ls-mk ring" : "ls-mk"),
                                .style("width:\((16 * grow).cssNumber)px;height:\((16 * grow).cssNumber)px;border-width:\((16 * grow / 7).rounded(to: 1).cssNumber)px")
                            ) {}
                        }
                    }
                }
            case .none:
                EmptyHTML()
            }
        }
    }
}

/// The kept things, two to a row: name, value, line, in the words' colour.
private struct LockKept: HTML {
    let kept: [LockScreen.Kept]
    let grow: Double

    var body: some HTML {
        div(
            .class("ls-things"),
            .style("margin-top:\((32 * grow).cssNumber)px;column-gap:\((12 * grow).cssNumber)px;row-gap:\((24 * grow).cssNumber)px")
        ) {
            for thing in kept {
                div(.class("ls-cell ls-up"), .style("row-gap:\((8 * grow).cssNumber)px")) {
                    span(.class("ls-nm ls-t"), .style("font-size:\((TypeStep.text.size * grow).cssNumber)px")) { thing.name }
                    switch thing.value {
                    case .number(let value):
                        b(.class("ls-val ls-t"), .style("font-size:\((TypeStep.headline.size * grow).cssNumber)px")) { value }
                    case .marks(let done, let count):
                        b(.class("ls-val ls-mval"), .style("height:\((34 * 0.71 * grow).rounded(to: 1).cssNumber)px")) {
                            span(.class("ls-marks"), .style("gap:\((8 * grow).cssNumber)px")) {
                                for index in 0..<count {
                                    i(
                                        .class(index < done ? "ls-mk on" : "ls-mk"),
                                        .style("width:\((12 * grow).cssNumber)px;height:\((12 * grow).cssNumber)px;border-width:\(max(1.5, 12 * grow / 7).rounded(to: 1).cssNumber)px")
                                    ) {}
                                }
                            }
                        }
                    }
                    span(.class("ls-mt ls-t"), .style("font-size:\((TypeStep.text.size * grow).cssNumber)px")) { thing.line }
                }
            }
        }
    }
}

extension Double {
    /// The number to `places` decimal places.
    func rounded(to places: Int) -> Double {
        let factor = (0..<places).reduce(1.0) { value, _ in value * 10 }
        return (self * factor).rounded() / factor
    }
}

/// A lock screen with its screen margins shown in blue, at the side and above.
struct MarginsShown: HTML {
    let lock: LockScreen

    var body: some HTML {
        let scale = lock.shownWidth / lock.device.width
        // clipped to the device's corners, as drawn
        div(.class("margins-shown"), .style("border-radius:\((lock.device.radius * scale).cssNumber)px")) {
            lock
            i(.class("side"), .style("width:\((lock.device.columnLeft * scale).cssNumber)px")) {}
            i(.class("above"), .style("height:\((lock.device.columnTop * scale).cssNumber)px")) {}
        }
    }
}

/// Whose the owners' photos are that the concept's lock screens are drawn on.
struct OwnerPhotos: HTML {
    static let photos: [(author: String, page: String)] = [
        ("Jonas Allert", "https://unsplash.com/photos/green-lake-near-mountain-during-daytime-k94wMXMHFbE"),
        ("Fernando Strabuli", "https://unsplash.com/photos/view-of-mountains-from-grass-field-P9Ujxu_UmiA"),
        ("Benjamin Knöll", "https://unsplash.com/photos/a-grassy-field-with-trees-and-mountains-in-the-background-HKoNKJCehio"),
        ("Daniel Seßler", "https://unsplash.com/photos/reflections-of-mountains-on-calm-body-of-water-DiVv1U3nXAo"),
        ("Danny Giebe", "https://unsplash.com/photos/snow-covered-mountain-under-cloudy-sky-during-daytime-SsV8UN_R1nY"),
        ("Tobias Reich", "https://unsplash.com/photos/green-trees-near-lake-and-mountain-range-c9IVZkMmYp8"),
        ("Daniel Seßler", "https://unsplash.com/photos/aerial-photo-of-cityscape-during-nighttime-C6l894Q7wpI"),
        ("ian kelsall", "https://unsplash.com/photos/aerial-view-of-city-buildings-during-sunset-MEUvVqkU3QI"),
        ("Nagarjun Kogaravalli Sathyanarayana", "https://unsplash.com/photos/brown-and-green-concrete-building-5MC-ltl4LZg"),
        ("Vinay Chavan", "https://unsplash.com/photos/green-dome-building-under-blue-sky-during-daytime-IKqTJX0Y0lU"),
    ]

    var body: some HTML {
        "Owner photos (Unsplash License): "
        for (index, photo) in Self.photos.enumerated() {
            if index > 0 { " · " }
            a(.href(photo.page)) { photo.author }
        }
        "."
    }
}

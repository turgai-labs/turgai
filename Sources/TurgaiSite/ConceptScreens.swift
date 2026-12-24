import Elementary

/// The concept's phone, tablet and home device with the story's two objects on them, as the design system draws them: each
/// has the same Board, in points of the phone's screen.
struct ConceptScreens: HTML {
    var body: some HTML {
        div(.class("screens"), .init(name: "aria-hidden", value: "true")) {
            span(.class("screens-label")) { "Concept" }
            div(.class("screen screen-tablet")) {
                div(.class("tablet-bar")) {
                    b { "Board" }
                    b { "Apps" }
                    span { "Thu 26 Nov · 16:42" }
                    i {}
                }
                Board()
            }
            div(.class("screen screen-home")) { Board() }
            div(.class("screen screen-phone")) {
                HTMLRaw(PhoneBody.drawing)
                div(.class("phone-screen")) {
                    Board()
                    span(.class("phone-time")) { "16:42" }
                    HTMLRaw(PhoneBody.status)
                }
            }
        }
    }
}

/// The owner's Board: the weather leads, and the workouts are next to the shopping.
private struct Board: HTML {
    var body: some HTML {
        div(.class("board")) {
            div(.class("board-words")) {
                span { "Board" }
                span { "Apps" }
            }
            div(.class("board-day")) { "Thursday 26 November" }
            div(.class("widgets")) {
                Widget(kind: "weather", name: "Weather", value: "6 °C", line: "Sun · Munich")
                Widget(kind: "workouts", name: "Workouts", value: "Run", line: "6 km, easy pace")
                Widget(kind: "shopping", name: "Shopping", value: "6 items", line: "Oat milk added")
                Widget(kind: "stays", name: "Stays · 24–28 Dec", value: "Garmisch", line: "3 stays from €140 · 2 guests")
            }
        }
    }
}

/// An object's widget: its name, what leads, and a line.
private struct Widget: HTML {
    let kind, name, value, line: String

    var body: some HTML {
        div(.class("widget widget-\(kind)")) {
            small { name }
            b { value }
            span { line }
        }
    }
}

/// The phone around its screen, by the measures of the device's own model: millimetres, from the screen's top left. A
/// 5-inch screen, the conversation key under it, the volume on the left, and the side and camera buttons on the right.
private enum PhoneBody {
    static let drawing = """
        <svg class="phone-body" viewBox="-2.7 -2.1 67.66 134.07">
        <path d="M-2.7 21.5h1.2v11.6h-1.2zM-2.7 35.8h1.2v11.6h-1.2zM63.76 25.4h1.2v18.1h-1.2z" fill="\(Tokens.deviceButton)"/>
        <path d="M63.76 84.69h1.2v17.1h-1.2z" fill="\(Tokens.deviceShutter)"/>
        <rect x="-2.1" y="-2.1" width="66.46" height="134.07" rx="8.6" fill="\(Tokens.deviceEdge)"/>
        <rect x="-1" y="-1" width="64.26" height="112.69" rx="7.5" fill="\(Tokens.black)"/>
        <rect x="16.94" y="114.59" width="28.39" height="13.48" rx="2.2" fill="\(Tokens.black)"/>
        <g transform="translate(28.64 118.84) scale(.2076)" fill="none" stroke="\(Tokens.ink400)" stroke-width="2" stroke-linecap="round">\(IconSet.shapes("mic"))</g>
        </svg>
        """

    /// What's at the top right of the screen: the signal, the battery and the camera.
    static let status = """
        <svg class="phone-status" viewBox="0 0 375 667"><g fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
        <g transform="translate(267.6 18.6) scale(.833)">\(IconSet.shapes("wifi"))</g>
        <g transform="translate(294.5 16.6)">\(IconSet.shapes("battery"))</g></g>
        <circle cx="346" cy="28.6" r="14.1" fill="\(Tokens.black)"/></svg>
        """
}

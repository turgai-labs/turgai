import SnapshotTesting
import SwiftUI
import Testing
import TurgaiDesign

#if os(iOS)
    import UIKit
#else
    import AppKit
#endif

/// Every picture test, one at a time: on iOS they size the window, which a test drawing meanwhile
/// would be drawn in.
@MainActor
@Suite(.serialized)
enum ScreenPictures {}

/// How the tests take their pictures. A screen is drawn in the window of the app hosting the tests,
/// the screen tests' empty host, sized to each window size an app is given, so what the system
/// draws only in an app's window is in it: split views, toolbars, glass, and the size class the
/// system gives that window. An element is drawn at the size it takes. Each picture is named for
/// the window size, or for an element the device, and how it's looked at.
@MainActor
enum Picture {
    /// The device the pictures are drawn on, as their names say it: the simulator's, its name in
    /// lowercase words joined by dashes, `iphone-17`; on a Mac, `mac`.
    static var device: String {
        #if os(iOS)
            let name = ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] ?? "iphone"
            return name.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: "-")
        #else
            return "mac"
        #endif
    }

    /// Whether the pictures are drawn in an app, as a whole screen needs: on iOS, in the host.
    nonisolated static var drawsInApp: Bool {
        #if os(iOS)
            true
        #else
            false
        #endif
    }

    /// How a screen is looked at: as it is, with its measures, in the dark, with large text.
    enum Look: CaseIterable {
        case plain
        case measured
        case dark
        case largeText

        /// Its picture's name, for a screen called `screen`.
        func name(of screen: String) -> String {
            switch self {
            case .plain: screen
            case .measured: "\(screen)-measured"
            case .dark: "\(screen)-dark"
            case .largeText: "\(screen)-large-text"
            }
        }

        var scheme: ColorScheme { self == .dark ? .dark : .light }
        var textSize: DynamicTypeSize { self == .largeText ? .xxxLarge : .large }
    }

    /// A window's size, as the system gives an app one: a phone's width; between, where a split may or
    /// may not open; wide.
    enum WindowSize: CaseIterable {
        case narrow
        case middle
        case wide

        /// Its name, as its pictures are named.
        var name: String {
            switch self {
            case .narrow: "narrow"
            case .middle: "middle"
            case .wide: "wide"
            }
        }

        var points: CGSize {
            switch self {
            case .narrow: CGSize(width: 402, height: 874)
            case .middle: CGSize(width: 744, height: 1000)
            case .wide: CGSize(width: 1024, height: 768)
            }
        }
    }

    /// The screen `make` makes, made anew for each picture so what one picture's screen does to its
    /// state can't reach the next, filling the window at each window size, on its space's ground,
    /// the field of `hue` under the system's thin material, checked against its recorded picture in
    /// each look. A size the window can't hold isn't drawn, and why is recorded.
    static func assertScreen(
        hue: SpaceHue, sizes: [WindowSize] = WindowSize.allCases, showing shown: String? = nil,
        fileID: StaticString = #fileID, file: StaticString = #filePath, testName: String = #function,
        line: UInt = #line, column: UInt = #column, _ make: () throws -> some View
    ) async throws {
        let place = Place(fileID: fileID, file: file, testName: testName, line: line, column: column)
        for size in sizes {
            guard await window(sized: size) else { continue }
            for look in Look.allCases {
                let screen = try make()
                    .environment(\.showsMeasures, look == .measured)
                    .dynamicTypeSize(look.textSize)
                    .background { Ground(hue: hue) }
                await check(
                    screen, in: Frame(size: size.points, narrow: size == .narrow),
                    named: look.name(of: size.name + (shown.map { "-\($0)" } ?? "")),
                    look: look, at: place)
            }
        }
    }

    /// `view` at the size it takes, checked against its recorded picture `name`; its measures shown,
    /// or not.
    static func assertElement(
        _ view: some View, named name: String, measured: Bool = false, fileID: StaticString = #fileID,
        file: StaticString = #filePath, testName: String = #function, line: UInt = #line, column: UInt = #column
    ) async {
        let element = view.environment(\.showsMeasures, measured).padding(2)
        let size = fitting(element)
        await check(
            placed(element), in: Frame(size: size), named: "\(name)-\(device)", look: .plain,
            at: Place(fileID: fileID, file: file, testName: testName, line: line, column: column))
    }

    /// What a picture is drawn in: its size, and, for a screen, whether it's narrow, as the system
    /// says a window of that width is; none said for an element.
    struct Frame {
        let size: CGSize
        var narrow: Bool?
    }

    /// Where in the tests a picture is checked.
    struct Place {
        let fileID: StaticString
        let file: StaticString
        let testName: String
        let line: UInt
        let column: UInt
    }

    #if os(iOS)
        /// The host's window, which the pictures are drawn in.
        private static var window: UIWindow? {
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?.keyWindow
        }

        /// Whether the host's window holds a frame of `size`: the window can't be sized by an app, so
        /// each size is a frame inside it, and the host runs on a device whose window holds the
        /// largest. Why not, recorded.
        private static func window(sized size: WindowSize) async -> Bool {
            guard let bounds = window?.bounds.size else {
                Issue.record("There's no window to draw in: the tests run without their host")
                return false
            }
            guard bounds.width >= size.points.width, bounds.height >= size.points.height else {
                Issue.record("The window, \(bounds), can't hold \(size.name), \(size.points): run on a larger iPad")
                return false
            }
            return true
        }

        /// A moment, for the window to settle.
        private static func pause(_ moment: Duration) async {
            do {
                try await Task.sleep(for: moment)
            } catch {
                return
            }
        }

        /// `view` as the host's window shows it, in `look`: made the window's content, laid out and
        /// drawn as the system draws it, and its top-leading `size` checked against its recorded picture.
        /// `view` drawn in a frame of `frame`'s size at the top leading corner of the host's window, in
        /// `look`, with the size class the system gives a window of that width: laid out and drawn as
        /// the system draws it, and checked against its recorded picture.
        private static func check(
            _ view: some View, in frame: Frame, named name: String, look: Look, at place: Place
        ) async {
            guard let window else {
                Issue.record("There's no window to draw in: the tests run without their host")
                return
            }
            let shown = UIHostingController(rootView: view.environment(\.colorScheme, look.scheme))
            shown.overrideUserInterfaceStyle = look.scheme == .dark ? .dark : .light
            shown.traitOverrides.preferredContentSizeCategory = look == .largeText ? .extraExtraExtraLarge : .large
            if let narrow = frame.narrow {
                shown.traitOverrides.horizontalSizeClass = narrow ? .compact : .regular
                shown.traitOverrides.verticalSizeClass = .regular
            }
            let holder = UIViewController()
            holder.addChild(shown)
            shown.view.frame = CGRect(origin: .zero, size: frame.size)
            holder.view.addSubview(shown.view)
            shown.didMove(toParent: holder)
            window.rootViewController = holder
            window.layoutIfNeeded()
            // Its bars, its toolbar and what's in them come a moment after it's shown.
            // What's opened once it's shown comes a moment after that.
            await pause(.milliseconds(800))
            // In the standard range, as a picture is kept and compared: the same each time it's drawn.
            let format = UIGraphicsImageRendererFormat(for: window.traitCollection)
            format.preferredRange = .standard
            let picture = UIGraphicsImageRenderer(bounds: CGRect(origin: .zero, size: frame.size), format: format)
                .image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
            // Glass and materials vary by a little from one drawing to the next, past what can be seen.
            assertSnapshot(
                of: picture, as: .image(precision: 0.99, perceptualPrecision: 0.98), named: name,
                fileID: place.fileID, file: place.file,
                testName: place.testName, line: place.line, column: place.column)
        }

        /// An element as the window shows it: at its top leading corner, past its safe area, where its
        /// picture is taken.
        private static func placed(_ element: some View) -> some View {
            element.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).ignoresSafeArea()
        }

        /// The size `view` takes.
        private static func fitting(_ view: some View) -> CGSize {
            UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: 2000, height: 4000))
        }
    #else
        /// A Mac's screens are its own windows, not these: nothing's sized.
        private static func window(sized size: WindowSize) async -> Bool { false }

        private static func check(
            _ view: some View, in frame: Frame, named name: String, look: Look, at place: Place
        ) async {
            let seen = view.environment(\.colorScheme, look.scheme)
            let hosting = NSHostingView(rootView: seen)
            hosting.frame = CGRect(origin: .zero, size: frame.size)
            hosting.appearance = NSAppearance(named: look.scheme == .dark ? .darkAqua : .aqua)
            assertSnapshot(
                of: hosting, as: .image, named: name, fileID: place.fileID, file: place.file,
                testName: place.testName, line: place.line, column: place.column)
        }

        /// An element as it's drawn on a Mac: as it is.
        private static func placed(_ element: some View) -> some View { element }

        /// The size `view` takes.
        private static func fitting(_ view: some View) -> CGSize {
            NSHostingView(rootView: view).fittingSize
        }
    #endif
}

/// A space's ground, as its side draws it: its field, under the system's thin material.
private struct Ground: View {
    let hue: SpaceHue

    var body: some View {
        ZStack {
            WorkingField(hue: hue)
            Rectangle().fill(.ultraThinMaterial)
        }
    }
}

import SnapshotTesting
import SwiftUI
import TurgaiDesign

#if os(iOS)
    import UIKit
#else
    import AppKit
#endif

/// How the tests take their pictures: what's drawn, sized as it's shown, on the device the tests run
/// on, each picture named for it and how it's looked at. The design book shows the iPhone's, as
/// they're recorded.
@MainActor
enum Picture {
    /// The device the pictures are drawn on, as their names say it.
    #if os(iOS)
        static let device = "iphone"
    #else
        static let device = "mac"
    #endif

    /// A phone's screen: 402 by 874 points.
    static let phone = CGSize(width: 402, height: 874)

    /// How a screen is looked at: as it is, with its measures, in the dark, with large text.
    enum Look: CaseIterable {
        case plain
        case measured
        case dark
        case largeText

        /// Its picture's name, on `device`.
        func name(on device: String) -> String {
            switch self {
            case .plain: device
            case .measured: "\(device)-measured"
            case .dark: "\(device)-dark"
            case .largeText: "\(device)-large-text"
            }
        }

        var scheme: ColorScheme { self == .dark ? .dark : .light }
        var textSize: DynamicTypeSize { self == .largeText ? .xxxLarge : .large }
    }

    /// `view` filling a phone's screen on its space's ground, the field of `hue` under the system's
    /// thin material, rows a finger's worth tall, checked against its recorded picture in each look.
    static func assertScreen(
        _ view: some View, hue: SpaceHue, fileID: StaticString = #fileID, file: StaticString = #filePath,
        testName: String = #function, line: UInt = #line, column: UInt = #column
    ) {
        for look in Look.allCases {
            let screen =
                view
                .environment(\.rowInset, Spacing.medium)
                .environment(\.showsMeasures, look == .measured)
                .dynamicTypeSize(look.textSize)
                .frame(width: phone.width, height: phone.height)
                .background { Ground(hue: hue) }
            check(
                screen, size: phone, named: look.name(on: device), look: look,
                at: Place(fileID: fileID, file: file, testName: testName, line: line, column: column))
        }
    }

    /// `view` at the size it takes, checked against its recorded picture `name`; its measures shown,
    /// or not.
    static func assertElement(
        _ view: some View, named name: String, measured: Bool = false, fileID: StaticString = #fileID,
        file: StaticString = #filePath, testName: String = #function, line: UInt = #line, column: UInt = #column
    ) {
        let element = view.environment(\.showsMeasures, measured).padding(2)
        check(
            element, size: fitting(element), named: "\(name)-\(device)", look: .plain,
            at: Place(fileID: fileID, file: file, testName: testName, line: line, column: column))
    }

    /// Where in the tests a picture is checked.
    struct Place {
        let fileID: StaticString
        let file: StaticString
        let testName: String
        let line: UInt
        let column: UInt
    }

    private static func check(_ view: some View, size: CGSize, named name: String, look: Look, at place: Place) {
        let seen = view.environment(\.colorScheme, look.scheme)
        #if os(iOS)
            let style: UIUserInterfaceStyle = look.scheme == .dark ? .dark : .light
            let controller = UIHostingController(rootView: seen)
            controller.overrideUserInterfaceStyle = style
            let traits = UITraitCollection {
                $0.userInterfaceStyle = style
                $0.preferredContentSizeCategory = look == .largeText ? .extraExtraExtraLarge : .large
            }
            assertSnapshot(
                of: controller, as: .image(on: ViewImageConfig(safeArea: .zero, size: size, traits: traits)),
                named: name, fileID: place.fileID, file: place.file, testName: place.testName, line: place.line,
                column: place.column)
        #else
            let hosting = NSHostingView(rootView: seen)
            hosting.frame = CGRect(origin: .zero, size: size)
            hosting.appearance = NSAppearance(named: look.scheme == .dark ? .darkAqua : .aqua)
            assertSnapshot(
                of: hosting, as: .image, named: name, fileID: place.fileID, file: place.file,
                testName: place.testName, line: place.line, column: place.column)
        #endif
    }

    /// The size `view` takes.
    private static func fitting(_ view: some View) -> CGSize {
        #if os(iOS)
            UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: 2000, height: 4000))
        #else
            NSHostingView(rootView: view).fittingSize
        #endif
    }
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

import AnyLanguageModel
import DiscoverableActors
import Foundation
import Mosaic

// A preview is looked at, not used: opened, it's its page. So it shows only what's read at a
// glance, words, pictures and lines, side by side, one under another or in a grid; nothing in it
// is pressed, typed in or chosen, and nothing scrolls. Three levels deep, as a layout is.

/// What a page's preview shows, top to bottom.
@Generable(description: "What a page's preview shows, top to bottom: words, pictures and lines, read at a glance.")
@Describable
public struct PreviewLayout: Codable, Sendable, Equatable {
    /// What it shows, top to bottom.
    @Guide(description: "What it shows, top to bottom.")
    public var items: [PreviewItem]
}

/// Something a preview shows.
@Generable(description: "Something a preview shows.")
@Describable
public enum PreviewItem: Codable, Sendable, Equatable {
    /// Words to read, in a style and colour.
    case text(id: String? = nil, words: String, style: TextStyle = .body, color: TextColor = .primary)
    /// A picture from the web, at an http or https `url`, `description` saying what it shows, `width` points wide, or as wide as there's room for.
    case image(
        id: String? = nil, url: String, description: String, aspectRatio: AspectRatio = .original, fit: ImageFit = .fit,
        width: Double? = nil)
    /// A line between what's before it and what's after.
    case divider(id: String? = nil)
    /// Things side by side, left to right, aligned, `spacing` points apart.
    case row(id: String? = nil, items: [PreviewInner], alignment: RowAlignment = .center, spacing: Double = 12)
    /// Things one under another, top to bottom, aligned, `spacing` points apart.
    case column(id: String? = nil, items: [PreviewInner], alignment: ColumnAlignment = .center, spacing: Double = 12)
    /// `cells` in reading order, `columns` to a row, every column the same width, `spacing` points apart.
    case grid(id: String? = nil, columns: Int, cells: [PreviewInner], spacing: Double = 12)
}

/// Something inside a preview's row, column or grid.
@Generable(description: "Something inside a preview's row, column or grid.")
@Describable
public enum PreviewInner: Codable, Sendable, Equatable {
    /// Words to read, in a style and colour.
    case text(id: String? = nil, words: String, style: TextStyle = .body, color: TextColor = .primary)
    /// A picture from the web, at an http or https `url`, `description` saying what it shows, `width` points wide, or as wide as there's room for.
    case image(
        id: String? = nil, url: String, description: String, aspectRatio: AspectRatio = .original, fit: ImageFit = .fit,
        width: Double? = nil)
    /// A line between what's before it and what's after.
    case divider(id: String? = nil)
    /// Things side by side, left to right, aligned, `spacing` points apart.
    case row(id: String? = nil, items: [PreviewLeaf], alignment: RowAlignment = .center, spacing: Double = 12)
    /// Things one under another, top to bottom, aligned, `spacing` points apart.
    case column(id: String? = nil, items: [PreviewLeaf], alignment: ColumnAlignment = .center, spacing: Double = 12)
    /// `cells` in reading order, `columns` to a row, every column the same width, `spacing` points apart.
    case grid(id: String? = nil, columns: Int, cells: [PreviewLeaf], spacing: Double = 12)
}

/// Something at a preview's deepest level: words, a picture or a line.
@Generable(description: "Words, a picture or a line.")
@Describable
public enum PreviewLeaf: Codable, Sendable, Equatable {
    /// Words to read, in a style and colour.
    case text(id: String? = nil, words: String, style: TextStyle = .body, color: TextColor = .primary)
    /// A picture from the web, at an http or https `url`, `description` saying what it shows, `width` points wide, or as wide as there's room for.
    case image(
        id: String? = nil, url: String, description: String, aspectRatio: AspectRatio = .original, fit: ImageFit = .fit,
        width: Double? = nil)
    /// A line between what's before it and what's after.
    case divider(id: String? = nil)
}

// MARK: As a widget

extension Widget {
    /// `preview` as it's drawn: a column of its items.
    public init(_ preview: PreviewLayout) throws(LayoutProblem) {
        do {
            self = .stack(try Stack(id: "page", .vertical(), try preview.items.map(Self.init)))
        } catch {
            throw .widget(error)
        }
    }

    private init(_ item: PreviewItem) throws(WidgetProblem) {
        switch item {
        case .text(let id, let words, let style, let color):
            self = .text(try Text(id: id, words, style: .init(style), color: .init(color)))
        case .image(let id, let url, let description, let aspectRatio, let fit, let width):
            self = try Self.picture(id, url, description, aspectRatio, fit, width)
        case .divider(let id):
            self = .divider(try id.map(Divider.init) ?? Divider())
        case .row(let id, let items, let alignment, let spacing):
            self = .stack(
                try Stack(id: id, .horizontal(alignment: .init(alignment)), try items.map(Self.init), spacing: spacing))
        case .column(let id, let items, let alignment, let spacing):
            self = .stack(
                try Stack(id: id, .vertical(alignment: .init(alignment)), try items.map(Self.init), spacing: spacing))
        case .grid(let id, let columns, let cells, let spacing):
            self = .grid(try Grid(id: id, columns: columns, try cells.map(Self.init), spacing: spacing))
        }
    }

    private init(_ item: PreviewInner) throws(WidgetProblem) {
        switch item {
        case .text(let id, let words, let style, let color):
            self = .text(try Text(id: id, words, style: .init(style), color: .init(color)))
        case .image(let id, let url, let description, let aspectRatio, let fit, let width):
            self = try Self.picture(id, url, description, aspectRatio, fit, width)
        case .divider(let id):
            self = .divider(try id.map(Divider.init) ?? Divider())
        case .row(let id, let items, let alignment, let spacing):
            self = .stack(
                try Stack(id: id, .horizontal(alignment: .init(alignment)), try items.map(Self.init), spacing: spacing))
        case .column(let id, let items, let alignment, let spacing):
            self = .stack(
                try Stack(id: id, .vertical(alignment: .init(alignment)), try items.map(Self.init), spacing: spacing))
        case .grid(let id, let columns, let cells, let spacing):
            self = .grid(try Grid(id: id, columns: columns, try cells.map(Self.init), spacing: spacing))
        }
    }

    private init(_ item: PreviewLeaf) throws(WidgetProblem) {
        switch item {
        case .text(let id, let words, let style, let color):
            self = .text(try Text(id: id, words, style: .init(style), color: .init(color)))
        case .image(let id, let url, let description, let aspectRatio, let fit, let width):
            self = try Self.picture(id, url, description, aspectRatio, fit, width)
        case .divider(let id):
            self = .divider(try id.map(Divider.init) ?? Divider())
        }
    }

    /// A picture, as a preview shows it.
    private static func picture(
        _ id: String?, _ url: String, _ description: String, _ aspectRatio: AspectRatio, _ fit: ImageFit,
        _ width: Double?
    ) throws(WidgetProblem) -> Widget {
        .image(
            try Image(
                id: id, address: url, description: description, aspectRatio: .init(aspectRatio), fit: .init(fit),
                width: width))
    }
}

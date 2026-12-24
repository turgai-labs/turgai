import CryptoKit
import Elementary
import Foundation

/// The concept, at /concept/: Turgai's design system as research, one page per subject, side by side.
/// The site bar on top, then the titles, then the pages, which slide sideways and snap, each scrolling down on its own.
/// The titles follow the pages as they move, the current page's title at the margin and the one before it in the
/// margin, moved by the page's one script: one translate a frame, and nothing else tied to the scrolling.
/// A section off screen isn't laid out or drawn, and its pictures load only as it comes near.
struct ConceptPage: HTMLDocument {
    let styles: String
    let skylarkPath: String
    let angles: GeometryAngles
    /// The pages, built once: drawing some of them measures type, which can fail.
    let pages: [ConceptSubject]

    static let path = "concept/"
    static let title = "How Turgai feels — software you can make your own"
    static let description =
        "Explore how everyday tools inspire Turgai’s design, from the time on your lock screen to the way a tool responds to you."

    /// The pages, in reading order.
    static var pages: [ConceptSubject] {
        get throws {
            [
            .principles(.draft12),
            .topic(try .type),
            .topic(.colour),
            .topic(try .space),
            .topic(.shape),
            .topic(.patterns),
            .topic(try .states),
            .topic(try .adapting),
            .topic(.texture),
            .topic(try .pictures),
            .topic(.motion),
            .topic(.layers),
            .topic(.icons),
            .topic(.controls),
            .topic(try .navigation),
            ]
        }
    }

    var title: String { Self.title }
    var lang: String { "en" }

    var head: some HTML {
        meta(.name(.viewport), .content("width=device-width, initial-scale=1, viewport-fit=cover"))
        meta(.name(.description), .content(Self.description))
        meta(.init(name: "property", value: "og:title"), .content(Self.title))
        meta(.init(name: "property", value: "og:description"), .content(Self.description))
        meta(.init(name: "property", value: "og:url"), .content(PageTag.origin + "/" + Self.path))
        meta(.init(name: "property", value: "og:image"), .content("\(PageTag.origin)/\(Preview.file)"))
        link(.init(name: "rel", value: "canonical"), .href(PageTag.origin + "/" + Self.path))
        link(.href("../" + SitePath.skylark), .rel(.icon))
        link(
            .href("../favicon.png"), .rel(.icon), .init(name: "type", value: "image/png"),
            .init(name: "sizes", value: "96x96"))
        link(
            .href("../apple-touch-icon.png"), .init(name: "rel", value: "apple-touch-icon"),
            .init(name: "sizes", value: "180x180"))
        style { for animation in StudyMotion.all { animation } }
        HTMLRaw("<style>\n\(styles)\n\(angles.css)\n</style>")
    }

    var body: some HTML {
        header(.class("page-header concept-bar")) {
            a(.href("../"), .class("wordmark"), .init(name: "aria-label", value: "Turgai home")) {
                HTMLRaw(
                    "<svg class=\"mark-bird\" viewBox=\"0 0 1024 1024\" aria-hidden=\"true\"><path fill-rule=\"evenodd\" d=\"\(skylarkPath)\"/></svg>"
                )
                span(.class("wordmark-text")) { "turgai" }
            }
            SiteNav(current: .concept)
        }
        // the titles sit inside the pages' scroller, held in place, so a swipe over them moves the pages too
        // the moving edge's ripple (Motion), defined once for every page that draws one
        RippleFilter()
        main(.class("concept"), .style("--pages: \(pages.count)")) {
            PivotTitles(names: pages.map(\.name))
            for page in pages { ConceptSheet(page: page) }
        }
        HTMLRaw("<script>\(Self.script)</script>")
    }

    /// The page's one script: the titles follow the pages as they move. Between two pages, the row stands as far
    /// between their two titles as the pages are between them, one translate a frame. A jump of more than one page,
    /// by the address, slides the row instead, 250 ms ease-out. A title or an arrow key scrolls the pages there, and the
    /// titles follow. The nearest page's title is the current one, and the titles take that page's ground.
    static let script = """
        (() => {
          const main = document.querySelector('.concept'), nav = document.querySelector('.concept-titles');
          const strip = nav.querySelector('.concept-strip'), titles = [...strip.children], pages = [...main.querySelectorAll('.concept-page')];
          const count = pages.length, still = matchMedia('(prefers-reduced-motion: reduce)');
          let starts = [], margin = 0, shown = -1, last = 0;
          const measure = () => {
            margin = parseFloat(getComputedStyle(strip).paddingLeft);
            starts = titles.map((title) => title.offsetLeft);
          };
          const move = (x, slide) => {
            strip.style.transition = slide && !still.matches ? 'translate .25s ease-out' : 'none';
            strip.style.translate = `${margin - x}px 0`;
          };
          const mark = (i) => {
            if (i === shown) return;
            titles.forEach((title) => title.removeAttribute('aria-current'));
            titles[i].setAttribute('aria-current', 'page');
            const { ground, ink, scheme } = pages[i].dataset;
            document.body.style.setProperty('--chapter-ground', ground);
            document.body.style.setProperty('--chapter-ink', ink);
            document.body.style.setProperty('--chapter-scheme', scheme);
            shown = i;
          };
          const follow = () => {
            const at = main.scrollLeft / main.clientWidth, i = Math.min(Math.floor(at), count - 1), part = at - i;
            const x = starts[i] + (i + 1 < count ? (starts[i + 1] - starts[i]) * part : 0);
            move(x, Math.abs(at - last) > 0.5 && part === 0);
            mark(Math.round(at));
            last = at;
          };
          const again = () => { measure(); last = main.scrollLeft / main.clientWidth; follow(); };
          main.addEventListener('scroll', follow, { passive: true });
          addEventListener('resize', () => { main.scrollTo({ left: Math.max(shown, 0) * main.clientWidth, behavior: 'instant' }); again(); });
          // a smooth scroll stops at the first page it passes while snapping is on (WebKit): snapping waits until it ends
          const go = (i) => {
            const left = Math.min(Math.max(i, 0), count - 1) * main.clientWidth;
            if (left === main.scrollLeft) return;
            if (still.matches) { main.scrollTo({ left, behavior: 'instant' }); return; }
            main.style.scrollSnapType = 'none';
            main.addEventListener('scrollend', () => { main.style.scrollSnapType = ''; }, { once: true });
            main.scrollTo({ left, behavior: 'smooth' });
          };
          strip.addEventListener('click', (event) => {
            const title = event.target.closest('a');
            if (!title) return;
            event.preventDefault();
            history.replaceState(null, '', title.hash);
            go(titles.indexOf(title));
          });
          addEventListener('keydown', (event) => {
            if (event.target.closest('input, textarea, select, [contenteditable]')) return;
            const step = { ArrowRight: 1, ArrowLeft: -1 }[event.key];
            if (!step) return;
            event.preventDefault();
            go(Math.round(main.scrollLeft / main.clientWidth) + step);
          });
          // A chapter can enter from the side or from below. Play once, then leave the result in view.
          if ('IntersectionObserver' in window && 'setCurrentTime' in SVGSVGElement.prototype) {
            const play = scene => {
              if (still.matches) return;
              const template = scene.querySelector('template');
              if (!scene.querySelector('svg')) template.after(template.content.cloneNode(true));
              scene.querySelector('svg').setCurrentTime(0);
              scene.querySelector('button').hidden = false;
            };
            const observer = new IntersectionObserver(entries => {
              for (const entry of entries) {
                if (entry.intersectionRatio < .65 || still.matches) continue;
                observer.unobserve(entry.target);
                play(entry.target);
              }
            }, { threshold: .65 });
            for (const scene of main.querySelectorAll('.chapter-scene')) {
              const button = scene.querySelector('button');
              button.addEventListener('click', () => play(scene));
              const update = () => {
                scene.classList.toggle('can-play', !still.matches);
                if (!still.matches) { observer.observe(scene); return; }
                observer.unobserve(scene);
                scene.querySelector('svg')?.remove();
                button.hidden = true;
              };
              still.addEventListener('change', update);
              update();
            }
          }
          document.fonts.ready.then(again);
          again();
        })();
        """

    /// The script's hash, which the site's content security policy allows on this page and nowhere else.
    static var scriptHash: String {
        "sha256-" + Data(SHA256.hash(data: Data(script.utf8))).base64EncodedString()
    }

    /// Writes the page into its folder, and the pictures and fonts it uses beside the site's other assets.
    static func write(
        to output: URL, styles: String, skylarkPath: String, angles: GeometryAngles, resource: (String, String) throws -> URL
    ) throws {
        let files = FileManager.default
        let folder = output.appending(path: path, directoryHint: .isDirectory)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        var html = ConceptPage(styles: styles, skylarkPath: skylarkPath, angles: angles, pages: try Self.pages).render()
        // Inline only the local Blink drawings. Each template starts its SVG clock when inserted.
        for match in html.matches(of: /<!--scene:([a-z-]+)-->/) {
            let drawing = try String(contentsOf: resource(String(match.output.1), "svg"), encoding: .utf8)
            html = html.replacingOccurrences(of: String(match.output.0), with: drawing)
        }

        // every file the page asks for under assets/concept/, and nothing else
        let assets = output.appending(path: ConceptPath.folder, directoryHint: .isDirectory)
        try files.createDirectory(at: assets, withIntermediateDirectories: true)
        var copied = Set<String>()
        let photos = Set(html.matches(of: /src="\.\.\/assets\/concept\/([A-Za-z0-9_.-]+)\.jpg"/).map { String($0.1) })
        var placeholders = ""
        for match in html.matches(of: /\.\.\/assets\/concept\/([A-Za-z0-9_.-]+)\.([a-z0-9]+)/) {
            let (name, ext) = (String(match.output.1), String(match.output.2))
            guard copied.insert("\(name).\(ext)").inserted else { continue }
            let url = try resource(name, ext)
            try files.copyItem(at: url, to: assets.appending(path: "\(name).\(ext)"))
            // Leave transparent cutouts and decorative CSS backgrounds alone.
            let src = ConceptPath.picture(name, ext)
            if ext == "jpg", photos.contains(name) {
                let photo = try PhotoPlaceholder.make(from: url)
                placeholders += """
                :where(img[src="\(src)"]){aspect-ratio:auto \(photo.width)/\(photo.height);background-image:url(data:image/png;base64,\(photo.png));background-size:cover}

                """
            }
        }
        if let end = html.range(of: "</style>") {
            html.insert(contentsOf: placeholders, at: end.lowerBound)
        }
        try html.write(to: folder.appending(path: "index.html"), atomically: true, encoding: .utf8)
    }
}

/// A page of the concept. Principles has a shape of its own; every other page is a topic.
enum ConceptSubject {
    case principles(Principles)
    case topic(Topic)

    var name: String {
        switch self {
        case .principles: "Principles"
        case .topic(let topic): topic.name
        }
    }

    var sections: [SheetSection] {
        switch self {
        case .principles(let principles): principles.sections
        case .topic(let topic): TopicSheet(topic: topic).sections
        }
    }
}

/// Where the concept's files are, as the page links them from /concept/.
enum ConceptPath {
    static let folder = SitePath.assets + "concept/"

    static func picture(_ name: String, _ ext: String) -> String { "../\(folder)\(name).\(ext)" }

    /// A background picture: AVIF where the browser shows it, the fallback (JPEG or PNG) where it doesn't.
    static func imageSet(_ name: String, _ fallback: String) -> String {
        let type = fallback == "jpg" ? "jpeg" : fallback
        return "image-set(url(\(picture(name, "avif"))) type(\"image/avif\"), url(\(picture(name, fallback))) type(\"image/\(type)\"))"
    }
}

/// The titles, above the pages and inside their scroller, held in place. The row ends after the last title with room
/// enough for that title to reach the margin too.
private struct PivotTitles: HTML {
    let names: [String]

    var body: some HTML {
        nav(.class("concept-titles"), .init(name: "aria-label", value: "Design chapters")) {
            div(.class("concept-strip")) {
                for name in names { a(.href("#\(name.slug)")) { name } }
            }
        }
    }
}

/// One page: its sections, scrolling down. It carries the ground at its top, which the titles take while it shows.
private struct ConceptSheet: HTML {
    let page: ConceptSubject

    var body: some HTML {
        let sections = page.sections
        let ground = sections.first?.ground ?? .paper
        article(
            .class("concept-page"), .id(page.name.slug), .init(name: "aria-label", value: page.name),
            .data("ground", value: ground.colour), .data("ink", value: ground.text),
            .data("scheme", value: ground.text == Tokens.white ? "dark" : "light")
        ) {
            div(.class("concept-sheet")) {
                for section in sections {
                    Elementary.section(.class("ground-\(section.ground.rawValue)")) {
                        if let label = section.label { span(.class("no")) { label } }
                        AnyBody(section.body)
                    }
                    .attributes(.id(section.id ?? ""), when: section.id != nil)
                }
            }
        }
    }
}

/// Draws a body whose type is known only at run time.
struct AnyBody: HTML {
    let content: any HTML

    init(_ content: any HTML) { self.content = content }

    var body: some HTML { HTMLRaw(content.render()) }
}

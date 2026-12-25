import CryptoKit
import Elementary
import Foundation

/// Plays a page's story by itself, chapter by chapter. The page only goes from chapter to chapter, as the browser snaps it; what the story follows
/// is a scroller of its own, out of sight, which this moves. So the page may snap while the story goes on smoothly to
/// where the page is: quickly between two chapters, and slowly through what a chapter shows. A chapter's words are
/// there as soon as the page is, and don't move with it. Once they've been left to be read, the page goes on to the next, until the last one; any scroll,
/// touch or key of the visitor's holds it where it is a while longer, and what they've selected for as long as it is.
///
/// Without it, or with reduced motion, the story follows the page.
enum StoryPlayer {
    static let script = """
        (() => {
          const story = document.querySelector('[data-story]'), chapters = [...document.querySelectorAll('[data-shows]')];
          const reduced = matchMedia('(prefers-reduced-motion: reduce)');
          if (!story || !CSS.supports('animation-timeline: view()')) return;
          // From where to where in the story each chapter shows, how long the story is, how much of it plays a second, how
          // quick it is on the way to a chapter, and how much of what the ones before still had to show it goes through:
          // where there's more, it fades out, and in again at the chapter.
          const shows = chapters.map(chapter => chapter.dataset.shows.split(' ').map(Number));
          const [length, pace, quickness, reach] = story.dataset.story.split(' ').map(Number);
          // How long a chapter's end is left at least, and a word to be read, in milliseconds; how much of the story
          // plays a second on the way to a chapter, at its end and how much more at its start; how long it takes to
          // change speed, in milliseconds; and in how many seconds it's most of the way there when it's far behind.
          const rest = 1600, word = 200, slowest = .35, more = .95, gather = 120, behind = .22, fade = 200;
          const reading = chapters.map(chapter => chapter.textContent.trim().split(/\\s+/).length * word);
          const reel = document.createElement('div');
          reel.className = 'reel';
          reel.append(document.createElement('i'));
          story.append(reel);

          let now = 0, speed = 0, last = 0, timer = 0, frame = 0, held = false, told = -1, since = 0, leaping = 0;

          // Which chapter the page is at, and how far on the way to the next.
          const place = () => -chapters[0].getBoundingClientRect().top / chapters[0].offsetHeight;
          const nearest = () => Math.max(0, Math.min(chapters.length - 1, Math.round(place())));
          // Where the story goes: to the end of what the page's chapter shows, or as far to the next one's as the page is.
          const goal = () => {
            if (reach) return shows[nearest()][1];
            const at = place(), chapter = Math.floor(at), way = at - chapter;
            if (at < 0) return shows[0][0];
            if (chapter + 1 >= chapters.length) return shows.at(-1)[1];
            return shows[chapter][1] * (1 - way) + shows[chapter + 1][1] * way;
          };

          const show = () => {
            reel.scrollTop = now / length * (reel.scrollHeight - reel.clientHeight);
            if (nearest() === told) return;
            told = nearest();
            since = performance.now();
            chapters.forEach((chapter, index) => chapter.classList.toggle('told', index === told));
          };

          function wanted(end) {
            const left = Math.abs(end - now);
            const next = shows.findIndex(([, to]) => now < to), [from, to] = shows[next] ?? shows.at(-1);
            // What the page's own chapter shows, to be watched.
            if (end > now && now >= from && end <= to + .02) return pace * Math.min(1, left / .06 + .08);
            // Otherwise on to it, the quicker the further it is.
            const before = next > 0 ? shows[next - 1][1] : 0;
            const way = now < from ? Math.cos(Math.PI / 2 * (now - before) / (from - before)) : 1;
            const far = Math.abs(shows[nearest()][0] - now);
            const quick = Math.max(quickness * (slowest + more * way), reach ? 0 : (far - 1) / behind) * Math.min(1, left / .3 + .05);
            return end > now ? quick : -quick;
          }

          // Where the story comes to the page's chapter: its start, or its end from a later one.
          const landing = () => { const [from, to] = shows[nearest()]; return now > to ? to : from; };
          const tooFar = () => {
            const at = nearest(), before = shows[at - 1]?.[1] ?? 0, after = shows[at + 1]?.[0] ?? length;
            return reach > 0 && (now < before - reach || now > after + reach);
          };

          // Out of sight, on to where the page is by then.
          function leap() {
            story.classList.add('leaps');
            leaping = setTimeout(() => {
              if (Math.abs(place() - Math.round(place())) > .2 && place() < shows.length - 1) return leap();
              leaping = 0;
              now = landing();
              speed = 0;
              show();
              requestAnimationFrame(() => requestAnimationFrame(() => { if (!leaping) story.classList.remove('leaps'); }));
              go();
              wait();
            }, fade);
          }

          function step(time) {
            if (tooFar()) { frame = 0; speed = 0; return leap(); }
            // As long as it took, on a slow device too, but not the time the page was out of sight.
            const end = goal(), passed = Math.min(time - last, 250);
            last = time;
            speed += (wanted(end) - speed) * Math.min(1, passed / gather);
            const next = now + speed * passed / 1000;
            const there = Math.abs(end - next) < .001 || (end - now) * (end - next) <= 0;
            now = there ? end : next;
            show();
            frame = there ? 0 : requestAnimationFrame(step);
            if (there) { speed = 0; wait(); }
          }

          function go() {
            if (reduced.matches || frame || leaping || now === goal()) return;
            last = performance.now();
            frame = requestAnimationFrame(step);
          }

          // Leaves the words to be read, then goes on.
          function wait() {
            clearTimeout(timer);
            const at = place(), next = chapters[Math.round(at) + 1];
            if (reduced.matches || held || frame || leaping || !getSelection().isCollapsed || at < -.01 || !next || Math.abs(at - Math.round(at)) > .01) return;
            const left = since + reading[Math.round(at)] - performance.now();
            timer = setTimeout(() => next.scrollIntoView({ behavior: 'smooth' }), Math.max(rest, left));
          }

          const begin = () => {
            document.documentElement.classList.toggle('plays', !reduced.matches);
            now = shows[nearest()][0];
            show();
            go();
            wait();
          };
          const quiet = { passive: true };
          for (const change of ['scroll', 'resize']) addEventListener(change, () => { show(); go(); wait(); }, quiet);
          document.addEventListener('selectionchange', wait);
          for (const input of ['wheel', 'keydown', 'pointerdown']) addEventListener(input, wait, quiet);
          for (const touch of ['touchstart', 'touchend', 'touchcancel'])
            addEventListener(touch, event => { held = event.touches.length > 0; wait(); }, quiet);
          reduced.addEventListener('change', begin);
          begin();
        })();
        """

    /// How the story gets to the chapter the page is at.
    enum Way {
        /// Through all that's between, the quicker the further it is.
        case through
        /// From a chapter to the next, at this share of the speed. Where the one it leaves has more than this much still to
        /// show, it fades out, and in again at the next.
        case fading(beyond: Double, speed: Double)
    }

    /// What the script reads: how long the story is, by its own measure, how much of it plays a second, and how it gets
    /// from chapter to chapter.
    static func story<Tag: HTMLTrait.Attributes.Global>(length: Double, pace: Double, way: Way) -> HTMLAttribute<Tag> {
        let (speed, reach) = switch way {
        case .through: (1.0, 0.0)
        case .fading(let beyond, let speed): (speed, beyond)
        }
        return .data("story", value: "\(length) \(pace) \(speed) \(reach)")
    }

    /// From where to where in the story a chapter shows.
    static func shows<Tag: HTMLTrait.Attributes.Global>(_ part: ClosedRange<Double>) -> HTMLAttribute<Tag> {
        .data("shows", value: "\(part.lowerBound) \(part.upperBound)")
    }

    /// The script's hash, the only one the site's content security policy allows outside the concept page.
    static var scriptHash: String {
        "sha256-" + Data(SHA256.hash(data: Data(script.utf8))).base64EncodedString()
    }
}

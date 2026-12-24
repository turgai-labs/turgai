import CryptoKit
import Foundation

/// Plays the story on while the visitor is still: scrolling is what moves it, so it's the page that scrolls, slowly, by
/// itself. A chapter's words are held in place meanwhile, so only the app behind them is seen to move. Any scroll, touch
/// or key of the visitor's stops it where it is, and it plays on from wherever they leave it.
///
/// At a chapter's end it waits for its words to be read, then goes on into the next; at the last one's it stays. Left
/// between two, where there are no words, it goes on at once. Without it, or with reduced motion, the story moves only as
/// it's scrolled.
enum StoryPlayer {
    static let script = """
        (() => {
          const chapters = [...document.querySelectorAll('.chapter')];
          const reduced = matchMedia('(prefers-reduced-motion: reduce)');
          if (!chapters.length || !CSS.supports('animation-timeline: view()')) return;
          // How long the visitor is still before it plays, and how long a chapter's end is left to be read, in
          // milliseconds; how much of a screen it plays a second, and how much more halfway between two chapters; how
          // long it takes to come up to speed, in milliseconds, and how much of a screen to slow down in.
          const pause = 300, reading = 1600, pace = .26, between = 1.6, gather = 250, slowing = .06;
          let timer = 0, frame = 0, held = false, place = 0;

          const stop = () => { clearTimeout(timer); cancelAnimationFrame(frame); frame = 0; };
          const rest = () => { stop(); if (!held && !reduced.matches) timer = setTimeout(play, pause); };

          function play() {
            const first = chapters[0].getBoundingClientRect().top + scrollY;
            // A chapter is held for a screen, and takes another to make way.
            const whole = chapters[0].offsetHeight, screen = whole / 2;
            if (scrollY < first - 1) return;
            // Its words are gone a tenth of a screen after they're let go.
            const chapter = Math.floor((scrollY - first + screen * .9) / whole);
            if (chapter >= chapters.length) return;
            const start = first + chapter * whole;
            if (scrollY < start + screen - 1) go(start, screen);
            else if (chapter + 1 < chapters.length) timer = setTimeout(go, reading, start + whole, screen);
          }

          // To the end of the chapter that starts there, gathering speed and losing it on the way to its start.
          function go(start, screen) {
            const end = start + screen;
            let at = place = scrollY, last = performance.now(), speed = 0;
            const step = now => {
              const way = Math.max(0, Math.min(1, (start - at) / screen));
              const passed = Math.min(now - last, 50), left = (end - at) / screen;
              const wanted = (pace + between * Math.sin(Math.PI * way)) * Math.min(1, left / slowing + .08);
              speed = Math.min(wanted, speed + (wanted - speed) * passed / gather);
              at = Math.min(end, at + screen * speed * passed / 1000);
              last = now;
              scrollTo({ top: at, behavior: 'instant' });
              place = scrollY;
              if (at < end) frame = requestAnimationFrame(step);
              else { frame = 0; play(); }
            };
            frame = requestAnimationFrame(step);
          }

          const quiet = { passive: true };
          addEventListener('scroll', () => { if (Math.abs(scrollY - place) > 2) rest(); }, quiet);
          addEventListener('wheel', rest, quiet);
          addEventListener('keydown', rest, quiet);
          addEventListener('pointerdown', rest, quiet);
          addEventListener('touchstart', () => { held = true; stop(); }, quiet);
          for (const end of ['touchend', 'touchcancel'])
            addEventListener(end, event => { held = event.touches.length > 0; rest(); }, quiet);
          rest();
        })();
        """

    /// The script's hash, which the site's content security policy allows on the home page and nowhere else.
    static var scriptHash: String {
        "sha256-" + Data(SHA256.hash(data: Data(script.utf8))).base64EncodedString()
    }
}

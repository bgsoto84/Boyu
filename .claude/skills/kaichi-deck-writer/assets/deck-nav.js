/* deck-nav.js — kaichi deck navigation. Embedded verbatim in every deck.
 * Zero dependencies. Progressive enhancement only: with JS off the deck is a
 * complete scrolling document — this script adds keyboard slide-jumps and a
 * live n/N position indicator, nothing else. Normative behaviors:
 * references/visual-system.md §4. */
(function () {
  "use strict";

  var slides = Array.prototype.slice.call(
    document.querySelectorAll("main.deck > section.slide")
  );
  if (slides.length === 0) { return; }

  /* Live position indicator — exists only when JS runs. */
  var pos = document.createElement("div");
  pos.className = "deck-pos";
  pos.setAttribute("role", "status");
  pos.setAttribute("aria-live", "polite");
  document.body.appendChild(pos);

  var current = 0;
  function render() {
    pos.textContent = (current + 1) + "/" + slides.length;
  }

  /* A slide is "current" when it crosses the vertical middle of the
   * viewport. The -50% root margins collapse the intersection zone to that
   * midline, so the definition keeps working for slides taller than the
   * viewport, where any ratio threshold would never fire. */
  if (typeof IntersectionObserver === "function") {
    var observer = new IntersectionObserver(function (entries) {
      for (var i = 0; i < entries.length; i++) {
        if (entries[i].isIntersecting) {
          current = slides.indexOf(entries[i].target);
          render();
        }
      }
    }, { rootMargin: "-50% 0px -50% 0px", threshold: 0 });
    for (var j = 0; j < slides.length; j++) { observer.observe(slides[j]); }
  }
  render();

  function goTo(index) {
    current = Math.max(0, Math.min(slides.length - 1, index));
    slides[current].scrollIntoView({ block: "start" });
    render();
  }

  /* Unmodified navigation keys only; preventDefault() stops native scrolling
   * from double-firing on the same keystroke. Modified combinations and
   * editable-element focus are left to the browser untouched. */
  document.addEventListener("keydown", function (ev) {
    if (ev.altKey || ev.ctrlKey || ev.metaKey || ev.shiftKey) { return; }
    if (ev.defaultPrevented) { return; }
    var el = ev.target;
    if (el && (el.tagName === "INPUT" || el.tagName === "TEXTAREA" || el.tagName === "SELECT" || el.isContentEditable)) { return; }
    switch (ev.key) {
      case "ArrowDown": case "ArrowRight": case "PageDown": goTo(current + 1); break;
      case "ArrowUp": case "ArrowLeft": case "PageUp": goTo(current - 1); break;
      case "Home": goTo(0); break;
      case "End": goTo(slides.length - 1); break;
      default: return;
    }
    ev.preventDefault();
  });
})();

(() => {
  "use strict";

  const SHOW_AFTER = 320;
  const SVG_NS = "http://www.w3.org/2000/svg";
  const RING_SIZE = 44;
  const RING_CENTER = 22;
  const RING_RADIUS = 20;
  const RING_CIRCUMFERENCE = 2 * Math.PI * RING_RADIUS;

  function createSvg(className, viewBox, size) {
    const svg = document.createElementNS(SVG_NS, "svg");
    svg.setAttribute("class", className);
    svg.setAttribute("viewBox", viewBox);
    if (size) {
      svg.setAttribute("width", String(size));
      svg.setAttribute("height", String(size));
    }
    svg.setAttribute("fill", "none");
    svg.setAttribute("aria-hidden", "true");
    return svg;
  }

  function createRingCircle(className) {
    const circle = document.createElementNS(SVG_NS, "circle");
    circle.setAttribute("class", className);
    circle.setAttribute("cx", String(RING_CENTER));
    circle.setAttribute("cy", String(RING_CENTER));
    circle.setAttribute("r", String(RING_RADIUS));
    circle.setAttribute("stroke-width", "2");
    return circle;
  }

  function createProgressRing() {
    const svg = createSvg("xps-top-ring", `0 0 ${RING_SIZE} ${RING_SIZE}`);

    const track = createRingCircle("xps-top-ring-track");
    const progress = createRingCircle("xps-top-ring-progress");
    progress.setAttribute("stroke-linecap", "round");
    progress.setAttribute("stroke-dasharray", String(RING_CIRCUMFERENCE));
    progress.setAttribute("stroke-dashoffset", String(RING_CIRCUMFERENCE));
    progress.setAttribute("stroke-opacity", "0");

    svg.appendChild(track);
    svg.appendChild(progress);

    return { svg, progress };
  }

  function createArrowIcon() {
    const svg = createSvg("xps-top-arrow", "0 0 24 24", 20);
    svg.setAttribute("stroke", "currentColor");
    svg.setAttribute("stroke-width", "2.2");
    svg.setAttribute("stroke-linecap", "round");
    svg.setAttribute("stroke-linejoin", "round");

    const path = document.createElementNS(SVG_NS, "path");
    path.setAttribute("d", "M12 19V5M5 12l7-7 7 7");
    svg.appendChild(path);

    return svg;
  }

  function init() {
    if (!document.body || document.querySelector(".xps-top-btn")) return;

    const btn = document.createElement("button");
    btn.type = "button";
    btn.className = "xps-top-btn";
    btn.setAttribute("aria-label", "Return to top");
    btn.title = "Return to top";

    const ring = createProgressRing();
    btn.appendChild(ring.svg);
    btn.appendChild(createArrowIcon());
    document.body.appendChild(btn);

    let ticking = false;

    function update() {
      const doc = document.documentElement;
      const y = window.scrollY || doc.scrollTop || 0;
      const maxScroll = Math.max(0, doc.scrollHeight - window.innerHeight);
      const ratio = maxScroll > 0 ? Math.min(1, Math.max(0, y / maxScroll)) : 0;
      const offset = RING_CIRCUMFERENCE * (1 - ratio);

      btn.classList.toggle("is-visible", y > SHOW_AFTER);
      ring.progress.setAttribute("stroke-dashoffset", offset.toFixed(2));
      ring.progress.setAttribute("stroke-opacity", ratio > 0.001 ? "1" : "0");
      ticking = false;
    }

    function scheduleUpdate() {
      if (!ticking) {
        ticking = true;
        window.requestAnimationFrame(update);
      }
    }

    btn.addEventListener("click", () => {
      const reduceMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
      window.scrollTo({
        top: 0,
        behavior: reduceMotion ? "auto" : "smooth"
      });
    });

    window.addEventListener("scroll", scheduleUpdate, { passive: true });
    window.addEventListener("resize", scheduleUpdate, { passive: true });
    window.addEventListener("load", scheduleUpdate, { once: true });
    update();
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", init, { once: true });
  } else {
    init();
  }
})();
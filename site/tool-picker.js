(() => {
  "use strict";

  const picker = document.getElementById("tool-picker");
  const listEl = document.getElementById("app-list");
  const searchInput = document.getElementById("search-input");
  if (!picker || !listEl) return;

  const hlTimers = new WeakMap();

  function prefersReducedMotion() {
    return Boolean(
      window.matchMedia &&
      window.matchMedia("(prefers-reduced-motion: reduce)").matches
    );
  }

  function pulseCard(card) {
    card.classList.remove("is-highlighted");
    void card.offsetWidth;
    card.classList.add("is-highlighted");
    window.clearTimeout(hlTimers.get(card));
    const timer = window.setTimeout(() => {
      card.classList.remove("is-highlighted");
    }, 2300);
    hlTimers.set(card, timer);
  }

  function findCardByRepo(repo) {
    const target = String(repo || "").trim().toLowerCase();
    if (!target) return null;
    const cards = Array.from(listEl.querySelectorAll(".card"));
    return (
      cards.find((card) => (card.getAttribute("data-repo") || "").trim().toLowerCase() === target) ||
      cards.find((card) => ((card.querySelector(".card-title") || {}).textContent || "").trim().toLowerCase() === target) ||
      null
    );
  }

  function setActiveOption(activeEl) {
    picker.querySelectorAll(".xps-picker-option.is-active").forEach((node) => {
      if (node !== activeEl) node.classList.remove("is-active");
    });
    if (activeEl) activeEl.classList.add("is-active");
  }

  function jumpToRepo(repo, triggerEl) {
    let card = findCardByRepo(repo);
    if ((!card || card.hidden) && searchInput && searchInput.value.trim()) {
      searchInput.value = "";
      searchInput.dispatchEvent(new Event("input", { bubbles: true }));
      card = findCardByRepo(repo);
    }
    if (!card) return false;

    setActiveOption(triggerEl);

    const smooth = !prefersReducedMotion();
    window.requestAnimationFrame(() => {
      card.scrollIntoView({ behavior: smooth ? "smooth" : "auto", block: "center" });
      pulseCard(card);
      const focusTarget = card.querySelector("a.btn-primary, .card-title a, a[href], button");
      if (focusTarget && typeof focusTarget.focus === "function") {
        window.setTimeout(() => {
          try {
            focusTarget.focus({ preventScroll: true });
          } catch {
            focusTarget.focus();
          }
        }, smooth ? 280 : 0);
      }
    });
    return true;
  }

  picker.addEventListener("click", (e) => {
    if (e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
    const target = e.target instanceof Element ? e.target : null;
    if (!target) return;
    const opt = target.closest(".xps-picker-option[data-pick-repo]");
    if (!opt) return;
    const repo = opt.getAttribute("data-pick-repo") || "";
    if (!repo) return;
    if (jumpToRepo(repo, opt)) {
      e.preventDefault();
    }
  });
})();

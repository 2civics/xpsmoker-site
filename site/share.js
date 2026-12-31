(() => {
  "use strict";

  const copyTimers = new WeakMap();

  function getMenus() {
    return document.querySelectorAll(".share-menu");
  }

  function closeAllMenus(exceptMenu = null) {
    getMenus().forEach((menu) => {
      if (menu === exceptMenu) return;
      const pop = menu.querySelector(".share-popover");
      const toggle = menu.querySelector(".share-toggle");
      if (pop) {
        pop.hidden = true;
        pop.classList.remove("is-align-right");
      }
      if (toggle) toggle.setAttribute("aria-expanded", "false");
      const card = menu.closest(".card");
      if (card) card.classList.remove("is-share-open");
    });
  }

  function positionPopover(pop) {
    pop.classList.remove("is-align-right");
    const rect = pop.getBoundingClientRect();
    if (rect.right > window.innerWidth - 12) {
      pop.classList.add("is-align-right");
    }
  }

  async function copyUrl(btn, url) {
    let ok = false;
    try {
      if (navigator.clipboard && window.isSecureContext) {
        await navigator.clipboard.writeText(url);
        ok = true;
      } else {
        const ta = document.createElement("textarea");
        ta.value = url;
        ta.className = "sr-only";
        ta.setAttribute("readonly", "");
        document.body.appendChild(ta);
        ta.select();
        ok = document.execCommand("copy");
        ta.remove();
      }
    } catch {
      ok = false;
    }

    if (!ok) {
      window.prompt("Copy this link:", url);
      return;
    }

    const labelEl = btn.querySelector(".share-item-label");
    if (labelEl) {
      if (!btn.dataset.idleLabel) btn.dataset.idleLabel = labelEl.textContent || "Copy link";
      labelEl.textContent = "Copied";
    } else {
      if (!btn.dataset.idleAria) btn.dataset.idleAria = btn.getAttribute("aria-label") || "Copy link";
      if (!btn.dataset.idleTitle) btn.dataset.idleTitle = btn.getAttribute("title") || "Copy link";
      btn.setAttribute("aria-label", "Link copied");
      btn.setAttribute("title", "Link copied");
    }

    btn.classList.add("is-copied");
    window.clearTimeout(copyTimers.get(btn));
    const timer = window.setTimeout(() => {
      btn.classList.remove("is-copied");
      if (labelEl) {
        labelEl.textContent = btn.dataset.idleLabel || "Copy link";
      } else {
        btn.setAttribute("aria-label", btn.dataset.idleAria || "Copy link");
        btn.setAttribute("title", btn.dataset.idleTitle || "Copy link");
      }
    }, 1800);
    copyTimers.set(btn, timer);
  }

  document.addEventListener("click", (e) => {
    const target = e.target instanceof Element ? e.target : null;
    if (!target) return;

    const toggle = target.closest(".share-toggle");
    if (toggle) {
      e.stopPropagation();
      const menu = toggle.closest(".share-menu");
      const pop = menu ? menu.querySelector(".share-popover") : null;
      if (!menu || !pop) return;

      const willOpen = pop.hidden;
      closeAllMenus(menu);
      pop.hidden = !willOpen;
      toggle.setAttribute("aria-expanded", String(willOpen));
      const card = menu.closest(".card");
      if (card) card.classList.toggle("is-share-open", willOpen);
      if (willOpen) positionPopover(pop);
      return;
    }

    const copyBtn = target.closest('button[data-share="copy"]');
    if (copyBtn) {
      e.stopPropagation();
      const canonical = document.querySelector('link[rel="canonical"]');
      const menu = copyBtn.closest(".share-menu");
      const url =
        copyBtn.getAttribute("data-share-url") ||
        (menu ? menu.getAttribute("data-share-url") : "") ||
        (canonical ? canonical.getAttribute("href") : "") ||
        window.location.href;
      copyUrl(copyBtn, url);
      return;
    }

    if (target.closest(".share-menu-item[href]")) {
      window.setTimeout(() => closeAllMenus(), 0);
      return;
    }

    if (!target.closest(".share-popover")) {
      closeAllMenus();
    }
  });

  document.addEventListener("keydown", (e) => {
    if (e.key !== "Escape") return;
    const openToggle = document.querySelector('.share-toggle[aria-expanded="true"]');
    if (!openToggle) return;
    closeAllMenus();
    if (typeof openToggle.focus === "function") openToggle.focus();
  });
})();

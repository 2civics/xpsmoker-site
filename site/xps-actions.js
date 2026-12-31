(() => {
  "use strict";

  const X_HANDLE = "2civicswaresoft";
  const copyTimers = new WeakMap();

  function buildTargetUrl(net, url, text) {
    const u = encodeURIComponent(url);
    const t = encodeURIComponent(text);
    if (net === "x") {
      return `https://twitter.com/intent/tweet?url=${u}&text=${t}&via=${encodeURIComponent(X_HANDLE)}`;
    }
    if (net === "fb") {
      return `https://www.facebook.com/sharer/sharer.php?u=${u}`;
    }
    if (net === "li") {
      return `https://www.linkedin.com/sharing/share-offsite/?url=${u}`;
    }
    return "";
  }

  function closeAllMenus(exceptMenu = null) {
    document.querySelectorAll(".xps-act-menu").forEach((menu) => {
      if (menu === exceptMenu) return;
      const pop = menu.querySelector(".xps-act-pop");
      const toggle = menu.querySelector(".xps-act-toggle");
      if (pop) {
        pop.hidden = true;
        pop.classList.remove("is-align-right");
      }
      if (toggle) toggle.setAttribute("aria-expanded", "false");
      const card = menu.closest(".card");
      if (card) card.classList.remove("is-act-open");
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

    const labelEl = btn.querySelector(".xps-act-label");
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

    const toggle = target.closest(".xps-act-toggle");
    if (toggle) {
      e.stopPropagation();
      const menu = toggle.closest(".xps-act-menu");
      const pop = menu ? menu.querySelector(".xps-act-pop") : null;
      if (!menu || !pop) return;

      const willOpen = pop.hidden;
      closeAllMenus(menu);
      pop.hidden = !willOpen;
      toggle.setAttribute("aria-expanded", String(willOpen));
      const card = menu.closest(".card");
      if (card) card.classList.toggle("is-act-open", willOpen);
      if (willOpen) positionPopover(pop);
      return;
    }

    const actionBtn = target.closest("button[data-xps-net]");
    if (actionBtn) {
      e.stopPropagation();
      const net = actionBtn.getAttribute("data-xps-net") || "";
      const menu = actionBtn.closest(".xps-act-menu");
      const canonical = document.querySelector('link[rel="canonical"]');
      const h1 = document.querySelector("h1");
      const url =
        actionBtn.getAttribute("data-xps-url") ||
        (menu ? menu.getAttribute("data-xps-url") : "") ||
        (canonical ? canonical.getAttribute("href") : "") ||
        window.location.href;
      const text =
        actionBtn.getAttribute("data-xps-text") ||
        (menu ? menu.getAttribute("data-xps-text") : "") ||
        (h1 ? h1.textContent.trim() : "") ||
        document.title;

      if (net === "cp") {
        copyUrl(actionBtn, url);
        return;
      }

      const dest = buildTargetUrl(net, url, text);
      if (dest) {
        window.open(dest, "_blank", "noopener,noreferrer");
      }
      if (menu) closeAllMenus();
      return;
    }

    if (!target.closest(".xps-act-pop")) {
      closeAllMenus();
    }
  });

  document.addEventListener("keydown", (e) => {
    if (e.key !== "Escape") return;
    const openToggle = document.querySelector('.xps-act-toggle[aria-expanded="true"]');
    if (!openToggle) return;
    closeAllMenus();
    if (typeof openToggle.focus === "function") openToggle.focus();
  });
})();

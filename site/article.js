(() => {
  "use strict";

  const BLANK_IMG = "data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7";
  const lightbox = document.getElementById("lightbox");
  const lbTitle = document.getElementById("lightbox-title");
  const lbImg = document.getElementById("lb-img");
  const lbOpen = document.getElementById("lb-open");
  const lbClose = document.getElementById("lb-close");
  let returnFocus = null;

  function safeUrl(raw) {
    if (!raw || typeof raw !== "string") return "";
    if (raw.startsWith("/") && !raw.startsWith("//")) return raw;
    try {
      const parsed = new URL(raw, window.location.origin);
      return parsed.protocol === "https:" || parsed.protocol === "http:" ? parsed.href : "";
    } catch {
      return "";
    }
  }

  function openLightbox(src, title, triggerEl) {
    if (!lightbox || !lbImg || !lbOpen || !lbClose) return;
    const url = safeUrl(src);
    if (!url) return;
    const label = title || "Screenshot";
    returnFocus = triggerEl || null;
    if (lbTitle) lbTitle.textContent = label;
    lbImg.src = url;
    lbImg.alt = label;
    lbOpen.href = url;
    lightbox.hidden = false;
    document.body.style.overflow = "hidden";
    lbClose.focus();
  }

  function closeLightbox() {
    if (!lightbox || lightbox.hidden) return;
    lightbox.hidden = true;
    if (lbImg) lbImg.src = BLANK_IMG;
    document.body.style.overflow = "";
    if (returnFocus && typeof returnFocus.focus === "function") {
      returnFocus.focus();
    }
    returnFocus = null;
  }

  if (lightbox && lbImg && lbOpen && lbClose) {
    lbClose.addEventListener("click", closeLightbox);
    lightbox.addEventListener("click", (e) => {
      if (e.target === lightbox) closeLightbox();
    });

    document.addEventListener("click", (e) => {
      const target = e.target instanceof Element ? e.target : null;
      if (!target) return;
      const trigger = target.closest("[data-lightbox-src], .cover-btn, .article-media");
      if (!trigger) return;
      const img = trigger.querySelector("img");
      const src = trigger.getAttribute("data-lightbox-src") || (img ? img.getAttribute("src") : "");
      const title =
        trigger.getAttribute("data-lightbox-title") ||
        (img ? img.getAttribute("alt") : "") ||
        "Screenshot";
      if (!src) return;
      openLightbox(src, title, trigger);
    });

    document.addEventListener("keydown", (e) => {
      if (lightbox.hidden) return;
      if (e.key === "Escape") {
        closeLightbox();
        return;
      }
      if (e.key === "Tab") {
        const focusables = Array.from(
          lightbox.querySelectorAll('a[href], button:not([disabled]), [tabindex]:not([tabindex="-1"])')
        ).filter((el) => !el.hidden && el.offsetParent !== null);
        if (focusables.length === 0) return;
        const first = focusables[0];
        const last = focusables[focusables.length - 1];
        if (e.shiftKey && document.activeElement === first) {
          e.preventDefault();
          last.focus();
        } else if (!e.shiftKey && document.activeElement === last) {
          e.preventDefault();
          first.focus();
        }
      }
    });
  }

  async function copyText(text, btn, idleLabel) {
    try {
      if (navigator.clipboard && window.isSecureContext) {
        await navigator.clipboard.writeText(text);
      } else {
        const ta = document.createElement("textarea");
        ta.value = text;
        ta.style.position = "fixed";
        ta.style.opacity = "0";
        document.body.appendChild(ta);
        ta.focus();
        ta.select();
        document.execCommand("copy");
        ta.remove();
      }
      btn.textContent = "Copied";
      btn.classList.add("is-copied");
    } catch {
      btn.textContent = "Copy failed";
    }
    window.clearTimeout(btn._copyTimer);
    btn._copyTimer = window.setTimeout(() => {
      btn.textContent = idleLabel;
      btn.classList.remove("is-copied");
    }, 1600);
  }

  document.addEventListener("click", (e) => {
    const target = e.target instanceof Element ? e.target : null;
    if (!target) return;

    const btn = target.closest("[data-copy], .code-block .code-head button");
    if (!btn) return;

    let text = btn.getAttribute("data-copy");
    if (text === null) {
      const isCopyControl =
        btn.matches(".copy-btn, .code-copy, [data-copy-code]") ||
        /copy/i.test(btn.textContent || "");
      if (!isCopyControl) return;
      const block = btn.closest(".code-block");
      const codeEl = block ? block.querySelector("pre code, pre") : null;
      if (!codeEl) return;
      text = codeEl.textContent || "";
    }

    if (!btn.dataset.idleLabel) {
      btn.dataset.idleLabel = btn.textContent || "Copy";
    }
    copyText(text, btn, btn.dataset.idleLabel);
  });
})();
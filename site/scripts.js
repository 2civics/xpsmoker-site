(() => {
  "use strict";

  const BLANK_IMG = "data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7";
  const NO_GUI_IMG = "/img/no-gui.png";

  const searchInput = document.getElementById("search-input");
  const sortSelect = document.getElementById("sort-select");
  const statsRow = document.getElementById("stats-row");
  const statusEl = document.getElementById("status");
  const listEl = document.getElementById("app-list");

  const lightbox = document.getElementById("lightbox");
  const lbTitle = document.getElementById("lightbox-title");
  const lbCount = document.getElementById("lightbox-count");
  const lbImg = document.getElementById("lb-img");
  const lbOpen = document.getElementById("lb-open");
  const lbPrev = document.getElementById("lb-prev");
  const lbNext = document.getElementById("lb-next");
  const lbClose = document.getElementById("lb-close");

  let allScripts = [];
  let lbState = { title: "", urls: [], index: 0, returnFocus: null };

  if (!searchInput || !sortSelect || !statsRow || !statusEl || !listEl || !lightbox || !lbTitle || !lbCount || !lbImg || !lbOpen || !lbPrev || !lbNext || !lbClose) {
    return;
  }

  function el(tag, attrs, ...children) {
    const node = document.createElement(tag);
    if (attrs) {
      for (const [key, value] of Object.entries(attrs)) {
        if (value === null || value === undefined || value === false) continue;
        if (key === "className") node.className = value;
        else if (key === "text") node.textContent = value;
        else if (key === true) node.setAttribute(key, "");
        else node.setAttribute(key, String(value));
      }
    }
    for (const child of children.flat()) {
      if (child === null || child === undefined || child === false) continue;
      node.appendChild(child instanceof Node ? child : document.createTextNode(String(child)));
    }
    return node;
  }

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

  function formatDate(iso) {
    if (!iso) return "";
    const d = new Date(iso);
    if (Number.isNaN(d.getTime())) return "";
    return d.toLocaleDateString(undefined, { year: "numeric", month: "short", day: "numeric" });
  }

  function formatSize(file) {
    if (file && file.sizeKb !== undefined && file.sizeKb !== "") return `${file.sizeKb} KB`;
    if (file && file.sizeBytes) return `${(Number(file.sizeBytes) / 1024).toFixed(1)} KB`;
    return "";
  }

  function buildHashCmd(fileName) {
    const escaped = String(fileName || "").replace(/'/g, "''");
    return `Get-FileHash -LiteralPath (Join-Path $env:USERPROFILE 'Downloads\\${escaped}') -Algorithm SHA256`;
  }

  function getMonogram(name) {
    const clean = String(name || "?").trim();
    const parts = clean.split(/[-_\s]+/).filter(Boolean);
    if (parts.length >= 2) return (parts[0][0] + parts[1][0]).toUpperCase();
    const caps = clean.match(/[A-Z]/g);
    if (caps && caps.length >= 2) return (caps[0] + caps[1]).toUpperCase();
    return clean.slice(0, 2).toUpperCase();
  }

  function getAccentHue(name) {
    let h = 0;
    const s = String(name || "");
    for (let i = 0; i < s.length; i++) h = (h * 31 + s.charCodeAt(i)) % 360;
    return h;
  }

  async function copyText(text, btn, idleLabel) {
    try {
      if (navigator.clipboard && window.isSecureContext) {
        await navigator.clipboard.writeText(text);
      } else {
        const ta = document.createElement("textarea");
        ta.value = text;
        ta.className = "sr-only";
        ta.setAttribute("readonly", "");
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

  function wireCopyButtons(root) {
    root.querySelectorAll("[data-copy]").forEach((btn) => {
      if (btn.dataset.copyBound) return;
      btn.dataset.copyBound = "1";
      const idleLabel = btn.textContent || "Copy";
      btn.addEventListener("click", () => {
        copyText(btn.getAttribute("data-copy") || "", btn, idleLabel);
      });
    });
  }

  function updateLightboxView() {
    const { title, urls, index } = lbState;
    const current = urls[index] || "";
    lbTitle.textContent = title;
    lbImg.src = current;
    lbImg.alt = `${title} screenshot ${index + 1}`;
    lbOpen.href = current;
    lbCount.textContent = urls.length > 1 ? `${index + 1} / ${urls.length}` : "";
    lbPrev.hidden = urls.length <= 1;
    lbNext.hidden = urls.length <= 1;
  }

  function openLightbox(title, urls, index, triggerEl) {
    if (!urls.length) return;
    lbState = { title, urls, index: index || 0, returnFocus: triggerEl || null };
    updateLightboxView();
    lightbox.hidden = false;
    document.body.style.overflow = "hidden";
    lbClose.focus();
  }

  function closeLightbox() {
    if (lightbox.hidden) return;
    lightbox.hidden = true;
    lbImg.src = BLANK_IMG;
    document.body.style.overflow = "";
    if (lbState.returnFocus && typeof lbState.returnFocus.focus === "function") {
      lbState.returnFocus.focus();
    }
  }

  lbClose.addEventListener("click", closeLightbox);
  lbPrev.addEventListener("click", () => {
    if (lbState.urls.length <= 1) return;
    lbState.index = (lbState.index - 1 + lbState.urls.length) % lbState.urls.length;
    updateLightboxView();
  });
  lbNext.addEventListener("click", () => {
    if (lbState.urls.length <= 1) return;
    lbState.index = (lbState.index + 1) % lbState.urls.length;
    updateLightboxView();
  });
  lightbox.addEventListener("click", (e) => {
    if (e.target === lightbox) closeLightbox();
  });

  document.addEventListener("keydown", (e) => {
    if (!lightbox.hidden) {
      if (e.key === "Escape") closeLightbox();
      if (e.key === "ArrowLeft") lbPrev.click();
      if (e.key === "ArrowRight") lbNext.click();
      if (e.key === "Tab") {
        const focusables = Array.from(
          lightbox.querySelectorAll('a[href], button:not([disabled]), [tabindex]:not([tabindex="-1"])')
        ).filter((node) => !node.hidden && node.offsetParent !== null);
        if (focusables.length > 0) {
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
      }
      return;
    }
    if (
      e.key === "/" &&
      !e.ctrlKey && !e.metaKey && !e.altKey &&
      document.activeElement !== searchInput &&
      !/^(INPUT|TEXTAREA|SELECT)$/.test((document.activeElement || {}).tagName || "")
    ) {
      e.preventDefault();
      searchInput.focus();
    }
  });

  function applyIconHues(root) {
    root.querySelectorAll(".app-icon[data-hue]").forEach((node) => {
      const hue = Number(node.getAttribute("data-hue"));
      if (Number.isFinite(hue) && hue >= 0 && hue <= 360) {
        node.style.setProperty("--hue", String(hue));
      }
    });
  }

  function placeholderMedia(label) {
    return el(
      "div",
      { className: "card-media is-placeholder" },
      el("img", { src: NO_GUI_IMG, alt: "No GUI — PowerShell CLI script", loading: "lazy", width: "1280", height: "720" }),
      el("span", { className: "media-pill", text: label || "CLI / No UI" })
    );
  }

  function renderCard(item) {
    const files = Array.isArray(item.files) ? item.files : [];
    const isSingle = files.length === 1;
    const isMulti = files.length > 1;
    const ghUrl = safeUrl(item.githubUrl);
    const artUrl = safeUrl(item.articleUrl);
    const pubDate = formatDate(item.publishedAt);
    const shots = Array.isArray(item.screenshots) ? item.screenshots.map(safeUrl).filter(Boolean) : [];
    const modeLabel = item.badge || (shots.length ? "GUI" : "CLI / No UI");

    const card = el("article", { className: isMulti ? "card card-wide" : "card" });
    if (shots.length) {
      const img = el("img", { src: shots[0], alt: `${item.repo} screenshot`, loading: "lazy", referrerpolicy: "no-referrer" });
      const btn = el(
        "button",
        { type: "button", className: "card-media", "aria-label": `Expand screenshot for ${item.repo}` },
        img,
        el("span", { className: "media-pill", text: shots.length > 1 ? `1 / ${shots.length} · Expand` : "Expand" })
      );
      let replaced = false;
      const swapToPlaceholder = () => {
        if (replaced || !btn.parentNode) return;
        replaced = true;
        btn.replaceWith(placeholderMedia(modeLabel));
      };
      img.addEventListener("load", () => {
        if (img.naturalWidth < 100 || img.naturalHeight < 80) swapToPlaceholder();
      });
      img.addEventListener("error", swapToPlaceholder);
      btn.addEventListener("click", () => openLightbox(item.repo || "Preview", shots, 0, btn));
      card.appendChild(btn);
    } else {
      card.appendChild(placeholderMedia(modeLabel));
    }

    const iconBox = el("div", { className: "app-icon", "data-hue": getAccentHue(item.repo), "aria-hidden": "true" });
    const iconUrl = safeUrl(item.iconUrl);
    if (iconUrl) {
      iconBox.classList.add("has-img");
      const iconImg = el("img", { src: iconUrl, alt: "", loading: "lazy", referrerpolicy: "no-referrer" });
      iconImg.addEventListener("error", () => {
        iconBox.classList.remove("has-img");
        iconBox.textContent = getMonogram(item.repo);
      });
      iconBox.appendChild(iconImg);
    } else {
      iconBox.textContent = getMonogram(item.repo);
    }

    card.appendChild(
      el(
        "div",
        { className: "card-head" },
        el(
          "div",
          { className: "card-identity" },
          iconBox,
          el(
            "div",
            { className: "card-title-group" },
            el("h2", { className: "card-title" }, ghUrl ? el("a", { href: ghUrl, target: "_blank", rel: "noopener noreferrer", text: item.repo }) : item.repo),
            el(
              "div",
              { className: "meta-line" },
              pubDate ? el("span", { text: `Released ${pubDate}` }) : null,
              el("span", { text: `${files.length} ${files.length === 1 ? "file" : "files"}` })
            )
          )
        ),
        el(
          "div",
          { className: "badges" },
          item.version ? el("span", { className: "badge badge-ver", text: item.version }) : null,
          el("span", { className: "badge badge-os", text: modeLabel }),
          el("span", { className: "badge badge-ok", text: "PowerShell 5.1 & 7+" })
        )
      )
    );

    card.appendChild(el("p", { className: "desc", text: item.description || "No repository description provided." }));

    if (item.psGalleryName) {
      const cmd = `Install-Script -Name ${item.psGalleryName}`;
      card.appendChild(
        el(
          "div",
          { className: "hash-box" },
          el("div", { className: "hash-top" }, el("span", { text: "PowerShell Gallery" }), el("span", { text: "Install" })),
          el(
            "div",
            { className: "install-row" },
            el("code", { className: "install-cmd", text: cmd }),
            el("button", { type: "button", className: "btn btn-sm", "data-copy": cmd, text: "Copy" })
          )
        )
      );
    }

    const actions = el("div", { className: "actions" });
    if (isSingle && safeUrl(files[0].downloadUrl)) {
      const sz = formatSize(files[0]);
      actions.appendChild(
        el("a", { className: "btn btn-primary", href: safeUrl(files[0].downloadUrl), rel: "noopener noreferrer", text: sz ? `Download .zip (${sz})` : "Download .zip" })
      );
    }
    if (artUrl) {
      actions.appendChild(el("a", { className: "btn", href: artUrl, text: item.articleLabel || "Read walkthrough" }));
    }
    if (ghUrl) {
      actions.appendChild(el("a", { className: "btn", href: ghUrl, target: "_blank", rel: "noopener noreferrer", text: "GitHub" }));
    }
    card.appendChild(actions);

    if (isSingle && files[0].sha256) {
      const fname = files[0].name || "archive.zip";
      card.appendChild(
        el(
          "div",
          { className: "hash-box" },
          el("div", { className: "hash-top" }, el("span", { className: "hash-filename", text: fname }), el("span", { text: "SHA-256" })),
          el("div", { className: "hash-value", text: files[0].sha256 }),
          el(
            "div",
            { className: "copy-row" },
            el("button", { type: "button", className: "btn btn-sm", "data-copy": files[0].sha256, text: "Copy hash" }),
            el("button", { type: "button", className: "btn btn-sm", "data-copy": buildHashCmd(fname), text: "Copy PS check" })
          )
        )
      );
    }

    wireCopyButtons(card);
    applyIconHues(card);
    return card;
  }

  function renderClientFallback() {
    const query = searchInput.value.trim().toLowerCase();
    const sortBy = sortSelect.value;
    const filtered = allScripts.filter((item) => {
      if (!query) return true;
      const files = Array.isArray(item.files) ? item.files : [];
      return [item.repo, item.description, item.version, item.psGalleryName, ...files.map((f) => f.name)]
        .filter(Boolean).join(" ").toLowerCase().includes(query);
    });
    filtered.sort((a, b) => {
      if (sortBy === "name") return String(a.repo || "").localeCompare(String(b.repo || ""), undefined, { sensitivity: "base" });
      if (sortBy === "name-desc") return String(b.repo || "").localeCompare(String(a.repo || ""), undefined, { sensitivity: "base" });
      return (Date.parse(b.publishedAt || "") || 0) - (Date.parse(a.publishedAt || "") || 0)
        || String(a.repo || "").localeCompare(String(b.repo || ""), undefined, { sensitivity: "base" });
    });
    statusEl.textContent = `Showing ${filtered.length} of ${allScripts.length} ${allScripts.length === 1 ? "script" : "scripts"}`;
    listEl.textContent = "";
    if (allScripts.length === 0) {
      listEl.appendChild(el("div", { className: "state-panel" }, el("strong", { text: "No standalone scripts found yet" }), el("span", { text: "Publish a stable GitHub release with a .zip asset, then run the sync workflow." })));
      return;
    }
    if (filtered.length === 0) {
      listEl.appendChild(el("div", { className: "state-panel" }, el("strong", { text: "No matches" }), el("span", { text: `Nothing matched "${searchInput.value.trim()}". Try clearing the search box.` })));
      return;
    }
    listEl.appendChild(el("div", { className: "grid" }, filtered.map(renderCard)));
  }

  async function loadScripts() {
    try {
      const res = await fetch("/scripts.json", { cache: "no-cache" });
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      const data = await res.json();
      if (!Array.isArray(data)) throw new Error("scripts.json did not return an array");
      allScripts = data;
      const latestMs = allScripts.reduce((m, s) => Math.max(m, Date.parse(s.publishedAt || "") || 0), 0);
      statsRow.textContent = "";
      statsRow.appendChild(el("span", { className: "stat-pill" }, el("strong", { text: String(allScripts.length) }), ` ${allScripts.length === 1 ? "script" : "scripts"}`));
      if (latestMs > 0) {
        statsRow.appendChild(el("span", { className: "stat-pill" }, "Latest ", el("strong", { text: formatDate(new Date(latestMs).toISOString()) })));
      }
      renderClientFallback();
    } catch (err) {
      statusEl.textContent = "Could not load scripts manifest";
      listEl.textContent = "";
      listEl.appendChild(el("div", { className: "state-panel" }, el("strong", { text: "Failed to load /scripts.json" }), el("span", { text: `Error: ${err && err.message ? err.message : String(err)}.` })));
    }
  }

  function hydrateSsr() {
    if (listEl.querySelector('[data-ssr="empty"]')) return true;
    const grid = listEl.querySelector('.grid[data-ssr="grid"]');
    if (!grid) return false;

    const cards = Array.from(grid.querySelectorAll(":scope > .card"));
    const items = cards.map((card) => {
      const iconBox = card.querySelector(".app-icon.has-img");
      if (iconBox) {
        const iconImg = iconBox.querySelector("img");
        const monogram = iconBox.getAttribute("data-monogram") || "?";
        const fallback = () => {
          iconBox.classList.remove("has-img");
          iconBox.textContent = monogram;
        };
        if (iconImg) {
          iconImg.addEventListener("error", fallback);
          if (iconImg.complete && iconImg.naturalWidth === 0) fallback();
        }
      }

      const mediaBtn = card.querySelector("button.card-media");
      const modeBadge = (card.querySelector(".badge-os") || {}).textContent || "CLI / No UI";
      if (mediaBtn) {
        const mediaImg = mediaBtn.querySelector("img");
        let replaced = false;
        const swapToPlaceholder = () => {
          if (replaced || !mediaBtn.parentNode) return;
          replaced = true;
          mediaBtn.replaceWith(placeholderMedia(modeBadge));
        };
        const checkSize = () => {
          if (mediaImg && (mediaImg.naturalWidth < 100 || mediaImg.naturalHeight < 80)) swapToPlaceholder();
        };
        if (mediaImg) {
          mediaImg.addEventListener("load", checkSize);
          mediaImg.addEventListener("error", swapToPlaceholder);
          if (mediaImg.complete) {
            if (mediaImg.naturalWidth === 0) swapToPlaceholder();
            else checkSize();
          }
        }
        let urls = [];
        try {
          const parsed = JSON.parse(mediaBtn.getAttribute("data-screenshots") || "[]");
          if (Array.isArray(parsed)) urls = parsed.map(safeUrl).filter(Boolean);
        } catch {}
        const lbLabel = mediaBtn.getAttribute("data-lb-title") || "Preview";
        mediaBtn.addEventListener("click", () => openLightbox(lbLabel, urls, 0, mediaBtn));
      } else if (!card.querySelector(".card-media")) {
        card.insertBefore(placeholderMedia(modeBadge), card.firstChild);
      }

      wireCopyButtons(card);
      return {
        node: card,
        repo: card.getAttribute("data-repo") || "",
        publishedMs: Number(card.getAttribute("data-published-ms")) || 0,
        fileCount: Number(card.getAttribute("data-file-count")) || 0,
        searchText: card.getAttribute("data-search") || ""
      };
    });

    const noMatchMsg = el("span");
    const noMatchPanel = el("div", { className: "state-panel", hidden: true }, el("strong", { text: "No matches" }), noMatchMsg);
    listEl.appendChild(noMatchPanel);

    function applyFilterAndSort() {
      const rawQuery = searchInput.value.trim();
      const query = rawQuery.toLowerCase();
      const sortBy = sortSelect.value;

      const sorted = items.slice().sort((a, b) => {
        if (sortBy === "name") return a.repo.localeCompare(b.repo, undefined, { sensitivity: "base" });
        if (sortBy === "name-desc") return b.repo.localeCompare(a.repo, undefined, { sensitivity: "base" });
        if (b.publishedMs !== a.publishedMs) return b.publishedMs - a.publishedMs;
        return a.repo.localeCompare(b.repo, undefined, { sensitivity: "base" });
      });

      let visibleCount = 0;
      let totalFiles = 0;
      const frag = document.createDocumentFragment();
      for (const item of sorted) {
        const match = !query || item.searchText.includes(query);
        item.node.hidden = !match;
        if (match) {
          visibleCount++;
          totalFiles += item.fileCount;
        }
        frag.appendChild(item.node);
      }
      grid.appendChild(frag);
      statusEl.textContent = `Showing ${visibleCount} of ${cards.length} ${cards.length === 1 ? "project" : "projects"} · ${totalFiles} ${totalFiles === 1 ? "file" : "files"}`;
      if (visibleCount === 0) {
        grid.hidden = true;
        noMatchMsg.textContent = `Nothing matched "${rawQuery}". Try clearing the search box.`;
        noMatchPanel.hidden = false;
      } else {
        noMatchPanel.hidden = true;
        grid.hidden = false;
      }
    }

    searchInput.addEventListener("input", applyFilterAndSort);
    sortSelect.addEventListener("change", applyFilterAndSort);
    applyIconHues(listEl);
    return true;
  }

  wireCopyButtons(document);
  if (!hydrateSsr()) {
    searchInput.addEventListener("input", renderClientFallback);
    sortSelect.addEventListener("change", renderClientFallback);
    loadScripts();
  }
})();

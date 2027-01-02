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

  let allApps = [];
  let lbState = { title: "", urls: [], index: 0, returnFocus: null };

  if (!searchInput || !sortSelect || !statsRow || !statusEl || !listEl || !lightbox || !lbTitle || !lbCount || !lbImg || !lbOpen || !lbPrev || !lbNext || !lbClose) {
    return;
  }

  function el(tag, attrs, ...children) {
    const node = document.createElement(tag);
    if (attrs) {
      for (const [key, value] of Object.entries(attrs)) {
        if (value === null || value === undefined || value === false) continue;
        if (key === "className") {
          node.className = value;
        } else if (key === "text") {
          node.textContent = value;
        } else if (key.startsWith("on") && typeof value === "function") {
          node.addEventListener(key.slice(2).toLowerCase(), value);
        } else if (value === true) {
          node.setAttribute(key, "");
        } else {
          node.setAttribute(key, String(value));
        }
      }
    }
    for (const child of children.flat()) {
      if (child === null || child === undefined || child === false) continue;
      node.appendChild(child instanceof Node ? child : document.createTextNode(String(child)));
    }
    return node;
  }

  /* xps-act-helper:start */
  function makeXpsActSvg(className, viewBox, mode, shapes) {
    const ns = "http://www.w3.org/2000/svg";
    const svg = document.createElementNS(ns, "svg");
    svg.setAttribute("class", className);
    svg.setAttribute("viewBox", viewBox);
    svg.setAttribute("width", "14");
    svg.setAttribute("height", "14");
    svg.setAttribute("aria-hidden", "true");
    if (mode === "stroke") {
      svg.setAttribute("fill", "none");
      svg.setAttribute("stroke", "currentColor");
      svg.setAttribute("stroke-width", "2");
      svg.setAttribute("stroke-linecap", "round");
      svg.setAttribute("stroke-linejoin", "round");
    } else {
      svg.setAttribute("fill", "currentColor");
    }
    for (const [tag, attrs] of shapes) {
      const node = document.createElementNS(ns, tag);
      for (const [k, v] of Object.entries(attrs)) node.setAttribute(k, v);
      svg.appendChild(node);
    }
    return svg;
  }

  function makeXpsActMenu(title, targetUrl) {
    const caption = `${title} — Windows tool by Danny Wareham`;
    const mainSvg = makeXpsActSvg("xps-act-icon", "0 0 24 24", "stroke", [
      ["circle", { cx: "18", cy: "5", r: "3" }],
      ["circle", { cx: "6", cy: "12", r: "3" }],
      ["circle", { cx: "18", cy: "19", r: "3" }],
      ["line", { x1: "8.59", y1: "13.51", x2: "15.42", y2: "17.49" }],
      ["line", { x1: "15.41", y1: "6.51", x2: "8.59", y2: "10.49" }]
    ]);
    const xSvg = makeXpsActSvg("xps-act-icon", "0 0 24 24", "fill", [
      ["path", { d: "M18.244 2.25h3.308l-7.227 8.26 8.502 11.24H16.17l-5.214-6.817L4.99 21.75H1.68l7.73-8.835L1.254 2.25H8.08l4.713 6.231zm-1.161 17.52h1.833L7.084 4.126H5.117z" }]
    ]);
    const fbSvg = makeXpsActSvg("xps-act-icon", "0 0 24 24", "fill", [
      ["path", { d: "M14 13.5h2.5l1-4H14v-2c0-1.03 0-2 2-2h1.5V2.14c-.326-.043-1.557-.14-2.857-.14C11.928 2 10 3.657 10 6.7v2.8H7v4h3V22h4z" }]
    ]);
    const liSvg = makeXpsActSvg("xps-act-icon", "0 0 24 24", "fill", [
      ["path", { d: "M19 3a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2zm-.5 15.5v-5.3a3.26 3.26 0 0 0-3.26-3.26c-.85 0-1.84.52-2.28 1.3v-1.11h-2.79v8.37h2.79v-4.93c0-.77.62-1.4 1.39-1.4a1.4 1.4 0 0 1 1.4 1.4v4.93zM6.88 8.56a1.68 1.68 0 0 0 1.68-1.68c0-.93-.75-1.69-1.68-1.69a1.69 1.69 0 0 0-1.69 1.69c0 .93.76 1.68 1.69 1.68m1.39 9.94v-8.37H5.5v8.37z" }]
    ]);
    const linkSvg = makeXpsActSvg("xps-act-icon xps-act-icon-link", "0 0 24 24", "stroke", [
      ["path", { d: "M10 13a5 5 0 0 0 7.54.54l3-3a5 5 0 0 0-7.07-7.07l-1.72 1.71" }],
      ["path", { d: "M14 11a5 5 0 0 0-7.54-.54l-3 3a5 5 0 0 0 7.07 7.07l1.71-1.71" }]
    ]);
    const checkSvg = makeXpsActSvg("xps-act-icon xps-act-icon-check", "0 0 24 24", "stroke", [
      ["polyline", { points: "20 6 9 17 4 12" }]
    ]);
    checkSvg.setAttribute("stroke-width", "2.5");

    return el(
      "span",
      { className: "xps-act-menu", "data-xps-text": caption, "data-xps-url": targetUrl },
      el(
        "button",
        { type: "button", className: "btn xps-act-toggle", "aria-expanded": "false", "aria-haspopup": "menu" },
        mainSvg,
        el("span", { text: "Share" })
      ),
      el(
        "span",
        { className: "xps-act-pop", role: "menu", hidden: true },
        el("button", { type: "button", className: "xps-act-item", role: "menuitem", "data-xps-net": "x" }, xSvg, el("span", { text: "X" })),
        el("button", { type: "button", className: "xps-act-item", role: "menuitem", "data-xps-net": "fb" }, fbSvg, el("span", { text: "Facebook" })),
        el("button", { type: "button", className: "xps-act-item", role: "menuitem", "data-xps-net": "li" }, liSvg, el("span", { text: "LinkedIn" })),
        el("button", { type: "button", className: "xps-act-item", role: "menuitem", "data-xps-net": "cp" }, linkSvg, checkSvg, el("span", { className: "xps-act-label", text: "Copy link" }))
      )
    );
  }
  /* xps-act-helper:end */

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

  function formatSize(sizeMb) {
    if (!sizeMb && sizeMb !== 0) return "";
    return `${sizeMb} MB`;
  }

  function buildPsCommand(fileName) {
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

  function getScreenshots(app) {
    const list = Array.isArray(app.screenshots) ? app.screenshots.slice() : [];
    if (app.screenshotUrl && !list.includes(app.screenshotUrl)) {
      list.unshift(app.screenshotUrl);
    }
    const out = [];
    const seen = new Set();
    for (const item of list) {
      const url = safeUrl(item);
      if (url && !seen.has(url)) {
        seen.add(url);
        out.push(url);
      }
    }
    return out;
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
      !e.ctrlKey &&
      !e.metaKey &&
      !e.altKey &&
      document.activeElement !== searchInput &&
      !/^(INPUT|TEXTAREA|SELECT)$/.test((document.activeElement || {}).tagName || "")
    ) {
      e.preventDefault();
      searchInput.focus();
    }
  });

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

  function makeCopyButton(label, textToCopy) {
    const btn = el("button", { type: "button", className: "btn btn-sm", text: label });
    btn.addEventListener("click", () => copyText(textToCopy, btn, label));
    return btn;
  }

  function normalizeFiles(app) {
    if (Array.isArray(app.files) && app.files.length > 0) return app.files;
    if (!app.downloadUrl) return [];
    let name = `${app.repo || "download"}.exe`;
    try {
      const tail = new URL(app.downloadUrl, window.location.origin).pathname.split("/").filter(Boolean).pop();
      if (tail) name = decodeURIComponent(tail);
    } catch {}
    return [{
      name,
      downloadUrl: app.downloadUrl,
      localPath: "",
      sha256: app.sha256 || "",
      sizeMb: app.sizeMb || "",
      mirrored:
        app.downloadUrl.startsWith(window.location.origin) ||
        (app.downloadUrl.startsWith("/") && !app.downloadUrl.startsWith("//"))
    }];
  }

  function renderAppIcon(app) {
    const hue = getAccentHue(app.repo);
    const iconBox = el("div", {
      className: "app-icon",
      "data-hue": hue,
      "aria-hidden": "true"
    });
    const iconUrl = safeUrl(app.iconUrl);
    if (iconUrl) {
      iconBox.classList.add("has-img");
      const img = el("img", { src: iconUrl, alt: "", loading: "lazy", referrerpolicy: "no-referrer" });
      img.addEventListener("error", () => {
        iconBox.classList.remove("has-img");
        iconBox.textContent = getMonogram(app.repo);
      });
      iconBox.appendChild(img);
    } else {
      iconBox.textContent = getMonogram(app.repo);
    }
    return iconBox;
  }

  function makeNoGuiPlaceholder() {
    return el(
      "div",
      { className: "card-media is-placeholder" },
      el("img", {
        src: NO_GUI_IMG,
        alt: "No GUI",
        width: "1280",
        height: "720",
        loading: "lazy"
      }),
      el("span", { className: "media-pill", text: "No GUI" })
    );
  }

  function renderScreenshot(app) {
    const urls = getScreenshots(app);
    if (!urls.length) return makeNoGuiPlaceholder();

    const btn = el("button", {
      type: "button",
      className: "card-media",
      "aria-label": `Expand screenshot for ${app.repo}`
    });

    const img = el("img", {
      src: urls[0],
      alt: `${app.repo} screenshot`,
      loading: "lazy",
      referrerpolicy: "no-referrer"
    });

    let replaced = false;
    const swapToPlaceholder = () => {
      if (replaced || !btn.parentNode) return;
      replaced = true;
      btn.replaceWith(makeNoGuiPlaceholder());
    };

    img.addEventListener("load", () => {
      if (img.naturalWidth < 100 || img.naturalHeight < 80) {
        swapToPlaceholder();
      }
    });
    img.addEventListener("error", swapToPlaceholder);

    btn.appendChild(img);
    btn.appendChild(
      el("span", {
        className: "media-pill",
        text: urls.length > 1 ? `1 / ${urls.length} · Expand` : "Expand"
      })
    );
    btn.addEventListener("click", () => openLightbox(app.repo || "Preview", urls, 0, btn));
    return btn;
  }

  function renderFileVerification(file) {
    if (!file.sha256) return null;
    return el(
      "div",
      { className: "hash-box" },
      el(
        "div",
        { className: "hash-top" },
        el("span", { className: "hash-filename", text: file.name || "Installer" }),
        el("span", { text: "SHA-256" })
      ),
      el("div", { className: "hash-value", text: file.sha256 }),
      el(
        "div",
        { className: "copy-row" },
        makeCopyButton("Copy hash", file.sha256),
        makeCopyButton("Copy PS check", buildPsCommand(file.name))
      )
    );
  }

  function renderCard(app, query) {
    const files = normalizeFiles(app);
    const isSingle = files.length === 1;
    const isMulti = files.length > 1;
    const ghUrl = safeUrl(app.githubUrl);
    const storeId = typeof app.storeId === "string" ? app.storeId.trim() : "";
    const storeUrl = storeId ? safeUrl(`https://apps.microsoft.com/detail/${encodeURIComponent(storeId)}`) : "";
    const pubDate = formatDate(app.publishedAt);
    const allMirrored = files.length > 0 && files.every((f) => Boolean(f.mirrored));
    const anyMirrored = files.some((f) => Boolean(f.mirrored));

    const titleNode = ghUrl
      ? el("a", { href: ghUrl, target: "_blank", rel: "noopener noreferrer", text: app.repo })
      : document.createTextNode(app.repo || "Untitled");

    const badges = [
      app.version ? el("span", { className: "badge badge-ver", text: app.version }) : null,
      allMirrored
        ? el("span", { className: "badge badge-ok", text: "Mirrored" })
        : anyMirrored
          ? el("span", { className: "badge badge-warn", text: "Partial mirror" })
          : el("span", { className: "badge badge-ok", text: "Direct GitHub" }),
      storeUrl ? el("span", { className: "badge badge-store", text: "Microsoft Store" }) : null
    ];

    const card = el("article", { className: isMulti ? "card card-wide" : "card" });
    const media = renderScreenshot(app);
    if (media) card.appendChild(media);

    card.appendChild(
      el(
        "div",
        { className: "card-head" },
        el(
          "div",
          { className: "card-identity" },
          renderAppIcon(app),
          el(
            "div",
            { className: "card-title-group" },
            el("h2", { className: "card-title" }, titleNode),
            el(
              "div",
              { className: "meta-line" },
              pubDate ? el("span", { text: `Released ${pubDate}` }) : null,
              el("span", { text: `${files.length} ${files.length === 1 ? "file" : "files"}` })
            )
          )
        ),
        el("div", { className: "badges" }, badges)
      )
    );

    card.appendChild(el("p", { className: "desc", text: app.description || "No repository description provided." }));

    const actions = el("div", { className: "actions" });
    if (isSingle) {
      const file = files[0];
      const dlUrl = safeUrl(file.downloadUrl);
      if (dlUrl) {
        const sizeText = formatSize(file.sizeMb);
        actions.appendChild(
          el("a", {
            className: "btn btn-primary",
            href: dlUrl,
            download: file.mirrored ? "" : false,
            rel: "noopener noreferrer",
            text: sizeText ? `Download (${sizeText})` : "Download"
          })
        );
      }
      if (file.mirrored && app.repo) {
        actions.appendChild(makeCopyButton("Copy /dl/ link", `${window.location.origin}/dl/${encodeURIComponent(app.repo)}`));
      }
    }
    if (storeUrl) {
      actions.appendChild(
        el("a", {
          className: "btn btn-store",
          href: storeUrl,
          target: "_blank",
          rel: "noopener noreferrer",
          text: "Microsoft Store"
        })
      );
    }
    if (ghUrl) {
      actions.appendChild(
        el("a", {
          className: "btn",
          href: ghUrl,
          target: "_blank",
          rel: "noopener noreferrer",
          text: "GitHub"
        })
      );
      /* xps-act-action:start */
      if (String(app.repo || "").toLowerCase() !== "waresoft-software-archive") {
        actions.appendChild(makeXpsActMenu(app.repo || "Tool", ghUrl));
      }
      /* xps-act-action:end */
    }
    card.appendChild(actions);

    if (isSingle) {
      const hashBlock = renderFileVerification(files[0]);
      if (hashBlock) card.appendChild(hashBlock);
    }

    if (isMulti) {
      const fileMatch = Boolean(query && files.some((f) => String(f.name || "").toLowerCase().includes(query)));
      const rows = files.map((file) => {
        const dlUrl = safeUrl(file.downloadUrl);
        const sizeText = formatSize(file.sizeMb);
        return el(
          "div",
          { className: "file-row" },
          el(
            "div",
            { className: "file-row-top" },
            el(
              "div",
              { className: "file-meta" },
              el("span", { className: "hash-filename", text: file.name || "Installer" }),
              sizeText ? el("span", { className: "file-size", text: sizeText }) : null,
              el("span", {
                className: "badge badge-ok",
                text: file.mirrored ? "Mirrored" : "GitHub"
              })
            ),
            el(
              "div",
              { className: "copy-row" },
              file.sha256 ? makeCopyButton("Copy hash", file.sha256) : null,
              file.sha256 ? makeCopyButton("PS check", buildPsCommand(file.name)) : null,
              dlUrl
                ? el("a", {
                    className: "btn btn-primary btn-sm",
                    href: dlUrl,
                    download: file.mirrored ? "" : false,
                    rel: "noopener noreferrer",
                    text: "Download"
                  })
                : null
            )
          ),
          file.sha256 ? el("div", { className: "hash-value", text: `SHA-256: ${file.sha256}` }) : null
        );
      });

      card.appendChild(
        el(
          "details",
          { open: fileMatch },
          el("summary", { text: `View ${files.length} .exe downloads` }),
          el("div", { className: "files-list" }, rows)
        )
      );
    }

    if (typeof app.notes === "string" && app.notes.trim()) {
      const cleanNotes = app.notes
        .split(/(```[\s\S]*?```|~~~[\s\S]*?~~~)/)
        .map((part, idx) => {
          if (idx % 2 === 1) return part;
          return part
            .replace(/<picture\b[^>]*>[\s\S]*?<\/picture>/gi, "")
            .replace(/<img\b(?:"[^"]*"|'[^']*'|[^>'"])*>/gi, "")
            .replace(/<a\b(?:"[^"]*"|'[^']*'|[^>'"])*>\s*<\/a>/gi, "")
            .replace(/\[!\[[^\]]*\]\(\s*(?:<[^>]+>|[^)\s]+)(?:\s+(?:"[^"]*"|'[^']*'))?\s*\)\]\(\s*(?:<[^>]+>|[^)\s]+)(?:\s+(?:"[^"]*"|'[^']*'))?\s*\)/gi, "")
            .replace(/!\[[^\]]*\]\(\s*(?:<[^>]+>|[^)\s]+)(?:\s+(?:"[^"]*"|'[^']*'))?\s*\)/gi, "")
            .replace(/\[!\[[^\]]*\]\[[^\]]*\]\]\([^)]*\)/g, "")
            .replace(/\[!\[[^\]]*\]\[[^\]]*\]\]\[[^\]]*\]/g, "")
            .replace(/!\[[^\]]*\]\[[^\]]*\]/g, "");
        })
        .join("")
        .split(/\r?\n/)
        .filter((line) => {
          const s = line.trim();
          if (s.toLowerCase().includes("github.com/user-attachments/")) return false;
          if (/^<\/?(p|div|br)\b[^>]*>$/i.test(s)) return false;
          if (/^<(p|div)\b[^>]*>\s*<\/\1>$/i.test(s)) return false;
          return true;
        })
        .join("\n")
        .replace(/\n{3,}/g, "\n\n")
        .trim();
      if (cleanNotes) {
        card.appendChild(
          el(
            "details",
            null,
            el("summary", { text: "Release notes" }),
            el("pre", { className: "notes-body is-raw", text: cleanNotes })
          )
        );
      }
    }

    return card;
  }

  function renderStats() {
    const totalFiles = allApps.reduce((sum, app) => sum + normalizeFiles(app).length, 0);
    const latestTime = allApps.reduce((max, app) => {
      const t = Date.parse(app.publishedAt || "") || 0;
      return t > max ? t : max;
    }, 0);

    statsRow.textContent = "";
    statsRow.appendChild(el("span", { className: "stat-pill" }, el("strong", { text: String(allApps.length) }), ` ${allApps.length === 1 ? "project" : "projects"}`));
    statsRow.appendChild(el("span", { className: "stat-pill" }, el("strong", { text: String(totalFiles) }), ` ${totalFiles === 1 ? "file" : "files"} on GitHub`));
    if (latestTime > 0) {
      statsRow.appendChild(el("span", { className: "stat-pill" }, "Latest ", el("strong", { text: formatDate(new Date(latestTime).toISOString()) })));
    }
  }

  function render() {
    const query = searchInput.value.trim().toLowerCase();
    const sortBy = sortSelect.value;

    const filtered = allApps.filter((app) => {
      if (!query) return true;
      const files = normalizeFiles(app);
      return [app.repo, app.description, app.version, ...files.map((f) => f.name)]
        .filter(Boolean)
        .join(" ")
        .toLowerCase()
        .includes(query);
    });

    filtered.sort((a, b) => {
      if (sortBy === "name") return String(a.repo || "").localeCompare(String(b.repo || ""), undefined, { sensitivity: "base" });
      if (sortBy === "name-desc") return String(b.repo || "").localeCompare(String(a.repo || ""), undefined, { sensitivity: "base" });
      const timeA = Date.parse(a.publishedAt || "") || 0;
      const timeB = Date.parse(b.publishedAt || "") || 0;
      if (timeB !== timeA) return timeB - timeA;
      return String(a.repo || "").localeCompare(String(b.repo || ""), undefined, { sensitivity: "base" });
    });

    const totalFiles = filtered.reduce((sum, app) => sum + normalizeFiles(app).length, 0);
    statusEl.textContent = `Showing ${filtered.length} of ${allApps.length} ${allApps.length === 1 ? "project" : "projects"} · ${totalFiles} ${totalFiles === 1 ? "file" : "files"}`;
    listEl.textContent = "";

    if (allApps.length === 0) {
      listEl.appendChild(
        el(
          "div",
          { className: "state-panel" },
          el("strong", { text: "No releases found yet" }),
          el("span", { text: "Publish a stable GitHub release with an .exe asset, then run the sync workflow." })
        )
      );
      return;
    }

    if (filtered.length === 0) {
      listEl.appendChild(
        el(
          "div",
          { className: "state-panel" },
          el("strong", { text: "No matches" }),
          el("span", { text: `Nothing matched "${searchInput.value.trim()}". Try clearing the search box.` })
        )
      );
      return;
    }

    listEl.appendChild(el("div", { className: "grid" }, filtered.map((app) => renderCard(app, query))));
  }

  async function loadApps() {
    try {
      const res = await fetch("/apps.json", { cache: "no-cache" });
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      const data = await res.json();
      if (!Array.isArray(data)) throw new Error("apps.json did not return an array");
      allApps = data;
      renderStats();
      render();
    } catch (err) {
      statusEl.textContent = "Could not load release manifest";
      listEl.textContent = "";
      listEl.appendChild(
        el(
          "div",
          { className: "state-panel" },
          el("strong", { text: "Failed to load /apps.json" }),
          el("span", { text: `Error: ${err && err.message ? err.message : String(err)}.` })
        )
      );
    }
  }

  function wireCopyButton(btn) {
    const idleLabel = btn.textContent;
    btn.addEventListener("click", () => {
      const path = btn.getAttribute("data-copy-path");
      const text = path
        ? `${window.location.origin}${path}`
        : (btn.getAttribute("data-copy") || "");
      copyText(text, btn, idleLabel);
    });
  }

  function hydrateSsr() {
    if (listEl.querySelector('[data-ssr="empty"]')) return true;

    const grid = listEl.querySelector('.grid[data-ssr="grid"]');
    if (!grid) return false;

    const cards = Array.from(grid.querySelectorAll(":scope > .card"));
    const totalApps = cards.length;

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
      if (mediaBtn) {
        const mediaImg = mediaBtn.querySelector("img");
        let replaced = false;
        const swapToPlaceholder = () => {
          if (replaced || !mediaBtn.parentNode) return;
          replaced = true;
          mediaBtn.replaceWith(makeNoGuiPlaceholder());
        };
        const checkSize = () => {
          if (mediaImg && (mediaImg.naturalWidth < 100 || mediaImg.naturalHeight < 80)) {
            swapToPlaceholder();
          }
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
        card.insertBefore(makeNoGuiPlaceholder(), card.firstChild);
      }

      card.querySelectorAll("[data-copy], [data-copy-path]").forEach(wireCopyButton);

      let fileNames = [];
      try {
        const parsed = JSON.parse(card.getAttribute("data-file-names") || "[]");
        if (Array.isArray(parsed)) fileNames = parsed;
      } catch {}

      return {
        node: card,
        repo: card.getAttribute("data-repo") || "",
        publishedMs: Number(card.getAttribute("data-published-ms")) || 0,
        fileCount: Number(card.getAttribute("data-file-count")) || 0,
        searchText: card.getAttribute("data-search") || "",
        fileNames,
        detailsEl: card.querySelector("details.files-details")
      };
    });

    const noMatchMsg = el("span");
    const noMatchPanel = el(
      "div",
      { className: "state-panel", hidden: true },
      el("strong", { text: "No matches" }),
      noMatchMsg
    );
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
        if (item.detailsEl) {
          item.detailsEl.open = Boolean(query && item.fileNames.some((n) => n.includes(query)));
        }
        if (match) {
          visibleCount++;
          totalFiles += item.fileCount;
        }
        frag.appendChild(item.node);
      }
      grid.appendChild(frag);

      statusEl.textContent = `Showing ${visibleCount} of ${totalApps} ${totalApps === 1 ? "project" : "projects"} · ${totalFiles} ${totalFiles === 1 ? "file" : "files"}`;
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
    if (searchInput.value.trim() || sortSelect.value !== "updated") {
      applyFilterAndSort();
    }
    return true;
  }

  const archiveSection = document.getElementById("waresoft-archive");
  const archiveJumpBtn = document.getElementById("archive-jump-btn");
  const archiveFilterBtns = archiveSection ? Array.from(archiveSection.querySelectorAll(".archive-filter")) : [];
  const archiveItems = archiveSection ? Array.from(archiveSection.querySelectorAll(".archive-item")) : [];
  let archiveFilter = "all";

  function prefersReducedMotion() {
    return Boolean(window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches);
  }

  function pulseElement(node) {
    if (!node) return;
    node.classList.remove("is-highlighted");
    void node.offsetWidth;
    node.classList.add("is-highlighted");
    window.clearTimeout(node._hlTimer);
    node._hlTimer = window.setTimeout(() => node.classList.remove("is-highlighted"), 2300);
  }

  function findArchiveCard() {
    const cards = Array.from(listEl.querySelectorAll(".card"));
    return cards.find((card) => {
      const repo = (card.getAttribute("data-repo") || "").toLowerCase();
      if (repo === "waresoft-software-archive") return true;
      const title = (card.querySelector(".card-title")?.textContent || "").trim().toLowerCase();
      return title.includes("waresoft-software-archive");
    }) || null;
  }

  function findRowByFileName(card, fileName) {
    const target = String(fileName || "").toLowerCase();
    if (!card || !target) return null;
    return Array.from(card.querySelectorAll(".file-row")).find((row) => {
      const name = (row.querySelector(".hash-filename")?.textContent || "").trim().toLowerCase();
      return name === target;
    }) || null;
  }

  function jumpToArchiveDescription(itemId) {
    if (!itemId) return;
    const target = document.getElementById(itemId);
    if (!target) return;
    if (target.hidden) applyArchiveFilter("all");
    if (window.history && window.history.replaceState) {
      window.history.replaceState(null, "", `#${itemId}`);
    }
    window.requestAnimationFrame(() => {
      target.scrollIntoView({ behavior: prefersReducedMotion() ? "auto" : "smooth", block: "center" });
      pulseElement(target);
      const focusEl = target.querySelector("a[href], button");
      if (focusEl && typeof focusEl.focus === "function") {
        window.setTimeout(() => {
          try { focusEl.focus({ preventScroll: true }); } catch { focusEl.focus(); }
        }, prefersReducedMotion() ? 0 : 280);
      }
    });
  }

  function jumpToArchiveCatalog(fileName, rowId) {
    let card = findArchiveCard();
    if ((!card || card.hidden) && searchInput.value.trim()) {
      searchInput.value = "";
      searchInput.dispatchEvent(new Event("input"));
      card = findArchiveCard();
    }
    if (!card) {
      listEl.scrollIntoView({ behavior: prefersReducedMotion() ? "auto" : "smooth", block: "start" });
      return;
    }
    const details = card.querySelector("details.files-details") ||
      Array.from(card.querySelectorAll("details")).find((d) => d.querySelector(".file-row"));
    if (details) details.open = true;

    const targetRow =
      (rowId ? document.getElementById(rowId) : null) ||
      (fileName ? findRowByFileName(card, fileName) : null);
    const scrollTarget = targetRow || card;
    if (targetRow && targetRow.id && window.history && window.history.replaceState) {
      window.history.replaceState(null, "", `#${targetRow.id}`);
    }
    scrollTarget.scrollIntoView({ behavior: prefersReducedMotion() ? "auto" : "smooth", block: targetRow ? "center" : "start" });
    pulseElement(scrollTarget);

    const focusEl = targetRow
      ? (targetRow.querySelector("button, a[href]") || null)
      : (details ? details.querySelector("summary") : card.querySelector("a[href]"));
    if (focusEl && typeof focusEl.focus === "function") {
      window.setTimeout(() => {
        try { focusEl.focus({ preventScroll: true }); } catch { focusEl.focus(); }
      }, prefersReducedMotion() ? 0 : 280);
    }
  }

  function applyArchiveFilter(nextFilter) {
    archiveFilter = nextFilter || "all";
    for (const btn of archiveFilterBtns) {
      const active = btn.getAttribute("data-filter") === archiveFilter;
      btn.classList.toggle("is-active", active);
      btn.setAttribute("aria-pressed", active ? "true" : "false");
    }
    for (const item of archiveItems) {
      const cat = item.getAttribute("data-category") || "";
      item.hidden = archiveFilter !== "all" && cat !== archiveFilter;
    }
  }

  function revealArchiveHashTarget() {
    const hash = window.location.hash;
    if (!hash || hash.length < 2) return;
    let id = "";
    try {
      id = decodeURIComponent(hash.slice(1));
    } catch {
      return;
    }
    const target = document.getElementById(id);
    if (!target) return;
    if (target.classList.contains("archive-item") && target.hidden) {
      applyArchiveFilter("all");
      window.requestAnimationFrame(() => target.scrollIntoView({ behavior: "auto", block: "start" }));
    } else if (target.classList.contains("file-row")) {
      const details = target.closest("details");
      if (details) details.open = true;
      window.requestAnimationFrame(() => {
        target.scrollIntoView({ behavior: "auto", block: "center" });
        pulseElement(target);
      });
    }
  }

  if (archiveSection) {
    archiveFilterBtns.forEach((btn) => {
      btn.addEventListener("click", () => applyArchiveFilter(btn.getAttribute("data-filter") || "all"));
    });
    if (archiveJumpBtn) {
      archiveJumpBtn.addEventListener("click", (e) => {
        e.preventDefault();
        jumpToArchiveCatalog("", "");
      });
    }
    archiveSection.addEventListener("click", (e) => {
      const jumpLink = e.target.closest("[data-jump-file]");
      if (!jumpLink) return;
      e.preventDefault();
      const href = jumpLink.getAttribute("href") || "";
      const rowId = href.startsWith("#") ? href.slice(1) : "";
      jumpToArchiveCatalog(jumpLink.getAttribute("data-jump-file") || "", rowId);
    });
    listEl.addEventListener("click", (e) => {
      const link = e.target.closest(".file-product-name, .file-product-detail-link");
      if (!link) return;
      const href = link.getAttribute("href") || "";
      if (!href.startsWith("#") || href.length < 2) return;
      e.preventDefault();
      jumpToArchiveDescription(href.slice(1));
    });
    window.addEventListener("hashchange", revealArchiveHashTarget);
  }

  if (!hydrateSsr()) {
    searchInput.addEventListener("input", render);
    sortSelect.addEventListener("change", render);
    loadApps();
  } else {
    revealArchiveHashTarget();
  }
})();

/* CSP-safe dynamic hue assignment for .app-icon[data-hue] elements */
;(function () {
  function setIconHue(el) {
    var hue = Number(el.getAttribute('data-hue'));
    if (isFinite(hue) && hue >= 0 && hue <= 360) {
      el.style.setProperty('--hue', String(hue));
    }
  }

  function applyIconHues(root) {
    var scope = root && root.querySelectorAll ? root : document;
    var nodes = scope.querySelectorAll('.app-icon[data-hue]');
    for (var i = 0; i < nodes.length; i++) {
      setIconHue(nodes[i]);
    }
  }

  function startIconHueSync() {
    applyIconHues(document);
    var list = document.getElementById('app-list');
    if (list && typeof MutationObserver === 'function') {
      var obs = new MutationObserver(function (mutations) {
        for (var i = 0; i < mutations.length; i++) {
          var added = mutations[i].addedNodes;
          for (var j = 0; j < added.length; j++) {
            var node = added[j];
            if (node.nodeType === 1) {
              if (node.matches && node.matches('.app-icon[data-hue]')) {
                setIconHue(node);
              }
              if (node.querySelectorAll) {
                applyIconHues(node);
              }
            }
          }
        }
      });
      obs.observe(list, { childList: true, subtree: true });
    }
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', startIconHueSync);
  } else {
    startIconHueSync();
  }
})();

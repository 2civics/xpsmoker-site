(() => {
      const THEME_KEY = "xpsmoker-theme";
      const root = document.documentElement;
      const themeBtn = document.getElementById("theme-toggle");
      const searchInput = document.getElementById("search-input");
      const tagSelect = document.getElementById("tag-select");
      const sortSelect = document.getElementById("sort-select");
      const statsRow = document.getElementById("stats-row");
      const statusEl = document.getElementById("status");
      const grid = document.getElementById("articles-grid");
      const noMatches = document.getElementById("no-matches");
      const noMatchesMsg = document.getElementById("no-matches-msg");

      function getSavedTheme() {
        try {
          const val = localStorage.getItem(THEME_KEY);
          return val === "light" || val === "dark" ? val : "";
        } catch {
          return "";
        }
      }

      function saveTheme(val) {
        try {
          localStorage.setItem(THEME_KEY, val);
        } catch {}
      }

      function getEffectiveTheme(saved) {
        if (saved === "light" || saved === "dark") return saved;
        return window.matchMedia && window.matchMedia("(prefers-color-scheme: light)").matches
          ? "light"
          : "dark";
      }

      function applyTheme(saved) {
        if (saved === "light" || saved === "dark") {
          root.setAttribute("data-theme", saved);
        } else {
          root.removeAttribute("data-theme");
        }
        const effective = getEffectiveTheme(saved);
        themeBtn.textContent = effective === "light" ? "Dark mode" : "Light mode";
        themeBtn.setAttribute("aria-label", `Switch to ${effective === "light" ? "dark" : "light"} mode`);
      }

      applyTheme(getSavedTheme());

      themeBtn.addEventListener("click", () => {
        const next = getEffectiveTheme(getSavedTheme()) === "light" ? "dark" : "light";
        saveTheme(next);
        applyTheme(next);
      });

      if (window.matchMedia) {
        window.matchMedia("(prefers-color-scheme: light)").addEventListener("change", () => {
          if (!getSavedTheme()) applyTheme("");
        });
      }

      function formatShortDate(ms) {
        if (!ms) return "";
        const d = new Date(ms);
        if (Number.isNaN(d.getTime())) return "";
        return d.toLocaleDateString(undefined, { year: "numeric", month: "short", day: "numeric" });
      }

      function parseDateMs(raw) {
        if (!raw) return 0;
        const normalized = /^\d{4}-\d{2}-\d{2}$/.test(raw.trim()) ? `${raw.trim()}T12:00:00Z` : raw.trim();
        const ms = Date.parse(normalized);
        return Number.isNaN(ms) ? 0 : ms;
      }

      // Hide broken cover thumbnails cleanly
      grid.querySelectorAll(".article-thumb img").forEach((img) => {
        const wrap = img.closest(".article-thumb");
        const removeThumb = () => { if (wrap) wrap.remove(); };
        img.addEventListener("error", removeThumb);
        if (img.complete && img.naturalWidth === 0) removeThumb();
      });

      // Read all article cards directly from DOM so adding a card requires zero JS edits
      const items = Array.from(grid.querySelectorAll(":scope > .article-card")).map((node) => {
        const titleEl = node.querySelector(".card-title");
        const descEl = node.querySelector(".desc");
        const timeEl = node.querySelector("time");
        const tagEls = Array.from(node.querySelectorAll(".badge-tag"));
        const title = titleEl ? titleEl.textContent.trim() : "";
        const desc = descEl ? descEl.textContent.trim() : "";
        const dateMs = timeEl ? parseDateMs(timeEl.getAttribute("datetime") || timeEl.textContent) : 0;
        const tags = tagEls
          .map((el) => el.textContent.trim().replace(/^#/, "").toLowerCase())
          .filter(Boolean);

        return {
          node,
          title,
          dateMs,
          tags,
          searchText: [title, desc, timeEl ? timeEl.textContent.trim() : "", tags.map((t) => `#${t} ${t}`).join(" ")]
            .join(" ")
            .toLowerCase()
        };
      });

      // Populate topic filter and stats row
      const uniqueTags = Array.from(new Set(items.flatMap((i) => i.tags))).sort((a, b) =>
        a.localeCompare(b, undefined, { sensitivity: "base" })
      );

      for (const tag of uniqueTags) {
        const opt = document.createElement("option");
        opt.value = tag;
        opt.textContent = `#${tag}`;
        tagSelect.appendChild(opt);
      }

      function makePill(strongText, beforeText, afterText) {
        const pill = document.createElement("span");
        pill.className = "stat-pill";
        if (beforeText) pill.appendChild(document.createTextNode(beforeText));
        const strong = document.createElement("strong");
        strong.textContent = strongText;
        pill.appendChild(strong);
        if (afterText) pill.appendChild(document.createTextNode(afterText));
        return pill;
      }

      const latestMs = items.reduce((max, i) => (i.dateMs > max ? i.dateMs : max), 0);
      statsRow.textContent = "";
      statsRow.appendChild(makePill(String(items.length), "", ` ${items.length === 1 ? "article" : "articles"}`));
      if (uniqueTags.length > 0) {
        statsRow.appendChild(makePill(String(uniqueTags.length), "", ` ${uniqueTags.length === 1 ? "topic" : "topics"}`));
      }
      if (latestMs > 0) {
        statsRow.appendChild(makePill(formatShortDate(latestMs), "Latest ", ""));
      }

      function applyFilters() {
        const rawQuery = searchInput.value.trim();
        const query = rawQuery.toLowerCase();
        const activeTag = tagSelect.value;
        const sortBy = sortSelect.value;

        const sorted = items.slice().sort((a, b) => {
          if (sortBy === "title") return a.title.localeCompare(b.title, undefined, { sensitivity: "base" });
          if (sortBy === "title-desc") return b.title.localeCompare(a.title, undefined, { sensitivity: "base" });
          if (sortBy === "oldest") {
            if (a.dateMs !== b.dateMs) return a.dateMs - b.dateMs;
            return a.title.localeCompare(b.title, undefined, { sensitivity: "base" });
          }
          if (b.dateMs !== a.dateMs) return b.dateMs - a.dateMs;
          return a.title.localeCompare(b.title, undefined, { sensitivity: "base" });
        });

        let visibleCount = 0;
        const frag = document.createDocumentFragment();
        for (const item of sorted) {
          const matchesQuery = !query || item.searchText.includes(query);
          const matchesTag = !activeTag || item.tags.includes(activeTag);
          const show = matchesQuery && matchesTag;
          item.node.hidden = !show;
          if (show) visibleCount++;
          frag.appendChild(item.node);
        }
        grid.appendChild(frag);

        const noun = items.length === 1 ? "article" : "articles";
        statusEl.textContent = `Showing ${visibleCount} of ${items.length} ${noun}`;

        if (visibleCount === 0) {
          grid.hidden = true;
          if (items.length === 0) {
            noMatchesMsg.textContent = "No articles published yet.";
          } else if (rawQuery && activeTag) {
            noMatchesMsg.textContent = `Nothing matched "${rawQuery}" in #${activeTag}. Try clearing your filters.`;
          } else if (rawQuery) {
            noMatchesMsg.textContent = `Nothing matched "${rawQuery}". Try clearing the search box.`;
          } else {
            noMatchesMsg.textContent = `No articles tagged #${activeTag}.`;
          }
          noMatches.hidden = false;
        } else {
          noMatches.hidden = true;
          grid.hidden = false;
        }
      }

      searchInput.addEventListener("input", applyFilters);
      tagSelect.addEventListener("change", applyFilters);
      sortSelect.addEventListener("change", applyFilters);

      document.addEventListener("keydown", (e) => {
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

      applyFilters();
    })();

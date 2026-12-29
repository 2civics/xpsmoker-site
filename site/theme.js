(() => {
  "use strict";

  const THEME_KEY = "xpsmoker-theme";
  const root = document.documentElement;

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

  function setRootTheme(saved) {
    if (saved === "light" || saved === "dark") {
      root.setAttribute("data-theme", saved);
    } else {
      root.removeAttribute("data-theme");
    }
  }

  function syncThemeButton(btn, saved) {
    if (!btn) return;
    const effective = getEffectiveTheme(saved);
    btn.textContent = effective === "light" ? "Dark mode" : "Light mode";
    btn.setAttribute("aria-label", `Switch to ${effective === "light" ? "dark" : "light"} mode`);
  }

  function applyTheme(saved) {
    setRootTheme(saved);
    syncThemeButton(document.getElementById("theme-toggle"), saved);
  }

  // Apply saved theme immediately so pages do not flash the wrong mode when loaded in <head>.
  setRootTheme(getSavedTheme());

  function initThemeToggle() {
    const themeBtn = document.getElementById("theme-toggle");
    if (themeBtn) {
      syncThemeButton(themeBtn, getSavedTheme());
      if (!themeBtn.dataset.themeBound) {
        themeBtn.dataset.themeBound = "1";
        themeBtn.addEventListener("click", () => {
          const next = getEffectiveTheme(getSavedTheme()) === "light" ? "dark" : "light";
          saveTheme(next);
          applyTheme(next);
        });
      }
    }

    if (window.matchMedia) {
      const media = window.matchMedia("(prefers-color-scheme: light)");
      const onSchemeChange = () => {
        if (!getSavedTheme()) applyTheme("");
      };
      if (typeof media.addEventListener === "function") {
        media.addEventListener("change", onSchemeChange);
      } else if (typeof media.addListener === "function") {
        media.addListener(onSchemeChange);
      }
    }
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", initThemeToggle);
  } else {
    initThemeToggle();
  }
})();

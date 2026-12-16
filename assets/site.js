(function () {
  const root = document.documentElement;
  const saved = localStorage.getItem("lexell-theme");
  if (saved === "light" || saved === "dark") {
    root.setAttribute("data-theme", saved);
  } else {
    root.setAttribute("data-theme", "dark");
  }

  function updateThemeButtons() {
    const isLight = root.getAttribute("data-theme") === "light";
    document.querySelectorAll("[data-theme-toggle]").forEach((btn) => {
      btn.textContent = isLight ? "Dark" : "Light";
      btn.setAttribute("aria-label", isLight ? "Switch to dark theme" : "Switch to light theme");
    });
  }

  document.addEventListener("DOMContentLoaded", () => {
    updateThemeButtons();

    document.querySelectorAll("[data-theme-toggle]").forEach((btn) => {
      btn.addEventListener("click", () => {
        const next = root.getAttribute("data-theme") === "light" ? "dark" : "light";
        root.setAttribute("data-theme", next);
        localStorage.setItem("lexell-theme", next);
        updateThemeButtons();
      });
    });

    // Interactive screenshot galleries
    document.querySelectorAll("[data-gallery]").forEach((gallery) => {
      const tabs = gallery.querySelectorAll(".gallery-tab");
      const panels = gallery.querySelectorAll(".gallery-panel");
      tabs.forEach((tab) => {
        tab.addEventListener("click", () => {
          const target = tab.getAttribute("data-target");
          gallery.querySelectorAll("video").forEach((v) => v.pause());
          tabs.forEach((t) => t.classList.toggle("active", t === tab));
          panels.forEach((p) => {
            p.classList.toggle("active", p.getAttribute("data-panel") === target);
          });
        });
      });
    });

    // Copy buttons
    document.querySelectorAll("[data-copy]").forEach((btn) => {
      btn.addEventListener("click", async () => {
        const pre = btn.closest(".code-wrap")?.querySelector("pre");
        if (!pre) return;
        try {
          await navigator.clipboard.writeText(pre.textContent.trim());
          const orig = btn.textContent;
          btn.textContent = "Copied";
          setTimeout(() => { btn.textContent = orig; }, 1400);
        } catch {
          btn.textContent = "Copy failed";
        }
      });
    });
  });
})();

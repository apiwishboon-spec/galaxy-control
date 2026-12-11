// Galaxy Control download site — progressive enhancement only.

(() => {
  const REPO = "apiwishboon-spec/galaxy-control";
  const reduceMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches;

  // Sticky navigation background
  const nav = document.querySelector(".nav");
  const onScroll = () => nav?.classList.toggle("scrolled", window.scrollY > 8);
  onScroll();
  window.addEventListener("scroll", onScroll, { passive: true });

  // Mobile menu
  const toggle = document.querySelector(".nav-toggle");
  const links = document.getElementById("nav-links");
  const closeMenu = () => {
    toggle?.setAttribute("aria-expanded", "false");
    links?.classList.remove("open");
    document.body.classList.remove("menu-open");
  };
  toggle?.addEventListener("click", () => {
    const open = toggle.getAttribute("aria-expanded") !== "true";
    toggle.setAttribute("aria-expanded", String(open));
    links?.classList.toggle("open", open);
    document.body.classList.toggle("menu-open", open);
  });
  links?.querySelectorAll("a").forEach((a) => a.addEventListener("click", closeMenu));
  window.addEventListener("keydown", (e) => {
    if (e.key === "Escape") closeMenu();
  });

  // Reveal on scroll
  const reveals = [...document.querySelectorAll(".reveal")];
  if (reduceMotion || !("IntersectionObserver" in window)) {
    reveals.forEach((el) => el.classList.add("visible"));
  } else {
    const io = new IntersectionObserver(
      (entries) => {
        entries.forEach((entry) => {
          if (!entry.isIntersecting) return;
          const delay = entry.target.getAttribute("data-delay");
          if (delay) entry.target.style.setProperty("--delay", `${delay}ms`);
          entry.target.classList.add("visible");
          io.unobserve(entry.target);
        });
      },
      { rootMargin: "0px 0px -8% 0px", threshold: 0.08 }
    );
    reveals.forEach((el) => io.observe(el));
  }

  // Copy buttons
  document.querySelectorAll("[data-copy]").forEach((button) => {
    button.addEventListener("click", async () => {
      const value = button.getAttribute("data-copy") || "";
      const original = button.textContent;
      try {
        await navigator.clipboard.writeText(value);
        button.textContent = "Copied";
      } catch {
        button.textContent = "Copy failed";
      }
      window.setTimeout(() => {
        button.textContent = original;
      }, 1600);
    });
  });

  // Subtle pointer glow on feature cards
  if (!reduceMotion && window.matchMedia("(pointer: fine)").matches) {
    document.querySelectorAll(".feature-card").forEach((card) => {
      card.addEventListener("pointermove", (event) => {
        const rect = card.getBoundingClientRect();
        card.style.setProperty("--mx", `${event.clientX - rect.left}px`);
        card.style.setProperty("--my", `${event.clientY - rect.top}px`);
      });
    });
  }

  // Current year
  document.querySelectorAll("[data-year]").forEach((el) => {
    el.textContent = String(new Date().getFullYear());
  });

  // Latest GitHub release: keeps download links and version labels current.
  const applyRelease = (release) => {
    if (!release) return;
    const version = String(release.tag_name || "").replace(/^v/i, "");
    if (version) {
      document.querySelectorAll("[data-release-version]").forEach((el) => {
        el.textContent = version;
      });
    }
    const assets = Array.isArray(release.assets) ? release.assets : [];
    const pkg = assets.find((a) => /\.pkg$/i.test(a.name));
    const dmg = assets.find((a) => /\.dmg$/i.test(a.name));
    const zip = assets.find((a) => /\.zip$/i.test(a.name));
    if (pkg?.browser_download_url) {
      document.querySelectorAll("[data-pkg-link]").forEach((el) => {
        el.setAttribute("href", pkg.browser_download_url);
      });
    }
    if (dmg?.browser_download_url) {
      document.querySelectorAll("[data-dmg-link]").forEach((el) => {
        el.setAttribute("href", dmg.browser_download_url);
      });
    }
    if (zip?.browser_download_url) {
      document.querySelectorAll("[data-zip-link]").forEach((el) => {
        el.setAttribute("href", zip.browser_download_url);
      });
    }
  };

  fetch(`https://api.github.com/repos/${REPO}/releases/latest`, {
    headers: { Accept: "application/vnd.github+json" },
  })
    .then((response) => (response.ok ? response.json() : null))
    .then(applyRelease)
    .catch(() => {
      /* Static release links remain usable. */
    });
})();

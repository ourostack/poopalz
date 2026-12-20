// poopalz.com: the wheel, the beta box and the pal invite page. No trackers, no dependencies.
(() => {
  const reduced = matchMedia("(prefers-reduced-motion: reduce)").matches;

  // ---- The poo wheel (the 13 types from 2016) ----------------------------
  const TYPES = [
    ["🚨", "warning", "Clear the hallway."],
    ["💨", "gassy", "All bark, no bite."],
    ["👶", "baby", "Small but mighty."],
    ["👌", "perfect", "Textbook. Frame it."],
    ["💦", "watery", "Drink some water, pal."],
    ["☕️", "coffee", "Right on schedule."],
    ["🍕", "pizza", "Worth it."],
    ["🍺", "beer", "Last night says hi."],
    ["😷", "stanky", "Light a match."],
    ["🐘", "giant", "Check the plumbing."],
    ["🔥", "spicy", "Hot, hot, hot."],
    ["💥", "explosive", "Brace yourself."],
    ["💩", "good'ol", "A classic."],
  ];
  const FILLS = ["#7A4726", "#A0602E", "#E0A15A", "#C9874A", "#8E5530"];

  const wheel = document.querySelector("[data-wheel]");
  if (wheel) {
    const ns = "http://www.w3.org/2000/svg";
    const svg = document.createElementNS(ns, "svg");
    svg.setAttribute("viewBox", "-160 -160 320 320");
    svg.setAttribute("aria-hidden", "true");
    const disc = document.createElementNS(ns, "g");
    disc.setAttribute("class", "disc");
    const n = TYPES.length, step = 360 / n;
    const pt = (deg, rad) => [Math.sin((deg * Math.PI) / 180) * rad, -Math.cos((deg * Math.PI) / 180) * rad];
    TYPES.forEach(([emoji], i) => {
      const a0 = i * step - step / 2, a1 = a0 + step;
      const [x0, y0] = pt(a0, 150), [x1, y1] = pt(a1, 150);
      const path = document.createElementNS(ns, "path");
      path.setAttribute("d", `M0 0 L${x0} ${y0} A150 150 0 0 1 ${x1} ${y1} Z`);
      path.setAttribute("fill", FILLS[i % FILLS.length]);
      path.setAttribute("stroke", "#3A2216");
      path.setAttribute("stroke-width", "3");
      disc.appendChild(path);
      const [tx, ty] = pt(i * step, 112);
      const t = document.createElementNS(ns, "text");
      t.setAttribute("x", tx); t.setAttribute("y", ty);
      t.setAttribute("text-anchor", "middle"); t.setAttribute("dominant-baseline", "central");
      t.setAttribute("font-size", "30");
      t.setAttribute("class", "emoji");
      t.setAttribute("transform", `rotate(${i * step} ${tx} ${ty})`);
      t.textContent = emoji;
      disc.appendChild(t);
    });
    const rim = document.createElementNS(ns, "circle");
    rim.setAttribute("r", "150"); rim.setAttribute("fill", "none"); rim.setAttribute("stroke", "#3A2216"); rim.setAttribute("stroke-width", "6");
    svg.append(disc, rim);
    wheel.prepend(svg);

    const out = document.querySelector("[data-wheel-result]");
    const btn = wheel.querySelector("button");
    let turn = 0;
    btn.addEventListener("click", () => {
      const pick = Math.floor(Math.random() * n);
      // Land segment `pick` under the pointer at the top, after a few whole turns.
      const target = 360 - pick * step;
      turn += 360 * (reduced ? 1 : 4) + ((target - (turn % 360)) + 360) % 360;
      disc.style.transform = `rotate(${turn}deg)`;
      btn.disabled = true;
      const [emoji, tag, line] = TYPES[pick];
      setTimeout(() => {
        out.innerHTML = "";
        const s = document.createElement("strong");
        s.innerHTML = `<span class="emoji"></span> #${tag}`;
        s.firstChild.textContent = emoji;
        out.append(s, document.createTextNode(line + " Now pick who to tell."));
        btn.disabled = false;
        btn.textContent = "Again";
      }, reduced ? 50 : 2600);
    });
  }

  // ---- The beta box --------------------------------------------------------
  const ART = { sending: "/img/PalWave.svg", invited: "/img/PalCheer.svg", already: "/img/PalsHighFive.svg", not_open: "/img/PalSleepy.svg", apple_down: "/img/PalSleepy.svg", rate_limited: "/img/PalSleepy.svg" };
  let config = null;
  const getConfig = () => (config ||= fetch("/api/config").then((r) => r.json()).catch(() => ({})));

  document.querySelectorAll("[data-beta]").forEach(async (box) => {
    const form = box.querySelector("form");
    const input = form.querySelector("input[type=email]");
    const status = box.querySelector("[data-status]");
    const done = box.querySelector("[data-done]");
    const art = box.querySelector(".beta-art img");
    const button = form.querySelector("button[type=submit]");
    const label = button.textContent;
    const restArt = art?.getAttribute("src");

    getConfig().then((c) => {
      if (c.publicTestflightUrl) {
        box.querySelectorAll("[data-instant]").forEach((row) => {
          row.querySelector("a").href = c.publicTestflightUrl;
          row.hidden = false;
        });
      }
      if (c.turnstileSiteKey && !document.querySelector("script[data-turnstile]")) {
        const holder = document.createElement("div");
        holder.className = "cf-turnstile";
        holder.dataset.sitekey = c.turnstileSiteKey;
        holder.dataset.theme = "light";
        form.querySelector(".field").after(holder);
        const s = document.createElement("script");
        s.src = "https://challenges.cloudflare.com/turnstile/v0/api.js";
        s.async = true; s.defer = true; s.dataset.turnstile = "";
        document.head.append(s);
      }
    });

    const say = (msg, bad = false) => { status.textContent = msg; status.classList.toggle("bad", bad); };
    const setArt = (key) => { if (art) art.src = ART[key] || restArt; };

    form.addEventListener("submit", async (e) => {
      e.preventDefault();
      input.setAttribute("aria-invalid", "false");
      if (!input.checkValidity() || !input.value.trim()) {
        input.setAttribute("aria-invalid", "true");
        say("That email doesn't look right. Check it and try again.", true);
        input.focus();
        return;
      }
      box.classList.add("is-sending");
      button.disabled = true;
      button.textContent = "Sending…";
      setArt("sending");
      say("Asking TestFlight for your invite…");
      let data;
      try {
        const res = await fetch("/api/beta", { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(Object.fromEntries(new FormData(form))) });
        data = await res.json();
      } catch {
        data = { status: "apple_down", message: "Couldn't reach Poopalz. Check your connection and try again." };
      }
      box.classList.remove("is-sending");
      button.disabled = false;
      button.textContent = label;
      setArt(data.status);
      if (data.status === "invited" || data.status === "already") {
        box.classList.add("is-done");
        done.querySelector("[data-done-title]").textContent = data.status === "invited" ? "Check your email from TestFlight 🎉" : "You're already in 🙌";
        done.querySelector("[data-done-body]").textContent = data.message;
        say("");
        done.querySelector("[data-done-title]").focus();
        return;
      }
      if (data.status === "bad_email") { input.setAttribute("aria-invalid", "true"); input.focus(); }
      say(data.message || "Something went wrong. Try again.", true);
      if (window.turnstile) window.turnstile.reset();
    });

    box.querySelector("[data-again]")?.addEventListener("click", () => {
      box.classList.remove("is-done");
      setArt();
      form.reset();
      input.focus();
    });
  });

  // ---- Pal invite page -----------------------------------------------------
  const codeEl = document.querySelector("[data-invite-code]");
  if (codeEl) {
    const m = location.pathname.match(/^\/p\/([A-Za-z0-9_-]{1,64})\/?$/);
    const code = m ? m[1] : null;
    if (code) {
      codeEl.textContent = code;
      document.querySelector("[data-has-code]").hidden = false;
      document.querySelector("[data-copy]")?.addEventListener("click", async (e) => {
        try { await navigator.clipboard.writeText(location.href); e.target.textContent = "Copied"; } catch { e.target.textContent = "Couldn't copy"; }
      });
    } else {
      document.querySelector("[data-no-code]").hidden = false;
    }
  }

  // Tap the hero pals to high-five again.
  const hf = document.querySelector(".highfive");
  hf?.addEventListener("click", () => { hf.classList.remove("again"); void hf.getBoundingClientRect(); hf.classList.add("again"); });
})();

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
  // Ari's wheel colours (brand/original/palette.json "wheel", in PooType order).
  const FILLS = ["#9c9a1e", "#8f9d24", "#83a02d", "#77a23a", "#6aa547", "#5ea856", "#57a65f", "#569a5b", "#5b884f", "#607644", "#656538", "#6a542c", "#704221"];

  // The wheel is a dial: turn it (drag or flick) or tap a kind, and the one you chose snaps under the pointer.
  // Then the centre button sends it. Nothing here is random.
  const wheel = document.querySelector("[data-wheel]");
  if (wheel) {
    const ns = "http://www.w3.org/2000/svg";
    const svg = document.createElementNS(ns, "svg");
    svg.setAttribute("viewBox", "-160 -160 320 320");
    const disc = document.createElementNS(ns, "g");
    disc.setAttribute("class", "disc");
    const n = TYPES.length, step = 360 / n;
    const pt = (deg, rad) => [Math.sin((deg * Math.PI) / 180) * rad, -Math.cos((deg * Math.PI) / 180) * rad];
    // His ring, in the proportions of his 2019 "welcome back" artboard: 150 out, 85 in, teal centre inside.
    const R = 150, r = 85.3, mid = (R + r) / 2;
    const f = (v) => +v.toFixed(2);
    TYPES.forEach(([emoji], i) => {
      const a0 = i * step - step / 2, a1 = a0 + step;
      const [x0, y0] = pt(a0, R), [x1, y1] = pt(a1, R), [x2, y2] = pt(a1, r), [x3, y3] = pt(a0, r);
      const path = document.createElementNS(ns, "path");
      path.setAttribute("d", `M${f(x0)} ${f(y0)} A${R} ${R} 0 0 1 ${f(x1)} ${f(y1)} L${f(x2)} ${f(y2)} A${r} ${r} 0 0 0 ${f(x3)} ${f(y3)} Z`);
      path.setAttribute("stroke-linejoin", "round");
      path.setAttribute("fill", FILLS[i]);
      path.setAttribute("stroke", "#fcf5eb");
      path.setAttribute("stroke-width", "2.5");
      path.dataset.index = i;
      disc.appendChild(path);
      const [tx, ty] = pt(i * step, mid).map(f);
      const t = document.createElementNS(ns, "text");
      t.setAttribute("x", tx); t.setAttribute("y", ty);
      t.setAttribute("text-anchor", "middle"); t.setAttribute("dominant-baseline", "central");
      t.setAttribute("font-size", "27");
      t.setAttribute("class", "emoji");
      t.setAttribute("transform", `rotate(${i * step} ${tx} ${ty})`);
      t.dataset.index = i;
      t.textContent = emoji;
      disc.appendChild(t);
    });
    // No rim and no separate pointer: his teal centre's tip (the centre link's ::before) points at the pick.
    svg.append(disc);
    wheel.prepend(svg);

    const out = document.querySelector("[data-wheel-result]");
    const tag = wheel.querySelector("[data-wheel-tag]");
    const pickEmoji = wheel.querySelector("[data-wheel-emoji]");
    const send = wheel.querySelector(".send");
    // Feel: each kind that passes the tip flicks it like a ratchet (and buzzes where the browser can vibrate);
    // landing gives the centre a small bounce. Restarting a CSS animation needs a reflow between class changes.
    const replay = (el, cls) => { el.classList.remove(cls); void el.offsetWidth; el.classList.add(cls); };
    const buzz = (ms) => { if (!reduced && navigator.vibrate) navigator.vibrate(ms); };
    let live = false; // no ticks for the first draw
    // rot is the disc's rotation in degrees; segment i sits under the pointer when rot = -i * step.
    let rot = 0, anim = 0;
    // Rotate with the SVG transform attribute: it turns about the viewBox origin, the wheel's exact centre.
    const draw = () => disc.setAttribute("transform", `rotate(${rot})`);
    const indexAt = (r) => ((Math.round(-r / step) % n) + n) % n;
    let shown = -1;
    const show = () => {
      const i = indexAt(rot);
      if (i === shown) return;
      shown = i;
      const [emoji, name, line] = TYPES[i];
      tag.textContent = `#${name}`;
      if (pickEmoji) pickEmoji.textContent = emoji;
      if (live) { replay(send, "tick"); buzz(4); }
      wheel.setAttribute("aria-valuenow", i + 1);
      wheel.setAttribute("aria-valuetext", `${emoji} ${name}`);
      out.innerHTML = "";
      const s = document.createElement("strong");
      s.innerHTML = `<span class="emoji"></span> #${name}`;
      s.firstChild.textContent = emoji;
      out.append(s, document.createTextNode(line));
    };
    const settle = (target) => {
      cancelAnimationFrame(anim);
      // Longer throws take a little longer to come to rest.
      const from = rot, d = target - from, t0 = performance.now(), dur = reduced ? 1 : 420 + Math.min(500, Math.abs(d) * 1.6);
      const ease = (x) => 1 + 2.2 * Math.pow(x - 1, 3) + 1.2 * Math.pow(x - 1, 2); // a little overshoot
      // Time from performance.now(), not rAF's frame timestamp: that can be a little older than t0, which would
      // start the snap with a small backwards jump.
      const tick = () => {
        const x = Math.min(1, Math.max(0, (performance.now() - t0) / dur));
        rot = from + d * ease(x);
        draw(); show();
        if (x < 1) anim = requestAnimationFrame(tick);
        else { rot = target; draw(); show(); replay(send, "landed"); buzz(10); }
      };
      anim = requestAnimationFrame(tick);
    };
    const snapTo = (i, near = rot) => {
      // The rotation nearest `near` that puts segment i under the pointer. A flick passes where it was thrown to:
      // measured from where the wheel is now, a long throw would wrap round and snap back the other way.
      let target = -i * step;
      target += 360 * Math.round((near - target) / 360);
      settle(target);
    };

    // Drag or flick to turn; a tap on a kind picks it.
    const centre = () => { const b = svg.getBoundingClientRect(); return [b.left + b.width / 2, b.top + b.height / 2]; };
    const angleOf = (e) => { const [cx, cy] = centre(); return (Math.atan2(e.clientX - cx, cy - e.clientY) * 180) / Math.PI; };
    let dragging = false, last = 0, moved = 0, vel = 0, lastT = 0, downTarget = null;
    svg.addEventListener("pointerdown", (e) => {
      cancelAnimationFrame(anim);
      dragging = true; moved = 0; vel = 0; last = angleOf(e); lastT = performance.now();
      downTarget = e.target.dataset?.index;
      svg.setPointerCapture(e.pointerId);
    });
    svg.addEventListener("pointermove", (e) => {
      if (!dragging) return;
      const a = angleOf(e);
      let d = a - last; if (d > 180) d -= 360; if (d < -180) d += 360;
      const now = performance.now();
      vel = d / Math.max(1, now - lastT); lastT = now; last = a;
      moved += Math.abs(d); rot += d; draw(); show();
    });
    const release = () => {
      if (!dragging) return;
      dragging = false;
      if (moved < 4 && downTarget !== undefined) { snapTo(Number(downTarget)); return; }
      // Carry a flick a little further, then snap to the nearest kind.
      if (performance.now() - lastT > 80) vel = 0; // held still before letting go: no fling
      const projected = rot + (reduced ? 0 : Math.max(-540, Math.min(540, vel * 220)));
      snapTo(indexAt(projected), projected);
    };
    svg.addEventListener("pointerup", release);
    svg.addEventListener("pointercancel", release);

    // Keyboard: the wheel is a slider.
    wheel.addEventListener("keydown", (e) => {
      const i = indexAt(rot);
      if (e.key === "ArrowRight" || e.key === "ArrowDown") { e.preventDefault(); snapTo((i + 1) % n); }
      if (e.key === "ArrowLeft" || e.key === "ArrowUp") { e.preventDefault(); snapTo((i + n - 1) % n); }
    });

    // Start on a classic.
    rot = -12 * step; draw(); show(); live = true;
  }

  // ---- The beta box --------------------------------------------------------
  // Rig poses (brand/rig), all in one 348x300 frame so the box never jumps between states.
  const ART = { sending: "/img/pose-send.svg", invited: "/img/pose-cheer.svg", already: "/img/pose-proud.svg", bad_email: "/img/pose-oh.svg", not_open: "/img/pose-sleepy.svg", apple_down: "/img/pose-oh.svg", rate_limited: "/img/pose-sleepy.svg" };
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
        done.querySelector("[data-done-title]").textContent = data.status === "invited" ? "Invite sent! 🎉" : "You're already in 🙌";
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
      const art = document.querySelector(".hero.invite .hero-art img");
      if (art) { art.src = "/img/pose-oh.svg"; art.width = 348; art.height = 300; art.parentElement.classList.add("solo"); }
    }
  }

  // Tap the hero pals to high-five again.
  const hf = document.querySelector(".highfive");
  hf?.addEventListener("click", () => { hf.classList.remove("again"); void hf.getBoundingClientRect(); hf.classList.add("again"); });
})();

// poopalz.com: the wheel, the beta box and the pal invite page. No trackers, no dependencies.
(() => {
  const reduced = matchMedia("(prefers-reduced-motion: reduce)").matches;

  // ---- The poo wheel (the app's 13 kinds, each with the first line it can send: test/wheel.test.js checks them) ----
  const TYPES = [
    ["💨", "gassy", "💨 Toot toot! {name} dropped a gassy one. Hold your breath, pals! 💩"],
    ["👶", "baby", "👶 Aww, {name} made a teeny baby poo. We're all so proud. 💩"],
    ["🧱", "brick", "🧱 {name} just laid a brick. Solid work. 💩"],
    ["👌", "perfect", "👌 Chef's kiss! {name} just landed the perfect poo. 💩"],
    ["💦", "watery", "💦 {name} had a watery one. Send thoughts and toilet paper. 🧻"],
    ["☕️", "coffee", "☕️ The coffee kicked in. {name} has taken the throne. 💩"],
    ["🍺", "beer", "🍺 Cheers! {name} broke the seal. 💩"],
    ["😷", "stanky", "Bada-Bing, Bada-Boom, {name} has cleared the room 😷💩"],
    ["🐘", "giant", "🐘 Call a plumber! {name} just dropped a whopper. 💩"],
    ["🌊", "splash", "🌊 Splash zone! {name} made a big one, and the water got its own back. 💩"],
    ["🔥", "spicy", "🔥 Ring of fire! {name} is paying for that hot sauce. 💩"],
    ["💥", "explosive", "💥 KABOOM! {name} had an explosive one. Stand back! 💩"],
    ["💩", "good'ol", "💩 {name} dropped a good ol' poo. A classic. 💩"],
  ];
  // The app's colour for each, in the same order (ShowFrame.swift; test/wheel.test.js checks them too).
  const FILLS = ["#889f2a", "#3c7ac1", "#96303c", "#4eac63", "#4e95b7", "#51554d", "#9c9b00", "#629d1c", "#6b8166", "#2f629c", "#aa1427", "#f89836", "#61afae"];

  // The wheel is a dial: turn it (drag or flick) or tap a kind, and the one you chose snaps under the pointer.
  // Then the centre button sends it. Nothing here is random.
  const wheel = document.querySelector("[data-wheel]");
  if (wheel) {
    const ns = "http://www.w3.org/2000/svg";
    const svg = document.createElementNS(ns, "svg");
    svg.setAttribute("viewBox", "-200 -200 400 400");
    const disc = document.createElementNS(ns, "g");
    disc.setAttribute("class", "disc");
    const n = TYPES.length, step = 360 / n;
    const pt = (deg, rad) => [Math.sin((deg * Math.PI) / 180) * rad, -Math.cos((deg * Math.PI) / 180) * rad];
    // The ring in the app's own measure (PooWheel.swift): 200 from the middle to the edge.
    const R = 188, r = R * 0.66, mid = (R + r) / 2;
    const f = (v) => +v.toFixed(2);
    const kinds = TYPES.map(([emoji], i) => {
      // The one it's on grows, and its emoji moves out from the middle (site.css, .kind.on).
      const kind = document.createElementNS(ns, "g");
      kind.setAttribute("class", "kind");
      const [ox, oy] = pt(i * step, 11).map(f);
      kind.style.setProperty("--out", `${ox}px ${oy}px`);
      const a0 = i * step - step / 2, a1 = a0 + step;
      const [x0, y0] = pt(a0, R), [x1, y1] = pt(a1, R), [x2, y2] = pt(a1, r), [x3, y3] = pt(a0, r);
      const path = document.createElementNS(ns, "path");
      path.setAttribute("d", `M${f(x0)} ${f(y0)} A${R} ${R} 0 0 1 ${f(x1)} ${f(y1)} L${f(x2)} ${f(y2)} A${r} ${r} 0 0 0 ${f(x3)} ${f(y3)} Z`);
      path.setAttribute("stroke-linejoin", "round");
      path.setAttribute("fill", FILLS[i]);
      path.dataset.index = i;
      kind.appendChild(path);
      const [tx, ty] = pt(i * step, mid).map(f);
      const spot = document.createElementNS(ns, "g"), upright = document.createElementNS(ns, "g"), t = document.createElementNS(ns, "text");
      spot.setAttribute("transform", `translate(${tx} ${ty})`);
      t.setAttribute("text-anchor", "middle"); t.setAttribute("dominant-baseline", "central");
      t.setAttribute("font-size", "31");
      t.setAttribute("class", "emoji");
      t.dataset.index = i;
      t.textContent = emoji;
      upright.appendChild(t); spot.appendChild(upright); kind.appendChild(spot); disc.appendChild(kind);
      return { kind, upright };
    });
    // No rim and no separate pointer: the tip of the teal window points at the pick.
    svg.append(disc);
    const dial = wheel.querySelector("[data-wheel-dial]");
    dial.append(svg);

    const tag = wheel.querySelector("[data-wheel-tag]");
    const send = wheel.querySelector(".send");
    // Feel: each kind that passes the tip flicks it like a ratchet (and buzzes where the browser can vibrate);
    // landing gives the centre a small bounce. Restarting a CSS animation needs a reflow between class changes.
    const replay = (el, cls) => { el.classList.remove(cls); void el.offsetWidth; el.classList.add(cls); };
    const buzz = (ms) => { if (!reduced && navigator.vibrate) navigator.vibrate(ms); };
    let live = false; // no ticks for the first draw
    // rot is the disc's rotation in degrees; segment i sits under the pointer when rot = -i * step.
    let rot = 0, anim = 0;
    // Rotate with the SVG transform attribute: it turns about the viewBox origin, the wheel's exact centre.
    // Every emoji stays the right way up.
    const draw = () => {
      disc.setAttribute("transform", `rotate(${rot})`);
      for (const { upright } of kinds) upright.setAttribute("transform", `rotate(${-rot})`);
    };
    const indexAt = (r) => ((Math.round(-r / step) % n) + n) % n;
    let shown = -1;
    const show = () => {
      const i = indexAt(rot);
      if (i === shown) return;
      kinds[shown]?.kind.classList.remove("on");
      shown = i;
      // Last in the disc, so it's drawn over its neighbours. Moved before it grows, or the browser would skip the growing.
      const { kind } = kinds[i];
      disc.append(kind); kind.getBoundingClientRect(); kind.classList.add("on");
      const [emoji, name] = TYPES[i];
      tag.textContent = `#${name}`;
      if (live) { replay(send, "tick"); buzz(4); }
      dial.setAttribute("aria-valuenow", i + 1);
      dial.setAttribute("aria-valuetext", `${emoji} ${name}`);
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

    // Keyboard: the dial is a slider.
    dial.addEventListener("keydown", (e) => {
      const i = indexAt(rot);
      if (e.key === "ArrowRight" || e.key === "ArrowDown") { e.preventDefault(); snapTo((i + 1) % n); }
      if (e.key === "ArrowLeft" || e.key === "ArrowUp") { e.preventDefault(); snapTo((i + n - 1) % n); }
    });

    // Send, and it lands on the pal's phone above what's already there, as the real one would.
    const lock = document.querySelector("[data-lock]");
    let cheering = 0;
    send.addEventListener("click", () => {
      replay(send, "landed"); buzz(10);
      send.classList.add("cheers");
      clearTimeout(cheering);
      cheering = setTimeout(() => send.classList.remove("cheers"), 1600);
      const li = lock.firstElementChild.cloneNode(true);
      li.className = "new";
      li.querySelector("span").textContent = TYPES[indexAt(rot)][2].replace("{name}", "Ari");
      lock.prepend(li);
      while (lock.children.length > 3) lock.lastElementChild.remove();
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
    const input = form.querySelector(".field input");
    const status = box.querySelector("[data-status]");
    const done = box.querySelector("[data-done]");
    const art = box.querySelector(".beta-art img");
    const button = form.querySelector("button[type=submit]");
    const label = button.textContent;
    const restArt = art?.getAttribute("src");
    // An invite link can end in who it was sent to: #<phone or email, in base64url>. Browsers never send that part to a
    // server, so it stays here until they press the button. It leaves the address too, so passing the page on won't share it.
    // The reading is get-the-app's `takeContact`, which the Worker serves at /contact.js.
    const fromInvite = box.querySelector("[data-from-invite]");
    if (fromInvite && location.hash) {
      import("/contact.js").then(({ takeContact }) => {
        const contact = takeContact();
        // Someone who has already started typing keeps what they typed.
        if (!contact || input.value) return;
        input.value = contact;
        fromInvite.hidden = false;
        input.setAttribute("aria-describedby", `${fromInvite.id} ${status.id}`);
      }).catch(() => { /* The box still works, just not filled in. */ });
    }

    getConfig().then((c) => {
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

    /** The page's own words have printed apostrophes (shared/curly.mjs), so these do too. */
    const curly = (words) => words.replaceAll("'", "’");
    const say = (msg, bad = false) => { status.textContent = curly(msg); status.classList.toggle("bad", bad); };
    const setArt = (key) => { if (art) art.src = ART[key] || restArt; };

    form.addEventListener("submit", async (e) => {
      e.preventDefault();
      input.setAttribute("aria-invalid", "false");
      if (!input.checkValidity() || !input.value.trim()) {
        input.setAttribute("aria-invalid", "true");
        say("That doesn't look right. Check it and try again.", true);
        input.focus();
        return;
      }
      box.classList.add("is-sending");
      button.disabled = true;
      button.textContent = "Sending…";
      setArt("sending");
      say("Sending…");
      let data;
      try {
        const res = await fetch(form.action, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(Object.fromEntries(new FormData(form))) });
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
        done.querySelector("[data-done-title]").textContent = curly(data.title ?? (data.status === "invited" ? "Invite sent! 🎉" : "You're already in 🙌"));
        done.querySelector("[data-done-body]").textContent = curly(data.message ?? "");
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
      if (fromInvite) { fromInvite.hidden = true; input.setAttribute("aria-describedby", status.id); }
      input.focus();
    });
  });

  // Press the hero pals to high-five again.
  const hf = document.querySelector(".highfive");
  hf?.addEventListener("click", () => { hf.classList.remove("again"); void hf.getBoundingClientRect(); hf.classList.add("again"); });
})();

/* Halo demo: the Mac notch. A port of Sources/NotchPrayer (NotchRootView, CollapsedView,
   ExpandedView, SkyScene, Niyyah) at the app's own sizes, in points. */
'use strict';
(function () {
  const H = window.Halo, C = H.css, S = H.state;

  /* Geometry (NotchState) */
  const NW = 185, NH = 32, WING = 58, CHIN = 5, CLOSED_R = 9.5, OPEN_W = 432, OPEN_H = NH + 240;
  const CW = 720, CH = 360, MID = CW / 2;
  const HEADER = 42, SCENE = 108, SCENE_W = OPEN_W - 24;
  const OX = MID - OPEN_W / 2;                       // open content's left edge
  const SCENE_X = OX + 12, SCENE_Y = NH + 8 + HEADER + 4;
  const CARDS_Y = SCENE_Y + SCENE + 8;
  const TRACE_GAP = 1.5, CANDLE_GAP = 3.75;

  function notchPath(x, w, h, t, b) {
    b = Math.min(b, h - t, (w - 2 * t) / 2);
    const p = new Path2D(), r = x + w;
    p.moveTo(x, 0);
    p.quadraticCurveTo(x + t, 0, x + t, t);
    p.lineTo(x + t, h - b);
    p.quadraticCurveTo(x + t, h, x + t + b, h);
    p.lineTo(r - t - b, h);
    p.quadraticCurveTo(r - t, h, r - t, h - b);
    p.lineTo(r - t, t);
    p.quadraticCurveTo(r - t, 0, r, 0);
    p.closePath();
    return p;
  }
  function notchD(x, w, h, t, b) {
    b = Math.min(b, h - t, (w - 2 * t) / 2);
    const r = x + w, f = (n) => n.toFixed(2);
    return `M${f(x)} 0Q${f(x + t)} 0 ${f(x + t)} ${f(t)}L${f(x + t)} ${f(h - b)}Q${f(x + t)} ${f(h)} ${f(x + t + b)} ${f(h)}L${f(r - t - b)} ${f(h)}Q${f(r - t)} ${f(h)} ${f(r - t)} ${f(h - b)}L${f(r - t)} ${f(t)}Q${f(r - t)} 0 ${f(r)} 0Z`;
  }
  // NotchTrace: down one side, round the bottom, up the other; as points, for trimming.
  function tracePoints(x, y, w, h, r) {
    r = Math.min(r, h, w / 2);
    const pts = [[x, y], [x, y + h - r]];
    for (let i = 1; i <= 12; i++) { const u = i / 12; pts.push([(1 - u) * (1 - u) * x + 2 * (1 - u) * u * x + u * u * (x + r), (1 - u) * (1 - u) * (y + h - r) + 2 * (1 - u) * u * (y + h) + u * u * (y + h)]); }
    pts.push([x + w - r, y + h]);
    for (let i = 1; i <= 12; i++) { const u = i / 12; pts.push([(1 - u) * (1 - u) * (x + w - r) + 2 * (1 - u) * u * (x + w) + u * u * (x + w), (1 - u) * (1 - u) * (y + h) + 2 * (1 - u) * u * (y + h) + u * u * (y + h - r)]); }
    pts.push([x + w, y]);
    return pts;
  }
  function trimmed(pts, to) {
    const lens = [0];
    for (let i = 1; i < pts.length; i++) lens.push(lens[i - 1] + Math.hypot(pts[i][0] - pts[i - 1][0], pts[i][1] - pts[i - 1][1]));
    const goal = lens[lens.length - 1] * H.clamp(to), p = new Path2D();
    p.moveTo(...pts[0]);
    for (let i = 1; i < pts.length; i++) {
      if (lens[i] <= goal) { p.lineTo(...pts[i]); continue; }
      const u = (goal - lens[i - 1]) / Math.max(1e-6, lens[i] - lens[i - 1]);
      p.lineTo(pts[i - 1][0] + (pts[i][0] - pts[i - 1][0]) * u, pts[i - 1][1] + (pts[i][1] - pts[i - 1][1]) * u);
      break;
    }
    return p;
  }
  function capsule(ctx, x, y, w, h) {
    const r = Math.min(h, w) / 2;
    ctx.beginPath();
    if (ctx.roundRect) ctx.roundRect(x, y, w, h, r); else ctx.rect(x, y, w, h);
  }
  // A blurred fill that leaves the shape itself untouched (shadow-only, so Safari draws it too).
  function blurFill(ctx, path, color, blur, dy) {
    ctx.save();
    ctx.shadowColor = color; ctx.shadowBlur = blur * 2; ctx.shadowOffsetX = 4000; ctx.shadowOffsetY = dy;
    ctx.translate(-4000, 0); ctx.fillStyle = '#000'; ctx.fill(path);
    ctx.restore();
  }

  // GlowBar (CollapsedView.swift)
  function glowBar(ctx, x, cy, w, h, progress, color, o = {}) {
    const track = o.track ?? 0.12, drop = o.drop || 0, bloom = o.bloom || 0, pulse = o.pulse || 0;
    const fw = Math.max(h, w * progress), y = cy - h / 2;
    ctx.save();
    ctx.fillStyle = `rgba(255,255,255,${track})`; capsule(ctx, x, y, w, h); ctx.fill();
    const g = ctx.createLinearGradient(x, 0, x + fw, 0);
    g.addColorStop(0, C(color, 0.6)); g.addColorStop(1, C(color));
    ctx.fillStyle = g;
    if (bloom) { ctx.shadowColor = C(color, bloom); ctx.shadowBlur = 18; ctx.shadowOffsetY = drop * 2; capsule(ctx, x, y, fw, h); ctx.fill(); }
    ctx.shadowColor = C(color, 0.6); ctx.shadowBlur = (drop > 0 ? 3 : 4) * 2; ctx.shadowOffsetY = drop;
    capsule(ctx, x, y, fw, h); ctx.fill();
    if (pulse > 0.01) {
      ctx.globalAlpha = pulse; ctx.fillStyle = C(color); ctx.shadowOffsetY = 0;
      for (const [b, a] of [[8, 1], [24, 0.9], [44, 0.6]]) { ctx.shadowColor = C(color, a); ctx.shadowBlur = b; capsule(ctx, x, y, w, h); ctx.fill(); }
      ctx.globalAlpha = 1;
    }
    ctx.fillStyle = '#fff'; ctx.shadowColor = C(color, 0.9); ctx.shadowBlur = (drop > 0 ? 3 : 4) * 2; ctx.shadowOffsetY = drop;
    ctx.beginPath(); ctx.arc(x + fw - h + h, cy, h, 0, Math.PI * 2); ctx.fill();
    ctx.restore();
  }
  H.glowBar = glowBar;
  // CandleBar (Niyyah.swift): molten rim and core.
  function candleBar(ctx, x, cy, w, h, progress, o = {}) {
    const amber = H.hex(0xff8024), fw = Math.max(h, w * progress), y = cy - h / 2, drop = o.drop || 0;
    ctx.save();
    ctx.fillStyle = C(amber, 0.2); capsule(ctx, x, y, w, h); ctx.fill();
    ctx.shadowColor = C(amber, 0.9); ctx.shadowBlur = 5; ctx.shadowOffsetY = drop;
    ctx.fillStyle = H.LAVA_RIM; capsule(ctx, x, y, fw, h); ctx.fill();
    ctx.shadowBlur = 0; ctx.shadowOffsetY = 0;
    ctx.fillStyle = H.LAVA_CORE; capsule(ctx, x + h * 0.28, cy - h * 0.22, Math.max(0, fw - h * 0.56), h * 0.44); ctx.fill();
    if ((o.pulse || 0) > 0.01) { ctx.globalAlpha = o.pulse; ctx.fillStyle = C(amber); ctx.shadowColor = C(amber); ctx.shadowBlur = 24; capsule(ctx, x, y, w, h); ctx.fill(); }
    ctx.restore();
  }
  H.candleBar = candleBar;

  /* ---------- Niyyah (NiyyahModel) ---------- */
  const STEPS = [];
  for (let m = 15; m <= 60; m += 5) STEPS.push(m);
  for (let m = 75; m <= 180; m += 15) STEPS.push(m);
  for (let m = 210; m <= 480; m += 30) STEPS.push(m);
  H.NIYYAH_STEPS = STEPS;

  class Niyyah {
    constructor(onChange) {
      this.step = 0; this.text = ''; this.session = null; this.finished = null;
      this.level = 0; this.speed = 0; this.holding = false; this.holdBegins = true;
      this.blessing = false; this.finishing = false; this.flowing = false;
      this.pulse = new H.Tween(0); this.onChange = onChange || (() => {});
    }
    get minutes() { return STEPS[this.step]; }
    get reach() { return this.step / (STEPS.length - 1); }
    sun(now) { return this.finished ? 1 : this.session ? this.progressAt(now) : this.reach; }
    progressAt(now) { const s = this.session; return s ? H.clamp((now - s.start) / Math.max(1000, s.length)) : null; }
    get warmth() { return this.finished || (this.session && this.holdBegins) ? 1 : this.level; }
    heat() { const p = this.pulse.get(); return this.session || this.finished ? this.warmth * (0.16 + 0.6 * p) : 0.75 * this.level * this.level; }
    choose(f) {
      const n = H.clamp(Math.round(f * (STEPS.length - 1)), 0, STEPS.length - 1);
      if (n !== this.step) { this.step = n; H.feel.click(0.35); this.onChange(); }
    }
    swell() { this.pulse.set(1, 0.6); setTimeout(() => this.pulse.set(0, 1.8), 600); }
    press() {
      if (this.holding || this.blessing || this.finished || this.finishing) return;
      this.holding = true; this.holdBegins = !this.session; this.flowing = true; this.onChange();
    }
    release() { if (this.holding) { this.holding = false; this.onChange(); } }
    get holdTime() { return this.holdBegins ? 3 : 1.5; }
    get held() { return this.holdBegins ? this.level : 1 - this.level; }
    tick(dt, now) {
      if (this.session && now >= this.session.start + this.session.length && !this.finishing) this.finish();
      if (!this.flowing) return;
      if (this.holding) {
        this.speed = (this.holdBegins ? 1 : -1) / this.holdTime;
        this.level = H.clamp(this.level + this.speed * dt);
        if (this.holding && Math.random() < dt * 9) H.feel.click(0.15 + 0.4 * this.held, 900 + 1400 * this.held, 0.008);
        if (this.held >= 1) this.complete(now);
      } else {
        const rest = this.session && !this.finishing ? 1 : 0;
        const w = 6, gap = this.level - rest, push = (this.speed + w * gap) * dt, decay = Math.exp(-w * dt);
        this.speed = (this.speed - w * push) * decay;
        this.level = H.clamp(rest + (gap + push) * decay);
        if (Math.abs(this.level - rest) < 0.004 && Math.abs(this.speed) < 0.05) { this.level = rest; this.holdBegins = true; this.flowing = false; }
      }
    }
    complete(now) {
      this.holding = false; this.speed = 0;
      if (!this.holdBegins) { this.session = null; this.text = ''; this.step = 0; this.onChange(); return; }
      H.feel.thud(0.9);
      this.blessing = true;
      this.session = { start: now.getTime(), length: this.minutes * 60000, text: this.text.trim() };
      this.swell(); this.onChange();
      setTimeout(() => { this.blessing = false; this.onChange(); }, 1600);
    }
    finish() {
      const s = this.session;
      this.swell(); this.finishing = true; this.holding = false; this.holdBegins = true; this.flowing = true;
      setTimeout(() => { this.finished = s; this.session = null; this.finishing = false; this.onChange('finished'); }, 2400);
    }
    done() { this.finished = null; this.text = ''; this.step = 0; this.onChange('done'); }
    extend(now) {
      const f = this.finished; if (!f) return;
      this.finished = null;
      this.session = { start: f.start, length: now - f.start + 15 * 60000, text: f.text };
      this.flowing = true; this.onChange();
    }
  }
  H.Niyyah = Niyyah;

  // Molten (NiyyahFire.swift): the hold card fills with light.
  H.drawMolten = function (ctx, w, h, level, time) {
    const surface = (x) => {
      const u = x / Math.max(1, w), swell = Math.sin(Math.PI * H.clamp(level));
      const wave = 2.6 * Math.sin(u * 5.5 - time * 1.3) + 1.1 * Math.sin(u * 9 + time * 0.9 + 1);
      const lean = (0.5 - u) * 30 * swell * (1 - level);
      const edge = Math.min(x, w - x), cling = 4 * Math.exp(-edge / 7) * Math.min(1, level * 6);
      const depth = level * (h + 10), roll = wave * (0.25 + 0.75 * swell) * Math.min(1, level * 5);
      return h + 3 - (depth + roll + lean + cling);
    };
    const line = new Path2D(), body = new Path2D();
    for (let x = 0; x <= w + 4; x += 4) { const xx = Math.min(x, w), y = surface(xx); if (x === 0) { line.moveTo(xx, y); body.moveTo(xx, y); } else { line.lineTo(xx, y); body.lineTo(xx, y); } }
    body.lineTo(w, h + 4); body.lineTo(0, h + 4); body.closePath();
    const top = Math.max(-4, surface(w / 2));
    ctx.save();
    ctx.globalAlpha = 0.7; ctx.filter = 'blur(10px)'; ctx.fillStyle = '#FF8226'; ctx.fill(body);
    ctx.filter = 'none'; ctx.globalAlpha = 1;
    const g = ctx.createLinearGradient(0, top - 3, 0, Math.max(top + 20, h));
    g.addColorStop(0, '#FFB347'); g.addColorStop(0.3, '#FF9430'); g.addColorStop(0.66, '#FF7A1A'); g.addColorStop(1, '#F56A18');
    ctx.fillStyle = g; ctx.fill(body);
    ctx.clip(body);
    ctx.filter = 'blur(4px)'; ctx.strokeStyle = 'rgba(255,201,120,0.9)'; ctx.lineWidth = 6; ctx.stroke(line);
    ctx.filter = 'none'; ctx.strokeStyle = 'rgba(255,227,176,0.7)'; ctx.lineWidth = 1; ctx.stroke(line);
    ctx.restore();
  };

  // NiyyahArc: the intention's path, a sine from left to right.
  const arcPoint = (f, w, h) => { const hz = h * 0.64; return [16 + (w - 32) * f, hz - (hz - 12) * Math.sin(Math.PI * H.clamp(f))]; };
  const arcFraction = (x, w) => H.clamp((x - 16) / Math.max(1, w - 32));
  function arcPath(to, w, h) {
    const p = new Path2D(), n = Math.max(1, Math.round(90 * to));
    for (let i = 0; i <= n; i++) { const [x, y] = arcPoint((to * i) / n, w, h); i ? p.lineTo(x, y) : p.moveTo(x, y); }
    return p;
  }
  H.arcPoint = arcPoint; H.arcFraction = arcFraction; H.arcPath = arcPath;

  /* ---------- The notch ---------- */

  class Notch {
    constructor(root) {
      this.root = root; this.offset = 0; this.stay = false;
      this.closedStyle = 'detailed';
      this.glass = true;
      this.waterfront = false;
      this.hovering = false; this.pinned = false; this.previewing = false; this.arrival = null;
      this.open = new H.Tween(0);
      this.contentA = new H.Tween(0);
      this.closedA = new H.Tween(1);
      this.nMix = new H.Tween(0);
      this.candle = new H.Tween(0);
      this.pulse = new H.Tween(0);
      this.showNiyyah = false;
      this.niyyah = new Niyyah((why) => this.niyyahChanged(why));
      this.scrub = { time: null, spring: new H.Spring(0), grabbed: false, pinned: null, snapped: null, active: false, lastHalf: null, lastAbove: null };
      this.layers = null;
      this.build();
      this.lastFrame = performance.now();
      this.lastNow = this.now();
      H.on(() => this.placeChanged());
      this.placeChanged();
      if ('IntersectionObserver' in window) new IntersectionObserver((es) => { this.visible = es[0].isIntersecting; }, { rootMargin: '80px' }).observe(root);
      requestAnimationFrame((t) => this.frame(t));
    }

    build() {
      const r = this.root;
      r.innerHTML = `
        <div class="n-glass" aria-hidden="true"><div class="n-tint"></div></div>
        <canvas class="n-canvas" aria-hidden="true"></canvas>
        <div class="n-open">
          <div class="n-head">
            <button class="n-loc" type="button" aria-label="Change location">${H.icon('location.fill')}<span class="n-place"></span>${H.icon('chevron.down', 'chev')}</button>
            <div class="n-toggle" role="tablist"><button type="button" role="tab" data-side="prayer" class="on">Prayer</button><button type="button" role="tab" data-side="niyyah">Niyyah</button></div>
          </div>
          <div class="n-prayer">
            <div class="n-hero"><span class="n-sym"></span><span class="n-title"></span><span class="n-trail"></span></div>
            <div class="n-scene" aria-label="The sun's path today. Hover the line to move through the day."></div>
            <div class="n-cards"></div>
          </div>
          <div class="n-niyyah" hidden>
            <div class="nn-setup">
              <label class="nn-field"><span class="sr">Intention</span><input type="text" maxlength="60" placeholder="What is this time for?" autocomplete="off"></label>
              <div class="nn-len"><b></b><small></small></div>
            </div>
            <div class="nn-run" hidden><span class="nn-text"></span><span class="nn-left"></span></div>
            <div class="n-scene nn-scene" aria-label="Drag the sun to set how long"></div>
            <div class="nn-hold" role="button" tabindex="0"><canvas></canvas><div class="nn-label"><b></b><small></small></div></div>
            <div class="nn-end" hidden><button type="button" class="nn-done">Done</button><button type="button" class="nn-more">+15 min</button></div>
          </div>
        </div>
        <div class="n-closed"><span class="w-left"></span><span class="w-right"></span></div>
        <div class="n-hit" tabindex="0" role="button" aria-label="Halo. Hover or press Enter to open."></div>`;
      const q = (s) => r.querySelector(s);
      this.el = {
        glass: q('.n-glass'), tint: q('.n-tint'), canvas: new H.Canvas(q('.n-canvas')), open: q('.n-open'), closed: q('.n-closed'),
        hit: q('.n-hit'), place: q('.n-place'), loc: q('.n-loc'), toggle: q('.n-toggle'),
        prayer: q('.n-prayer'), sym: q('.n-sym'), title: q('.n-title'), trail: q('.n-trail'), scene: q('.n-prayer .n-scene'), cards: q('.n-cards'),
        niy: q('.n-niyyah'), setup: q('.nn-setup'), input: q('.nn-field input'), len: q('.nn-len b'), until: q('.nn-len small'),
        run: q('.nn-run'), runText: q('.nn-text'), runLeft: q('.nn-left'), nScene: q('.nn-scene'),
        hold: q('.nn-hold'), holdCanvas: new H.Canvas(q('.nn-hold canvas')), holdTitle: q('.nn-label b'), holdSub: q('.nn-label small'),
        end: q('.nn-end'), wl: q('.w-left'), wr: q('.w-right'),
      };
      this.bg = document.createElement('canvas');
      this.groundC = document.createElement('canvas');
      this.buildCards();
      this.wire();
    }

    buildCards() {
      const M = [['lastThird', 'Last ⅓', 'moon.stars.fill'], ...H.KINDS.map((k) => [k, H.TITLE[k], H.SYMBOL[k]])];
      this.el.cards.innerHTML = M.map(([m, t, s]) => `<div class="n-card" data-m="${m}">${H.icon(s)}<span class="c-name">${t}</span><b class="c-time">–</b></div>`).join('');
      this.cardEls = [...this.el.cards.children];
    }

    wire() {
      const e = this.el, root = this.root;
      // Hover opens; leaving closes. On touch, a tap opens and a tap outside closes.
      const local = (ev) => { const b = root.getBoundingClientRect(), k = b.width / CW; return [(ev.clientX - b.left) / k, (ev.clientY - b.top) / k]; };
      this.pointer = null;
      window.addEventListener('pointermove', (ev) => {
        if (ev.pointerType === 'touch') return;
        this.pointer = local(ev);
      }, { passive: true });
      document.documentElement.addEventListener('pointerleave', () => { this.pointer = null; });
      e.hit.addEventListener('click', () => { this.pinned = true; this.setHover(true); });
      e.hit.addEventListener('keydown', (ev) => { if (ev.key === 'Enter' || ev.key === ' ') { ev.preventDefault(); this.pinned = !this.expanded; this.setHover(this.pinned); } });
      document.addEventListener('pointerdown', (ev) => {
        if (!this.pinned) return;
        const [x, y] = local(ev);
        if (!this.stay && !this.inside(x, y) && !ev.target.closest('.menu')) { this.pinned = false; this.setHover(false); }
      });
      root.addEventListener('keydown', (ev) => { if (ev.key === 'Escape' && !this.stay) { this.pinned = false; this.setHover(false); e.hit.focus(); } });

      e.loc.addEventListener('click', () => H.menu && H.menu.openPlaces(e.loc));
      e.toggle.addEventListener('click', (ev) => {
        const b = ev.target.closest('button'); if (!b) return;
        const n = b.dataset.side === 'niyyah'; if (n === this.showNiyyah) return;
        H.feel.click(0.4); this.setSide(n);
      });

      // Scrubbing the sun: hover the arc on a Mac; on touch, drag along it.
      const scene = e.scene;
      scene.addEventListener('pointerdown', (ev) => {
        if (ev.pointerType !== 'touch') return;
        scene.setPointerCapture(ev.pointerId); this.touchScrub = true; this.pointer = local(ev);
      });
      scene.addEventListener('pointermove', (ev) => { if (this.touchScrub) this.pointer = local(ev); });
      const endTouch = () => { if (this.touchScrub) { this.touchScrub = false; this.pointer = null; } };
      scene.addEventListener('pointerup', endTouch); scene.addEventListener('pointercancel', endTouch);

      this.cardEls.forEach((c) => {
        c.addEventListener('pointerenter', () => { this.hoveredCard = c.dataset.m; this.scrub.pinned = c.dataset.m; });
        c.addEventListener('pointerleave', () => { if (this.hoveredCard === c.dataset.m) { this.hoveredCard = null; this.scrub.pinned = null; } });
        c.addEventListener('click', () => { this.scrub.pinned = this.scrub.pinned === c.dataset.m ? null : c.dataset.m; });
      });

      // Niyyah: type, drag the sun, hold the card.
      e.input.addEventListener('input', () => { this.niyyah.text = e.input.value.slice(0, 60); });
      e.input.addEventListener('focus', () => { this.typing = true; });
      e.input.addEventListener('blur', () => { this.typing = false; });
      e.input.addEventListener('keydown', (ev) => { if (ev.key === 'Enter') e.input.blur(); });
      const ns = e.nScene;
      const drag = (ev) => {
        const b = ns.getBoundingClientRect(), k = b.width / SCENE_W;
        this.niyyah.choose(arcFraction((ev.clientX - b.left) / k, SCENE_W));
      };
      ns.addEventListener('pointerdown', (ev) => {
        if (this.niyyah.session || this.niyyah.finished || this.niyyah.holding) return;
        ns.setPointerCapture(ev.pointerId); this.dragging = true; e.input.blur(); H.feel.click(0.5); drag(ev);
      });
      ns.addEventListener('pointermove', (ev) => { if (this.dragging) drag(ev); });
      ns.addEventListener('pointerup', () => { this.dragging = false; });
      ns.addEventListener('pointercancel', () => { this.dragging = false; });
      const hold = e.hold;
      hold.addEventListener('pointerdown', (ev) => { ev.preventDefault(); hold.setPointerCapture(ev.pointerId); H.feel.ctx(); this.niyyah.press(); });
      const up = () => this.niyyah.release();
      hold.addEventListener('pointerup', up); hold.addEventListener('pointercancel', up); hold.addEventListener('lostpointercapture', up);
      hold.addEventListener('keydown', (ev) => { if ((ev.key === ' ' || ev.key === 'Enter') && !ev.repeat) { ev.preventDefault(); this.niyyah.press(); } });
      hold.addEventListener('keyup', (ev) => { if (ev.key === ' ' || ev.key === 'Enter') this.niyyah.release(); });
      hold.addEventListener('contextmenu', (ev) => ev.preventDefault());
      e.end.querySelector('.nn-done').addEventListener('click', () => { H.feel.click(0.4); this.niyyah.done(); });
      e.end.querySelector('.nn-more').addEventListener('click', () => { H.feel.click(0.4); this.niyyah.extend(this.now()); });
    }

    niyyahHeld() { const n = this.niyyah; return this.showNiyyah && (this.typing || n.holding || !!n.finished || n.blessing); }
    now() { return new Date(H.now().getTime() + this.offset); }
    get expanded() { return this.hovering || this.pinned || !!this.arrival || this.previewing || this.niyyahHeld(); }

    // Hover opens from the hardware notch itself (plus 1 pt below), after a 180 ms dwell. Open,
    // the whole panel plus 12 pt keeps it open; off it for 300 ms, it closes.
    inHot(x, y) { return x >= MID - NW / 2 && x <= MID + NW / 2 && y >= -60 && y <= NH + 1; }
    inside(x, y) {
      const g = this.geometry(), half = (g.w + g.f * 2) / 2 + (this.expanded ? 12 : 0);
      return x >= MID - half && x <= MID + half && y >= -60 && y <= g.h + (this.expanded ? 12 : 1);
    }
    trackPointer(ts) {
      const p = this.pointer;
      if (!this.hovering) {
        if (p && this.inHot(p[0], p[1])) { this.hotSince = this.hotSince || ts; if (ts - this.hotSince >= 180) { this.hotSince = null; this.setHover(true); H.feel.click(0.2); } }
        else this.hotSince = null;
      } else if (!this.pinned) {
        if (p && this.inside(p[0], p[1])) this.offSince = null;
        else { this.offSince = this.offSince || ts; if (ts - this.offSince >= 300) { this.offSince = null; this.setHover(false); } }
      }
    }
    setHover(v) { this.hovering = v; this.sync(); }
    setSide(n) {
      this.showNiyyah = n;
      this.arrival = null;
      this.el.toggle.querySelectorAll('button').forEach((b) => b.classList.toggle('on', (b.dataset.side === 'niyyah') === n));
      this.el.prayer.hidden = n; this.el.niy.hidden = !n;
      this.updateNiyyahUI();
    }
    niyyahChanged(why) {
      if (why === 'finished') { this.setSide(true); }
      if (why === 'done') { this.el.input.value = ''; this.setSide(false); }
      this.updateNiyyahUI();
    }

    sync() {
      const x = this.expanded;
      if (x === this._x) return;
      this._x = x;
      const now = performance.now();
      if (x) { this.open.set(1, 0.5, now); this.contentA.jump(1); this.closedA.set(0, 0.1, now); }
      else {
        this.open.set(0, 0.35, now); this.contentA.set(0, 0.2, now);
        clearTimeout(this._ct); this._ct = setTimeout(() => { if (!this.expanded) this.closedA.set(1, 0.35); }, 200);
        this.scrub.pinned = null;
        clearTimeout(this._side); this._side = setTimeout(() => { const n = this.niyyah; if (!this.expanded && this.showNiyyah && !n.session && !n.finished) this.setSide(false); }, 350);
      }
      this.root.classList.toggle('is-open', x);
      this.el.hit.setAttribute('aria-expanded', x);
    }

    placeChanged() {
      const id = H.skylineId();
      if (this.layersId !== id) {
        this.layersId = id;
        H.skyline(id).then((L) => { if (this.layersId === id) { this.fadeFrom = this.layers; this.layers = L; this.layerFade = new H.Tween(0); this.layerFade.set(1, 0.6); } });
      }
      this.el.place.textContent = S.place ? S.place.name : 'Locating…';
    }

    geometry() {
      const o = this.open.get(), bare = this.closedStyle !== 'detailed';
      const c = bare ? { w: NW, h: NH, f: 0, r: 12 } : { w: NW + WING * 2, h: NH + CHIN, f: 7, r: CLOSED_R };
      const lerp = (a, b) => a + (b - a) * o;
      return { o, bare, w: lerp(c.w, OPEN_W), h: lerp(c.h, OPEN_H), f: lerp(c.f, 14), r: lerp(c.r, 30) };
    }

    /* Arrival: the halo swells, then the notch opens for the prayer for nine seconds. */
    swell() { this.pulse.set(1, 0.6); setTimeout(() => this.pulse.set(0, 1.8), 600); return 2400; }
    announce(kind) {
      clearTimeout(this._aw);
      this._aw = setTimeout(() => {
        this.arrival = kind; this.sync();
        H.feel.thud(0.6);
        this._aw = setTimeout(() => { this.arrival = null; this.sync(); this.emitArrival && this.emitArrival(null); }, 9000);
        this.emitArrival && this.emitArrival(kind);
      }, this.swell());
    }

    watchTime(prev, now) {
      const d = H.today();
      for (const src of [d.times, d.tomorrow]) for (const k of H.PRAYERS) if (prev < src[k] && src[k] <= now) this.announce(k);
      if ((prev < d.times.sunrise && d.times.sunrise <= now) || (!H.window(d, prev).isWaiting && H.window(d, now).isWaiting)) this.swell();
    }

    updateScrub(dt, d, path, now) {
      const s = this.scrub, p = this.pointer;
      const expanded = this.expanded && !this.showNiyyah;
      const shown = s.time || now;
      let target = null, snap = null;
      if (expanded && p) {
        const lx = p[0] - SCENE_X, ly = p[1] - SCENE_Y;
        if (!s.grabbed) {
          const fx = H.clamp(lx / SCENE_W, 0.001, 0.999), onArc = Math.abs(path.pointF(fx)[1] - ly) <= 9;
          const [sx, sy] = path.point(shown), onSun = Math.hypot(lx - sx, ly - sy) <= 14;
          if ((onArc || onSun || this.touchScrub) && lx >= -4 && lx <= SCENE_W + 4 && ly >= -6 && ly <= SCENE + 6) { s.grabbed = true; s.pinned = null; H.feel.click(0.45); }
        } else if (!this.touchScrub && (lx < -10 || lx > SCENE_W + 10 || ly < -14 || ly > SCENE + 14)) s.grabbed = false;
      } else s.grabbed = false;
      if (!this.expanded) s.pinned = null;
      if (s.grabbed && p) {
        let f = H.clamp((p[0] - SCENE_X) / SCENE_W, 0.001, 0.999), best = 0.011;
        for (const m of ['lastThird', ...H.KINDS, 'midnight']) {
          const t = H.markerTime(d, m); if (!t) continue;
          const mf = H.fraction(t, path.noon);
          if (Math.abs(mf - f) < best) { best = Math.abs(mf - f); snap = m; f = mf; }
        }
        target = H.dateAt(f, path.noon);
      } else if (s.pinned) {
        const t = H.markerTime(d, s.pinned);
        if (t) { target = H.dateAt(H.fraction(t, path.noon), path.noon); snap = s.pinned; }
      }
      s.active = !!target;
      if (snap !== s.snapped) { s.snapped = snap; if (snap) H.feel.click(0.7, 1800); }
      const goal = target || now;
      if (!s.time) { s.spring.v = 0; s.spring.vel = 0; }
      // Glide in time relative to the goal so the day can wrap.
      const gap = (shown - goal) / 1000;
      s.spring.v = gap;
      const next = s.spring.step(0, Math.min(0.05, dt), s.grabbed ? (snap ? 0.04 : 0.06) : target ? 0.14 : 0.2);
      const nt = new Date(goal.getTime() + next * 1000);
      if (!target && Math.abs(next) < 120) { s.time = null; s.spring.vel = 0; s.lastHalf = null; s.lastAbove = null; return; }
      s.time = nt;
      if (!s.grabbed) return;
      const half = Math.floor(H.fraction(nt, path.noon) * 48);
      if (s.lastHalf != null && half !== s.lastHalf && !snap) H.feel.click(0.25, 3000, 0.006);
      s.lastHalf = half;
      const above = nt >= d.times.sunrise && nt < d.times.maghrib;
      if (s.lastAbove != null && above !== s.lastAbove) H.feel.thud(0.5);
      s.lastAbove = above;
    }

    frame(ts) {
      requestAnimationFrame((t) => this.frame(t));
      if (!S.place || !document.body.contains(this.root)) return;
      const dt = Math.min(0.1, (ts - this.lastFrame) / 1000); this.lastFrame = ts;
      const now = this.now();
      this.watchTime(this.lastNow, now); this.lastNow = now;
      this.niyyah.tick(dt, now);
      this.trackPointer(ts);
      this.sync();
      if (this.visible === false) return;
      const shows = this.showNiyyah && this.expanded ? 1 : 0;
      this.nMix.set(shows, 0.35); this.candle.set(shows, 0.35);
      const d = H.today();
      const path = new H.SunPath(SCENE_W, SCENE, d);
      this.updateScrub(dt, d, path, now);
      this.draw(ts / 1000, now, d, path);
      this.updateText(now, d);
    }

    palettes(now, d) {
      const minute = new Date(Math.floor(now / 60000) * 60000);
      const steady = H.paletteAt(minute, d);
      const prayer = this.scrub.time ? H.paletteAt(this.scrub.time, d) : steady;
      const nm = this.nMix.get();
      const palette = nm > 0 ? H.paletteMix(prayer, H.niyyahPalette(this.niyyah.warmth), nm) : prayer;
      return { steady, prayer, palette };
    }

    draw(time, now, d, path) {
      const g = this.geometry(), ctx = this.el.canvas.fit(CW, CH), dpr = this.el.canvas.dpr;
      const { prayer, palette } = this.palettes(now, d);
      const expanded = this.expanded, o = g.o, cA = this.contentA.get(), kA = this.closedA.get();
      const outerW = g.w + g.f * 2, x0 = MID - outerW / 2;
      const shape = notchPath(x0, outerW, g.h, g.f, g.r);
      const win = H.window(d, now), approaching = win.end - now <= 600000;
      const pulse = this.pulse.get(), heat = this.showNiyyah ? this.niyyah.heat() : 0;
      const glassStyle = this.glass && !H.highContrast;
      const glassFade = glassStyle && o > 0.001 && expanded;

      // 1. The glow under the shape.
      const closedGlow = g.bare ? 0 : approaching ? 0.15 : 0.07;
      const glowA = (closedGlow + (0.34 - closedGlow) * o) + (g.bare && o < 0.01 ? 0 : 0.5) * pulse + (this.showNiyyah ? 0.4 * heat : 0);
      if (glowA > 0.003) {
        ctx.save(); ctx.globalAlpha = Math.min(1, glowA);
        blurFill(ctx, shape, C(H.mixRGB(palette.accent, palette.skyBottom, 0.35)), 8 + 5 * o, 3 + 2 * o);
        ctx.restore();
        ctx.save(); ctx.globalCompositeOperation = 'destination-out'; ctx.fill(shape); ctx.restore();
      }

      // 2. Glass (HTML, behind the canvas) shows through the faded base.
      const glassOn = glassStyle && o > 0.001 && (expanded || this._glassOut);
      this.el.glass.style.opacity = glassStyle && expanded ? 1 : 0;
      this.el.glass.style.clipPath = `path('${notchD(x0, outerW, g.h, g.f, g.r)}')`;
      this.el.tint.style.setProperty('--tint', C(H.mixRGB(palette.hills[1], palette.skyBottom, 0.45), 1));

      // 3. The base: black, then the sky; with glass it fades out below the horizon.
      const bw = Math.ceil(outerW), bh = Math.ceil(g.h);
      const bg = this.bg; bg.width = Math.max(1, Math.round(bw * dpr)); bg.height = Math.max(1, Math.round(bh * dpr));
      const b = bg.getContext('2d'); b.setTransform(dpr, 0, 0, dpr, 0, 0);
      const local = notchPath(0, outerW, g.h, g.f, g.r);
      b.save(); b.clip(local);
      b.fillStyle = '#000'; b.globalAlpha = g.bare && o < 0.001 ? 0 : 1; b.fillRect(0, 0, bw, bh); b.globalAlpha = 1;
      if (cA > 0.001 && o > 0.001) {
        b.globalAlpha = cA;
        b.save(); b.translate(g.f, 0);
        H.drawSky(b, g.w, g.h, palette, NH, time, H.highContrast);
        b.restore();
        b.globalAlpha = 1;
      }
      b.restore();
      if (glassFade) {
        b.globalCompositeOperation = 'destination-in';
        const m = b.createLinearGradient(0, 0, 0, bh);
        m.addColorStop(0, '#fff'); m.addColorStop(0.46, '#fff'); m.addColorStop(0.56, 'rgba(255,255,255,.6)'); m.addColorStop(0.7, 'rgba(255,255,255,.22)'); m.addColorStop(0.84, 'rgba(255,255,255,0)'); m.addColorStop(1, 'rgba(255,255,255,0)');
        b.fillStyle = m; b.fillRect(0, 0, bw, bh);
        b.globalCompositeOperation = 'source-over';
      }
      ctx.drawImage(bg, x0, 0, bw, bh);

      // Content is clipped to the inner shape as it grows.
      const innerX = MID - g.w / 2, inner = notchPath(innerX, g.w, g.h, 0, g.r);
      this.el.open.style.clipPath = `path('${notchD(innerX - OX, g.w, g.h, 0, g.r)}')`;
      this.el.open.style.opacity = cA;
      this.el.open.style.visibility = cA > 0.001 && o > 0.001 ? 'visible' : 'hidden';

      if (cA > 0.001 && o > 0.001 && this.layers) {
        ctx.save(); ctx.clip(inner); ctx.globalAlpha = cA;
        this.drawGround(ctx, dpr, time, now, d, path, prayer, glassFade);
        if (this.showNiyyah || this.nMix.get() > 0.001) this.drawNiyyahScene(ctx, now, d);
        if (!this.showNiyyah || this.nMix.get() < 0.999) {
          ctx.save(); ctx.globalAlpha = cA * (1 - this.nMix.get());
          this.drawPrayerScene(ctx, now, d, path, palette, win);
          ctx.restore();
        }
        ctx.restore();
      }

      // The fine edge, lit from below.
      if (o > 0.01) {
        ctx.save(); ctx.globalAlpha = o;
        const sg = ctx.createLinearGradient(0, 0, 0, g.h / 2);
        sg.addColorStop(0, 'rgba(255,255,255,0)'); sg.addColorStop(1, 'rgba(255,255,255,.12)');
        ctx.strokeStyle = sg; ctx.lineWidth = 0.75; ctx.stroke(shape);
        ctx.restore();
      }

      // Closed styles.
      if (kA > 0.001) {
        ctx.save(); ctx.globalAlpha = kA;
        this.drawClosed(ctx, now, d, palette, win, approaching, pulse, time);
        ctx.restore();
      }
      this.el.closed.style.opacity = this.closedStyle === 'detailed' ? kA : 0;
      this.el.closed.classList.toggle('pair', !!this.niyyah.session);
    }

    drawGround(ctx, dpr, time, now, d, path, prayer, glassFade) {
      const horizonY = SCENE * 0.64, rise = 62, height = rise + (SCENE - horizonY) + 90;
      const gw = SCENE_W + 40, gc = this.groundC;
      gc.width = Math.round(gw * dpr); gc.height = Math.round(height * dpr);
      const g = gc.getContext('2d'); g.setTransform(dpr, 0, 0, dpr, 0, 0);
      const candle = this.candle.get(), warmth = this.niyyah.warmth;
      const pal = candle > 0 ? H.paletteMix(prayer, H.niyyahPalette(warmth), candle) : prayer;
      const sun = this.showNiyyah ? arcPoint(this.niyyah.sun(now), SCENE_W, SCENE) : path.point(this.scrub.time || now);
      const opts = { height, seed: d.day, wake: warmth, wakeAlpha: candle, orbX: sun[0] + 20, orbAbove: this.showNiyyah || sun[1] < path.horizonY, time, width: gw, horizon: rise, ox: 0 };
      const paint = (L, a) => {
        g.save(); g.globalAlpha = a;
        if (this.waterfront) H.drawWaterfront(g, L, pal, opts);
        else { g.translate(0, rise + 2 - 64); H.drawCity(g, L, pal, { ...opts, height: height - (rise + 2 - 64) }); }
        g.restore();
      };
      const f = this.layerFade ? this.layerFade.get() : 1;
      if (this.fadeFrom && f < 1) paint(this.fadeFrom, 1 - f);
      paint(this.layers, f);
      if (glassFade) {
        g.globalCompositeOperation = 'destination-in';
        const m = g.createLinearGradient(0, 0, 0, height);
        m.addColorStop(0, '#fff'); m.addColorStop(0.36, '#fff'); m.addColorStop(0.46, 'rgba(255,255,255,.35)'); m.addColorStop(0.56, 'rgba(255,255,255,0)'); m.addColorStop(1, 'rgba(255,255,255,0)');
        g.fillStyle = m; g.fillRect(0, 0, gw, height);
        g.globalCompositeOperation = 'source-over';
      }
      // The niyyah's fire lights the sky behind the city.
      const heat = this.showNiyyah ? this.niyyah.heat() : 0;
      if (heat > 0.003) {
        ctx.save(); ctx.globalCompositeOperation = 'lighter'; ctx.globalAlpha *= heat;
        const cx = SCENE_X + SCENE_W / 2, cy = SCENE_Y + horizonY;
        ctx.translate(cx, cy); ctx.scale(1.15, 0.5 + 0.25 * heat);
        const rg = ctx.createRadialGradient(0, 0, 0, 0, 0, 210);
        rg.addColorStop(0, '#FFC068'); rg.addColorStop(0.33, 'rgba(255,122,34,.55)'); rg.addColorStop(0.66, 'rgba(208,74,20,.22)'); rg.addColorStop(1, 'rgba(208,74,20,0)');
        ctx.fillStyle = rg; ctx.fillRect(-220, -220, 440, 440); ctx.restore();
      }
      ctx.drawImage(gc, SCENE_X - 20, SCENE_Y + horizonY - rise, gw, height);
    }

    drawPrayerScene(ctx, now, d, path, palette, win) {
      const t = this.scrub.time || now;
      ctx.save(); ctx.translate(SCENE_X, SCENE_Y);
      H.drawPathLines(ctx, path, d, palette.accent);
      const [sx, sy] = path.point(t), rise = H.smoothstep(-5, 5, path.horizonY - sy);
      if (rise < 1) {
        const lg = ctx.createLinearGradient(0, path.horizonY, 0, sy);
        lg.addColorStop(0, 'rgba(255,255,255,.45)'); lg.addColorStop(1, 'rgba(255,255,255,.05)');
        ctx.globalAlpha *= 1 - rise; ctx.fillStyle = lg; ctx.fillRect(sx - 0.5, path.horizonY, 1, Math.max(0, sy - path.horizonY)); ctx.globalAlpha /= Math.max(1e-6, 1 - rise);
      }
      // The label while scrubbing: the time, or the marker and its time.
      if (this.scrub.active) {
        const m = this.scrub.snapped;
        const text = m ? `${m === 'lastThird' ? 'Last third' : m === 'midnight' ? 'Midnight' : H.TITLE[m]} · ${H.time(t)}` : H.time(t);
        ctx.font = `${m ? 600 : 500} 10px ${H.ROUNDED}`;
        const w = ctx.measureText(text).width + (m ? 16 : 0), half = w / 2 + 2;
        const lx = Math.min(Math.max(sx, half), Math.max(half, SCENE_W - half)), ly = Math.max(9, sy - 19);
        if (m) { ctx.fillStyle = 'rgba(255,255,255,.16)'; capsule(ctx, lx - w / 2, ly - 8, w, 16); ctx.fill(); ctx.strokeStyle = 'rgba(255,255,255,.25)'; ctx.lineWidth = 0.75; ctx.stroke(); }
        ctx.fillStyle = m ? '#fff' : 'rgba(255,255,255,.8)'; ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
        ctx.fillText(text, lx, ly + 0.5);
      }
      H.drawOrb(ctx, sx, sy, rise, palette, H.moonPhase(t), this.scrub.grabbed, !!this.scrub.snapped);
      ctx.restore();
      // The hero's bar.
      const tw = H.window(d, t);
      glowBar(ctx, OX + 22, NH + 8 + 27 + 9 + 3, OPEN_W - 44, 3, H.progress(tw, t), H.light(palette, tw), { track: 0.16 });
    }

    drawNiyyahScene(ctx, now, d) {
      const n = this.niyyah, a = this.nMix.get();
      ctx.save(); ctx.globalAlpha *= a; ctx.translate(SCENE_X, SCENE_Y);
      const run = n.session || n.finished;
      const sun = this.niyyahSun = this.niyyahSun || new H.Tween(0);
      sun.set(n.sun(now), this.dragging ? 0.2 : 0.6);
      const f = sun.get();
      ctx.lineCap = 'round';
      ctx.strokeStyle = 'rgba(255,255,255,.22)'; ctx.lineWidth = 1; ctx.stroke(arcPath(1, SCENE_W, SCENE));
      if (f > 0.001) {
        ctx.save(); ctx.shadowColor = 'rgba(255,128,36,.8)'; ctx.shadowBlur = 8;
        ctx.strokeStyle = H.LAVA_RIM; ctx.lineWidth = 2.4; ctx.stroke(arcPath(f, SCENE_W, SCENE));
        ctx.shadowBlur = 0; ctx.strokeStyle = H.LAVA_CORE; ctx.lineWidth = 1.1; ctx.stroke(arcPath(f, SCENE_W, SCENE));
        ctx.restore();
      }
      // The prayers that fall inside the intention's time.
      const start = run ? new Date(run.start) : now, length = run ? run.length : n.minutes * 60000;
      const reach = run ? 1 : n.reach;
      if (reach > 0) {
        const stops = H.prayersBetween(start, new Date(start.getTime() + length)).map((p) => ({ title: H.TITLE[p.kind], time: H.shortTime(p.time), at: arcPoint((reach * (p.time - start)) / length, SCENE_W, SCENE) }));
        const room = 46, xs = stops.map((s) => Math.min(Math.max(s.at[0], room / 2), SCENE_W - room / 2));
        for (let i = 1; i < xs.length; i++) xs[i] = Math.max(xs[i], xs[i - 1] + room);
        if (xs.length) xs[xs.length - 1] = Math.min(xs[xs.length - 1], SCENE_W - room / 2);
        for (let i = xs.length - 2; i >= 0; i--) xs[i] = Math.min(xs[i], xs[i + 1] - room);
        const row = SCENE * 0.64 + 13;
        stops.forEach((s, i) => {
          ctx.strokeStyle = 'rgba(255,255,255,.3)'; ctx.lineWidth = 0.75; ctx.lineJoin = 'round';
          ctx.beginPath(); ctx.moveTo(s.at[0], s.at[1] + 5); ctx.lineTo(s.at[0], Math.max(s.at[1] + 5, row - 8)); ctx.lineTo(xs[i], row - 1); ctx.stroke();
          ctx.fillStyle = 'rgba(255,255,255,.95)'; capsule(ctx, s.at[0] - 0.75, s.at[1] - 4.5, 1.5, 9); ctx.fill();
          ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
          ctx.shadowColor = 'rgba(0,0,0,.3)'; ctx.shadowBlur = 3;
          ctx.font = `600 9.5px ${H.ROUNDED}`; ctx.fillStyle = '#fff'; ctx.fillText(s.title, xs[i], row + 6);
          ctx.font = `500 9.5px ${H.ROUNDED}`; ctx.fillStyle = 'rgba(255,255,255,.75)'; ctx.fillText(s.time, xs[i], row + 18);
          ctx.shadowBlur = 0;
        });
      }
      const [x, y] = arcPoint(f, SCENE_W, SCENE);
      H.drawOrb(ctx, x, y, 1, H.niyyahPalette(n.warmth), 0, !!this.dragging, false);
      ctx.restore();
      if (run) candleBar(ctx, OX + 22, NH + 8 + 28 + 8 + 2.4, OPEN_W - 44, 2.4, n.finished ? 1 : n.progressAt(now) || 0, { pulse: n.pulse.get() });
    }

    drawClosed(ctx, now, d, palette, win, approaching, pulse, time) {
      const p = H.progress(win, now), accent = H.light(palette, win), n = this.niyyah, np = n.progressAt(now);
      if (this.closedStyle === 'detailed') {
        const x = MID - (NW + WING * 2) / 2 + 12, w = NW + WING * 2 - 24, cy = NH + CHIN - 2;
        if (np != null) {
          const half = (w - 8) / 2;
          glowBar(ctx, x, cy, half, 2, p, accent, { drop: 1.5, bloom: 0.85, pulse });
          candleBar(ctx, x + half + 8, cy, half, 2, np, { drop: 1.5, pulse: n.pulse.get() });
        } else glowBar(ctx, x, cy, w, 2, p, accent, { drop: 1.5, bloom: 0.85, pulse });
      } else if (this.closedStyle === 'minimal') {
        const pts = tracePoints(MID - NW / 2 - TRACE_GAP, 0, NW + TRACE_GAP * 2, NH + TRACE_GAP, 10 + TRACE_GAP);
        ctx.save(); ctx.lineCap = 'round'; ctx.lineJoin = 'round';
        ctx.strokeStyle = C(accent); ctx.lineWidth = 1.5;
        ctx.shadowColor = C(accent, 0.6); ctx.shadowBlur = 14; ctx.stroke(trimmed(pts, p));
        ctx.shadowColor = C(accent, approaching ? 0.95 : 0.75); ctx.shadowBlur = 5; ctx.stroke(trimmed(pts, p));
        if (pulse > 0.01) { ctx.globalAlpha *= pulse; ctx.shadowColor = C(accent); ctx.shadowBlur = 24; ctx.stroke(trimmed(pts, 1)); }
        ctx.restore();
        if (np != null) {
          const cp = tracePoints(MID - NW / 2 - CANDLE_GAP, 0, NW + CANDLE_GAP * 2, NH + CANDLE_GAP, 10 + CANDLE_GAP);
          ctx.save(); ctx.lineCap = 'round';
          ctx.shadowColor = 'rgba(255,128,36,.8)'; ctx.shadowBlur = 5; ctx.strokeStyle = H.LAVA_RIM; ctx.lineWidth = 1.4; ctx.stroke(trimmed(cp, np));
          ctx.shadowBlur = 0; ctx.strokeStyle = H.LAVA_CORE; ctx.lineWidth = 0.5; ctx.stroke(trimmed(cp, np));
          ctx.restore();
        }
      } else {
        const ch = (NH * 2) / 3, x = MID + NW / 2 + 5, y = (NH - ch) / 2;
        const tiny = (cx, w, prog, color, core, breath) => {
          ctx.save();
          ctx.fillStyle = 'rgba(0,0,0,.25)'; capsule(ctx, cx, y, w, ch); ctx.fill();
          ctx.fillStyle = 'rgba(255,255,255,.36)'; capsule(ctx, cx, y, w, ch); ctx.fill();
          const fh = Math.max(w, ch * prog);
          ctx.globalAlpha *= breath;
          ctx.shadowColor = C(color, 0.6); ctx.shadowBlur = 14; ctx.fillStyle = core ? H.LAVA_RIM : C(color);
          capsule(ctx, cx, y + ch - fh, w, fh); ctx.fill();
          ctx.shadowColor = C(color, 0.75); ctx.shadowBlur = 5; ctx.fill();
          if (core) { ctx.shadowBlur = 0; ctx.fillStyle = H.LAVA_CORE; capsule(ctx, cx + w * 0.28, y + ch - fh + w * 0.28, w * 0.44, Math.max(0, fh - w * 0.56)); ctx.fill(); }
          ctx.restore();
        };
        const breath = approaching ? 0.725 + 0.275 * Math.cos((time * 2 * Math.PI) / 4) : 1;
        tiny(x, 3, p, accent, false, breath);
        if (pulse > 0.01) { ctx.save(); ctx.globalAlpha *= pulse; ctx.fillStyle = C(accent); ctx.shadowColor = C(accent); ctx.shadowBlur = 24; capsule(ctx, x, y, 3, ch); ctx.fill(); ctx.restore(); }
        if (np != null) tiny(x + 6, 2.4, np, H.hex(0xff8024), true, 1);
      }
    }

    updateText(now, d) {
      const e = this.el, win = H.window(d, now), s = this.scrub, t = s.time || now, n = this.niyyah;
      // Closed wings.
      if (this.closedStyle === 'detailed') {
        if (n.session) {
          setHTML(e.wl, `<b>${esc(win.title)}</b><small>${H.span(win.end - now)}</small>`);
          setHTML(e.wr, `<b>${esc(n.session.text || 'Niyyah')}</b><small>${H.span(n.session.start + n.session.length - now)}</small>`);
        } else { setText(e.wl, win.title); setText(e.wr, H.span(win.end - now)); }
      }
      if (this.contentA.get() < 0.001) return;
      // Hero.
      const tw = H.window(d, t);
      const snapped = s.snapped;
      const title = snapped === 'lastThird' ? 'Last third' : snapped === 'midnight' ? 'Midnight' : tw.title;
      const sym = snapped === 'lastThird' ? 'moon.stars' : H.SYMBOL[tw.kind];
      const { palette } = this.palettes(now, d);
      if (e.sym.dataset.s !== sym) { e.sym.dataset.s = sym; e.sym.innerHTML = H.icon(sym); }
      e.sym.style.color = C(palette.accent);
      setText(e.title, title);
      let trail;
      if (s.active) {
        const sec = Math.round((t - now) / 1000), a = Math.abs(sec);
        trail = a < 60 ? 'now' : sec > 0 ? `in ${H.span(a * 1000)}` : `${H.span(a * 1000)} ago`;
      } else if (this.arrival) trail = `${H.TITLE[this.arrival]} has begun`;
      else trail = win.isWaiting ? `in ${H.span(win.end - now)}` : `${H.span(win.end - now)} left`;
      setText(e.trail, trail);
      // Cards.
      const lt = H.markerTime(d, 'lastThird');
      const current = lt && now >= lt && now < d.times.fajr ? 'lastThird' : win.isWaiting ? null : win.kind;
      const acc = C(palette.accent);
      this.cardEls.forEach((c) => {
        const m = c.dataset.m;
        const time = m === 'lastThird' && now >= d.times.isha ? d.lastThird : H.markerTime(d, m);
        setText(c.lastChild, time ? H.shortTime(time) : '–');
        c.classList.toggle('current', m === current);
        c.classList.toggle('hover', m === this.hoveredCard || m === s.pinned);
      });
      this.root.style.setProperty('--accent', acc);
      if (this.showNiyyah) this.updateNiyyahUI(now);
    }

    updateNiyyahUI(now = this.now()) {
      const e = this.el, n = this.niyyah, run = n.session || n.finished;
      e.setup.hidden = !!run; e.run.hidden = !run;
      if (!run) {
        setText(e.len, H.span(n.minutes * 60000));
        setText(e.until, `until ${H.time(new Date(now.getTime() + n.minutes * 60000))}`);
        if (document.activeElement !== e.input && e.input.value !== n.text) e.input.value = n.text;
      } else {
        setText(e.runText, run.text || 'Niyyah');
        e.runText.classList.toggle('long', (run.text || '').length > 22);
        setText(e.runLeft, n.finished ? 'Complete' : `${H.span(run.start + run.length - now)} left`);
      }
      const running = !!n.session && !n.blessing;
      e.hold.hidden = !!n.finished; e.end.hidden = !n.finished;
      setText(e.holdTitle, n.blessing ? 'Bismillah' : running ? 'Hold to end' : 'Set your intention');
      setText(e.holdSub, running || n.blessing ? '' : 'Hold to begin');
      e.hold.classList.toggle('running', running);
      e.hold.setAttribute('aria-label', running ? 'Hold to end' : 'Hold to begin');
      // The molten light.
      const hc = e.holdCanvas, w = e.hold.clientWidth || 408, h = e.hold.clientHeight || 57;
      const ctx = hc.fit(w, h);
      if (n.level > 0) H.drawMolten(ctx, w, h, n.level, performance.now() / 1000);
    }
  }

  const esc = (s) => String(s).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]);
  function setText(el, t) { if (el.textContent !== t) el.textContent = t; }
  function setHTML(el, h) { if (el._h !== h) { el._h = h; el.innerHTML = h; } }
  H.esc = esc; H.setText = setText;
  H.ROUNDED = 'ui-rounded, "SF Pro Rounded", "Nunito", system-ui, -apple-system, sans-serif';
  H.Notch = Notch;
})();

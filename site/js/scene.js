/* Halo demo: the sky and the city. Ported from Sources/Shared (SkyBackground, Landscape) and
   the Mac's SkyScene. The skylines themselves are the app's own, exported as SVG paths by
   Tools/ExportSkylines. */
'use strict';
(function () {
  const H = window.Halo;

  /* ---------- Skylines ---------- */

  const cache = new Map();
  H.skyline = function (id) {
    id = id || 'elsewhere';
    if (!cache.has(id)) {
      cache.set(id, fetch(`site/skylines/${id}.json`).then((r) => r.json()).then((j) => ({
        id,
        hills: j.hills ? new Path2D(j.hills) : null,
        far: new Path2D(j.far), farBodies: j.farBodies,
        mid: new Path2D(j.mid), midBodies: j.midBodies, midSrc: j.mid,
        near: new Path2D(j.near), water: j.water || [],
      })));
    }
    return cache.get(id);
  };
  // Which skyline a place shows (SkylineChoice.city).
  H.skylineId = function () {
    const s = H.state;
    if (s.skyline === 'default') return 'elsewhere';
    if (s.skyline && s.skyline !== 'auto') return s.skyline;
    return (s.place && s.place.city) || 'elsewhere';
  };

  // Lit windows: a sparse seeded grid on each building, the same every frame.
  const winCache = new Map();
  function windows(bodies, seed, chance, key) {
    const k = key + '|' + seed + '|' + chance;
    if (winCache.has(k)) return winCache.get(k);
    const p = new Path2D(), r = new H.Random(seed), pts = [];
    for (const [bx, by, bw, bh] of bodies) {
      for (let y = by + 2.2; y < by + bh - 3; y += 3)
        for (let x = bx + 1.4; x < bx + bw - 1.6; x += 2.4)
          if (r.chance(chance)) { p.rect(x, y, 1, 1.3); pts.push(x, y); }
    }
    const out = { path: p, pts };
    if (winCache.size > 40) winCache.clear();
    winCache.set(k, out);
    return out;
  }
  // Windows that wake one by one as an intention is set (48 groups).
  function waking(bodies, seed, key) {
    const k = 'wake|' + key + '|' + seed;
    if (winCache.has(k)) return winCache.get(k);
    const groups = Array.from({ length: 48 }, () => ({ path: new Path2D(), pts: [] })), r = new H.Random(seed);
    for (const [bx, by, bw, bh] of bodies) {
      for (let y = by + 2.2; y < by + bh - 3; y += 3)
        for (let x = bx + 1.4; x < bx + bw - 1.6; x += 2.4)
          if (r.chance(0.42)) { const g = groups[Math.min(47, Math.floor(r.next() * 48))]; g.path.rect(x, y, 1, 1.3); g.pts.push(x, y); }
    }
    winCache.set(k, groups);
    return groups;
  }

  const C = H.css, mix = H.mixRGB, LAMP = [1, 0xd0 / 255, 0x8a / 255];
  function lg(ctx, y0, y1, stops) {
    const g = ctx.createLinearGradient(0, y0, 0, y1);
    stops.forEach(([o, c]) => g.addColorStop(o, c));
    return g;
  }

  /* Landscape.drawCity: the Mac's city in depth. Drawn in the export's own coordinates (ground
     64, width 448), so `ctx` must already be placed with the scene's horizon at y = 62. */
  H.drawCity = function (ctx, L, pal, o) {
    const w = 448, g = 64, h = o.height;
    const wakeAlpha = o.wakeAlpha || 0, wake = o.wake || 0;
    const night = H.clamp((pal.stars - 0.15) / 0.6) * (1 - wakeAlpha);
    const groundTop = mix(pal.hills[1], pal.haze, 0.3);
    ctx.fillStyle = lg(ctx, g, g + 40, [[0, C(groundTop)], [1, C(pal.hills[3])]]);
    ctx.fillRect(0, g, w, h - g);

    const rise = o.rise || { far: 0, mid: 0, near: 0, farAlpha: 1, midAlpha: 1, nearAlpha: 1 };
    const risen = (by, alpha, clipY, body) => {
      if (alpha <= 0.001) return;
      ctx.save();
      ctx.beginPath(); ctx.rect(-10, -400, w + 20, clipY + 400); ctx.clip();
      ctx.translate(0, by); ctx.globalAlpha *= alpha; body(); ctx.restore();
    };
    const farColor = mix(pal.hills[0], pal.haze, 0.6);
    risen(rise.far, rise.farAlpha, g + 1, () => {
      if (L.hills) { ctx.fillStyle = lg(ctx, g - 40, g, [[0, C(mix(pal.hills[0], pal.haze, 0.78))], [1, C(pal.haze)]]); ctx.fill(L.hills); }
      ctx.save(); ctx.translate(0, 0);
      ctx.fillStyle = lg(ctx, g - 40, g, [[0, C(farColor)], [1, C(pal.haze)]]); ctx.fill(L.far); ctx.restore();
      if (night > 0) { ctx.fillStyle = C(LAMP, 0.4 * night); ctx.fill(windows(L.farBodies, o.seed + 31, 0.12, L.id + 'f').path); }
    });

    const midColor = mix(pal.hills[1], pal.haze, 0.12);
    risen(rise.mid, rise.midAlpha, g + 2, () => {
      ctx.fillStyle = C(midColor); ctx.fill(L.mid);
      if (night > 0) { ctx.fillStyle = C(LAMP, 0.85 * night); ctx.fill(windows(L.midBodies, o.seed + 77, 0.22, L.id + 'm').path); }
      if (wakeAlpha > 0.01 && wake > 0.01) {
        waking(L.midBodies, o.seed + 99, L.id).forEach((gr, i) => {
          const on = H.clamp((wake - (0.9 * i) / 48) / 0.1);
          if (on > 0) { ctx.fillStyle = C(LAMP, 0.95 * on * wakeAlpha); ctx.fill(gr.path); }
        });
      }
    });

    for (const [a, b] of L.water) {
      const river = new Path2D();
      river.moveTo(a, g - 0.5); river.lineTo(b, g - 0.5);
      river.quadraticCurveTo(b + 1, g + 6, b + 6, g + 10); river.lineTo(a - 6, g + 10);
      river.quadraticCurveTo(a - 1, g + 6, a, g - 0.5); river.closePath();
      const sky = mix(pal.skyBottom, pal.haze, 0.35);
      ctx.fillStyle = lg(ctx, g, g + 10, [[0, C(mix(sky, pal.hills[1], 0.12))], [1, C(mix(sky, pal.hills[2], 0.5))]]);
      ctx.fill(river);
      ctx.fillStyle = C(midColor, 0.35);
      const span = b - a;
      for (const [u, dy, l] of [[0.16, 2.2, 0.2], [0.6, 3.4, 0.26], [0.3, 5.4, 0.3], [0.74, 7, 0.22]]) ctx.fillRect(a + span * u, g + dy, span * l, 0.6);
    }

    ctx.fillStyle = lg(ctx, g - 6, g + 8, [[0, C(pal.haze, 0)], [0.43, C(pal.haze, 0.35)], [1, C(pal.haze, 0)]]);
    ctx.fillRect(0, g - 6, w, 14);

    const nearC = mix(pal.hills[2], pal.hills[3], 0.4);
    risen(rise.near, rise.nearAlpha, g + 11, () => { ctx.fillStyle = C(nearC); ctx.fill(L.near); });
    ctx.fillStyle = lg(ctx, g + 9, g + 40, [[0, C(nearC)], [1, C(pal.hills[3])]]);
    ctx.fillRect(0, g + 9, w, h - g - 9);
  };

  /* Landscape.draw: the iPhone's city on the water, with its reflection and the sun's glints.
     `ox` is where the export's 448-wide drawing starts, so a narrower scene shows its middle. */
  H.drawWaterfront = function (ctx, L, pal, o) {
    const w = o.width, water = o.horizon + 1, h = o.height, time = o.time || 0, ox = o.ox || 0;
    const wakeAlpha = o.wakeAlpha || 0, wake = o.wake || 0;
    const night = H.clamp((pal.stars - 0.15) / 0.6) * (1 - wakeAlpha);
    const surface = mix(pal.skyBottom, pal.hills[2], 0.45), deep = mix(pal.hills[3], pal.skyTop, 0.25);
    ctx.fillStyle = lg(ctx, water, water + 46, [[0, C(surface)], [1, C(deep)]]);
    ctx.fillRect(0, water, w, h - water);
    const building = mix(pal.hills[1], pal.haze, 0.12);
    const lit = night > 0 ? windows(L.midBodies, o.seed + 77, 0.22, L.id + 'm') : null;
    const wakes = wakeAlpha > 0.01 && wake > 0.01 ? waking(L.midBodies, o.seed + 99, L.id) : [];
    const dy = water - 64; // the export stands on 64

    // Reflection: flipped about the waterline, squashed, cut into drifting ripples.
    ctx.save();
    const rip = new Path2D();
    for (let y = water + 0.6, row = 0; y < water + 60; row++) {
      const depth = (y - water) / 60, sh = Math.sin(time * 0.9 + row * 0.7) * (0.6 + 2.2 * depth), rh = Math.max(0.5, 1.4 - depth * 0.6);
      rip.rect(sh - 4, y, w + 8, rh);
      y += rh + 0.5 + depth * 1.4;
    }
    ctx.clip(rip);
    ctx.globalAlpha = 0.55;
    ctx.filter = 'blur(0.5px)';
    ctx.save();
    ctx.translate(ox, water); ctx.scale(1, -0.72); ctx.translate(0, -water); ctx.translate(0, dy);
    ctx.fillStyle = C(mix(building, surface, 0.25)); ctx.fill(L.mid);
    ctx.restore();
    const smear = (pts, color) => {
      ctx.fillStyle = color;
      ctx.beginPath();
      for (let i = 0; i < pts.length; i += 2) {
        const x = pts[i] + ox, y = water - 0.72 * (pts[i + 1] + dy - water);
        ctx.rect(x - 0.2, y - 2.2, 1.4, 2.6);
      }
      ctx.fill();
    };
    if (lit) smear(lit.pts, C(LAMP, 0.7 * night));
    wakes.forEach((gr, i) => { const on = H.clamp((wake - (0.9 * i) / 48) / 0.1); if (on > 0) smear(gr.pts, C(LAMP, 0.8 * on * wakeAlpha)); });
    ctx.restore();
    ctx.filter = 'none';

    if (o.orbX != null) {
      const color = o.orbAbove ? pal.glow : H.hex(0xdde4ff);
      const strength = o.orbAbove ? 0.6 : 0.35 * Math.max(0.4, night);
      ctx.save(); ctx.filter = 'blur(0.6px)';
      ctx.fillStyle = lg(ctx, water, water + 34, [[0, C(color, strength)], [1, C(color, 0)]]);
      ctx.beginPath();
      for (let gy = water + 2, i = 0; gy < water + 34; i++) {
        const depth = (gy - water) / 34, half = (2.5 + 9 * depth) * (0.55 + 0.45 * Math.sin(time * 1.6 + i * 1.3));
        ctx.rect(o.orbX - half + Math.sin(time * 0.8 + i) * 1.5, gy, half * 2, 0.9);
        gy += 2.2 + depth * 2;
      }
      ctx.fill(); ctx.restore();
    }
    ctx.fillStyle = C(pal.glow, 0.22); ctx.fillRect(0, water - 0.25, w, 0.5);

    ctx.save(); ctx.translate(ox, dy);
    if (L.hills) { ctx.fillStyle = lg(ctx, 24, 64, [[0, C(mix(pal.hills[0], pal.haze, 0.7))], [1, C(pal.haze)]]); ctx.fill(L.hills); }
    ctx.fillStyle = lg(ctx, 24, 64, [[0, C(mix(pal.hills[0], pal.haze, 0.6))], [1, C(pal.haze)]]); ctx.fill(L.far);
    ctx.fillStyle = C(building); ctx.fill(L.mid);
    if (lit) { ctx.fillStyle = C(LAMP, 0.85 * night); ctx.fill(lit.path); }
    wakes.forEach((gr, i) => { const on = H.clamp((wake - (0.9 * i) / 48) / 0.1); if (on > 0) { ctx.fillStyle = C(LAMP, 0.95 * on * wakeAlpha); ctx.fill(gr.path); } });
    ctx.restore();
  };

  /* ---------- Sky (SkyBackground) ---------- */

  const specks = (() => {
    const r = new H.Random(0x9e3779b97f4a7c15n);
    return Array.from({ length: 44 }, () => ({ x: r.next(), y: r.next(), r: 0.45 + r.next() * 0.9, ph: r.next() * Math.PI * 2, sp: 0.4 + r.next() * 1.2 }));
  })();
  H.drawSky = function (ctx, w, h, pal, notchHeight, t, highContrast) {
    const start = Math.min(0.4, (notchHeight * 0.9) / Math.max(1, h));
    ctx.fillStyle = lg(ctx, 0, h, [[0, '#000'], [Math.min(0.99, start + 0.18), C(pal.skyTop)], [0.72, C(pal.skyBottom)], [1, C(pal.skyBottom)]]);
    ctx.fillRect(0, 0, w, h);
    const cx = w / 2, cy = h * 0.7, R = w * 0.55;
    const rg = ctx.createRadialGradient(cx, cy, 4, cx, cy, R);
    rg.addColorStop(0, C(pal.glow, 0.18)); rg.addColorStop(1, C(pal.glow, 0));
    ctx.fillStyle = rg; ctx.fillRect(0, 0, w, h);
    if (pal.stars > 0.01) {
      for (const s of specks) {
        const tw = 0.6 + 0.4 * Math.sin(t * s.sp + s.ph);
        ctx.fillStyle = `rgba(255,255,255,${0.75 * pal.stars * tw})`;
        ctx.beginPath(); ctx.arc(s.x * w + s.r, 0.08 * h + s.y * h * 0.5 + s.r, s.r, 0, Math.PI * 2); ctx.fill();
      }
    }
    ctx.fillStyle = lg(ctx, 0, h / 2, [[0, `rgba(0,0,0,${highContrast ? 0.6 : 0.35})`], [1, 'rgba(0,0,0,0)']]);
    ctx.fillRect(0, 0, w, h / 2);
  };

  /* ---------- The sun's path (SunPath) ---------- */

  H.SunPath = class {
    constructor(w, h, d, ratio = 0.64) {
      this.w = w; this.h = h; this.noon = d.times.dhuhr; this.horizonY = h * ratio;
      this.v0 = Math.cos((2 * Math.PI * (d.times.sunrise - this.noon)) / 86400000);
      const top = 16, bottom = 8;
      this.amp = Math.min((this.horizonY - top) / Math.max(0.05, 1 - this.v0), (h - bottom - this.horizonY) / Math.max(0.05, 1 + this.v0));
    }
    fraction(t) { return H.fraction(t, this.noon); }
    pointF(f) { const v = Math.cos(2 * Math.PI * (f - 0.5)); return [this.w * f, this.horizonY - (v - this.v0) * this.amp]; }
    point(t) { return this.pointF(this.fraction(t)); }
    curve(a = 0, b = 1, steps = 160) {
      const p = new Path2D();
      for (let i = 0; i <= steps; i++) { const [x, y] = this.pointF(a + ((b - a) * i) / steps); i ? p.lineTo(x, y) : p.moveTo(x, y); }
      return p;
    }
  };

  // PathLines: horizon, the arc (brighter above), the last third in the accent, and two ticks.
  H.drawPathLines = function (ctx, path, d, accent) {
    const w = path.w, hy = path.horizonY;
    ctx.lineCap = 'round';
    ctx.strokeStyle = 'rgba(255,255,255,0.336)'; ctx.lineWidth = 0.75;
    ctx.beginPath(); ctx.moveTo(0, hy); ctx.lineTo(w, hy); ctx.stroke();
    const full = path.curve();
    ctx.lineWidth = 1;
    ctx.save(); ctx.beginPath(); ctx.rect(0, -20, w, hy + 20); ctx.clip();
    ctx.strokeStyle = 'rgba(255,255,255,0.38)'; ctx.stroke(full); ctx.restore();
    ctx.save(); ctx.beginPath(); ctx.rect(0, hy, w, path.h); ctx.clip();
    ctx.strokeStyle = 'rgba(255,255,255,0.2)'; ctx.stroke(full); ctx.restore();
    const lt = H.markerTime(d, 'lastThird');
    if (lt) {
      const a = path.fraction(lt), b = path.fraction(d.times.fajr);
      const spans = a < b ? [[a, b]] : [[a, 1], [0, b]];
      ctx.strokeStyle = C(accent, 0.55); ctx.lineWidth = 2;
      for (const [s, e] of spans) ctx.stroke(path.curve(s, e, 40));
    }
    if (d.midnight) {
      const [x, y] = path.point(d.midnight);
      ctx.strokeStyle = 'rgba(255,255,255,0.4)'; ctx.lineWidth = 1;
      ctx.beginPath(); ctx.moveTo(x, y - 3); ctx.lineTo(x, y + 3); ctx.stroke();
    }
    const [sx] = path.point(d.times.sunrise);
    ctx.strokeStyle = 'rgba(255,255,255,0.7)'; ctx.lineWidth = 1.4;
    ctx.beginPath(); ctx.moveTo(sx, hy - 3.5); ctx.lineTo(sx, hy + 3.5); ctx.stroke();
  };

  // MoonDisc + MoonLitShape: the real phase, small.
  H.drawMoonDisc = function (ctx, x, y, r, phase) {
    ctx.save();
    ctx.fillStyle = '#2A2E44'; ctx.beginPath(); ctx.arc(x, y, r, 0, Math.PI * 2); ctx.fill();
    const k = Math.cos(2 * Math.PI * phase), side = phase < 0.5 ? 1 : -1, n = 40;
    ctx.beginPath();
    for (let i = 0; i <= n; i++) { const a = -Math.PI / 2 + (Math.PI * i) / n; const px = x + side * r * Math.cos(a), py = y + r * Math.sin(a); i ? ctx.lineTo(px, py) : ctx.moveTo(px, py); }
    for (let i = 0; i <= n; i++) { const a = Math.PI / 2 - (Math.PI * i) / n; ctx.lineTo(x + side * r * k * Math.cos(a), y + r * Math.sin(a)); }
    ctx.closePath();
    const g = ctx.createRadialGradient(x - r * 0.16, y - r * 0.24, 0, x - r * 0.16, y - r * 0.24, r * 1.29);
    g.addColorStop(0, '#FBFAF3'); g.addColorStop(1, '#C9CCD8');
    ctx.fillStyle = g; ctx.fill();
    ctx.strokeStyle = 'rgba(255,255,255,0.18)'; ctx.lineWidth = 0.5;
    ctx.beginPath(); ctx.arc(x, y, r - 0.25, 0, Math.PI * 2); ctx.stroke();
    ctx.restore();
  };

  // CelestialOrb: the sun hands over to the moon around the horizon.
  H.drawOrb = function (ctx, x, y, rise, pal, phase, grabbed, snapped, size = 13) {
    const sun = Math.min(1, rise * 2), moon = Math.min(1, (1 - rise) * 2);
    const scale = snapped ? 1.22 : grabbed ? 1.12 : 1;
    ctx.save();
    if (moon > 0) {
      ctx.globalAlpha = moon;
      ctx.shadowColor = 'rgba(221,228,255,0.55)'; ctx.shadowBlur = (grabbed ? 10 : 7) * 2;
      H.drawMoonDisc(ctx, x, y, 7 * scale * (size / 13), phase);
      ctx.shadowBlur = 0;
    }
    if (sun > 0) {
      const r = (size / 2) * scale;
      ctx.globalAlpha = sun;
      ctx.fillStyle = '#FFF8E7';
      ctx.shadowColor = C(pal.glow, 0.45); ctx.shadowBlur = (grabbed ? 30 : 22) * 1.6;
      ctx.beginPath(); ctx.arc(x, y, r, 0, Math.PI * 2); ctx.fill();
      ctx.shadowColor = C(pal.glow, 0.9); ctx.shadowBlur = (grabbed ? 14 : 10) * 1.6; ctx.fill();
      ctx.shadowColor = 'rgba(255,255,255,0.85)'; ctx.shadowBlur = 5; ctx.fill();
    }
    ctx.restore();
  };

  /* ---------- Canvas helper ---------- */

  H.Canvas = class {
    constructor(el) { this.el = el; this.ctx = el.getContext('2d'); this.w = 0; this.h = 0; }
    fit(w, h) {
      const dpr = Math.min(3, window.devicePixelRatio || 1);
      if (w !== this.w || h !== this.h || dpr !== this.dpr) {
        this.w = w; this.h = h; this.dpr = dpr;
        this.el.width = Math.round(w * dpr); this.el.height = Math.round(h * dpr);
        this.el.style.width = w + 'px'; this.el.style.height = h + 'px';
      }
      this.ctx.setTransform(this.dpr, 0, 0, this.dpr, 0, 0);
      this.ctx.clearRect(0, 0, w, h);
      return this.ctx;
    }
  };
})();

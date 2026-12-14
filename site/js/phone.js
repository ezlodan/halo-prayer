/* Halo demo: the iPhone app, a port of ios/HaloPhone at its own sizes (iPhone 17 Pro, 402 × 874 pt).
   The halo rings the Dynamic Island on every tab; below it, the app's five tabs. */
'use strict';
(function () {
  const H = window.Halo, C = H.css, S = H.state, esc = (s) => H.esc(s), setText = (e, t) => H.setText(e, t);
  const W = 402, HT = 874, TOP = 62, BOTTOM = 104;                    // safe area top; tab bar + home bar
  const ISL = { x: (W - 126) / 2, y: 14, w: 126, h: 37.33 };           // Island.rect
  ISL.midX = W / 2; ISL.midY = ISL.y + ISL.h / 2; ISL.maxY = ISL.y + ISL.h;
  const NTOP = 24;                                                       // sky above the niyyah scene, for its hint
  const WING = 58, WIDE = 106, CHIN = 5, FLARE = 7, GAP = 1.5, RING = 25;
  const AMBER = H.hex(0xff8024);
  const TABS = [
    ['today', 'Prayer Times', 'sun.horizon.fill'], ['niyyah', 'Niyyah', 'flame.fill'],
    ['tasbih', 'Tasbih', 'circle.hexagonpath.fill'], ['qibla', 'Qibla', 'location.north.fill'], ['sunnah', 'Sunnah', 'checkmark.circle.fill'],
  ];
  const NOTES = {
    today: 'Drag the sun across the day to see any time. Tap a time to jump to it.',
    niyyah: 'Write what the time is for, drag the sun to set how long, then hold to begin. The island carries it in amber.',
    tasbih: 'Tap anywhere to count. Each tap is a drop of light. Move the pointer, or tilt your phone, to lean the water.',
    qibla: 'Drag to turn. The drop stretches toward Makkah and clicks like a dial as you near it.',
    sunnah: 'Tap a prayer to mark it. The ⓘ shows why each one matters, with its source.',
  };
  const ROUNDED = () => H.ROUNDED;
  const $ = (s, r) => r.querySelector(s);

  function capsule(ctx, x, y, w, h) { const r = Math.min(w, h) / 2; ctx.beginPath(); ctx.roundRect ? ctx.roundRect(x, y, w, h, r) : ctx.rect(x, y, w, h); }
  // NotchShape: flat top that flares into the screen's edge, rounded bottom corners.
  function notchShape(x, w, h, t, b) {
    b = Math.min(b, h - t, (w - 2 * t) / 2);
    const p = new Path2D(), r = x + w;
    p.moveTo(x, 0); p.quadraticCurveTo(x + t, 0, x + t, t); p.lineTo(x + t, h - b); p.quadraticCurveTo(x + t, h, x + t + b, h);
    p.lineTo(r - t - b, h); p.quadraticCurveTo(r - t, h, r - t, h - b); p.lineTo(r - t, t); p.quadraticCurveTo(r - t, 0, r, 0); p.closePath();
    return p;
  }
  // IslandTrace: from the top of the left end, round it, along the bottom, up the right end.
  function traceShape(x, y, w, h) {
    const r = h / 2, pts = [];
    for (let i = 0; i <= 24; i++) { const a = (3 * Math.PI) / 2 - (Math.PI * i) / 24; pts.push([x + r + r * Math.cos(a), y + r + r * Math.sin(a)]); }
    for (let i = 0; i <= 24; i++) { const a = Math.PI / 2 - (Math.PI * i) / 24; pts.push([x + w - r + r * Math.cos(a), y + r + r * Math.sin(a)]); }
    const lens = [0];
    for (let i = 1; i < pts.length; i++) lens.push(lens[i - 1] + Math.hypot(pts[i][0] - pts[i - 1][0], pts[i][1] - pts[i - 1][1]));
    return (to) => {
      const goal = lens[lens.length - 1] * H.clamp(to), p = new Path2D(); p.moveTo(...pts[0]);
      for (let i = 1; i < pts.length; i++) {
        if (lens[i] <= goal) { p.lineTo(...pts[i]); continue; }
        const u = (goal - lens[i - 1]) / Math.max(1e-6, lens[i] - lens[i - 1]);
        p.lineTo(pts[i - 1][0] + (pts[i][0] - pts[i - 1][0]) * u, pts[i - 1][1] + (pts[i][1] - pts[i - 1][1]) * u); break;
      }
      return p;
    };
  }
  const TRACE = traceShape(ISL.x - GAP, ISL.y - GAP, ISL.w + GAP * 2, ISL.h + GAP * 2);
  const CANDLE_TRACE = traceShape(ISL.x - GAP - 3, ISL.y - GAP - 3, ISL.w + (GAP + 3) * 2, ISL.h + (GAP + 3) * 2);

  const head = (eyebrow, control = '') => `<header class="ph-head"><div class="ph-titles"><small class="ph-eyebrow">${eyebrow}</small><h3 class="ph-title"></h3></div>${control}<button type="button" class="ph-glyph ph-gear" aria-label="Settings">${H.icon('gearshape.fill')}</button></header>`;

  /* ---------- Sunnah (SunnahParts, SunnahReference) ---------- */
  const SUNNAH = [
    { id: 'fajrBefore', name: 'Before Fajr', detail: '2 rakʿahs', sym: 'sun.haze.fill', when: 'Two rakʿahs, after the adhan of Fajr and before the prayer.', text: '“The two rakʿahs of Fajr are better than the world and all it contains.”', src: 'Sahih Muslim 725' },
    { id: 'duha', name: 'Duha', detail: '2 or more, between sunrise and Dhuhr', sym: 'sunrise.fill', when: 'Two or more rakʿahs, once the sun has risen until just before Dhuhr.', text: '“Charity is due on every joint of each of you every morning… and two rakʿahs prayed in the forenoon suffice for all of it.”', src: 'Sahih Muslim 720' },
    { id: 'dhuhrBefore', name: 'Before Dhuhr', detail: '4 rakʿahs', sym: 'sun.max.fill', when: 'Four rakʿahs, after Dhuhr comes in and before the prayer.', text: 'ʿAʾishah said the Prophet ﷺ never left the four rakʿahs before Dhuhr.', src: 'Sahih al-Bukhari 1182' },
    { id: 'dhuhrAfter', name: 'After Dhuhr', detail: '2 rakʿahs', sym: 'sun.max.fill', after: true },
    { id: 'maghribAfter', name: 'After Maghrib', detail: '2 rakʿahs', sym: 'sunset.fill', after: true },
    { id: 'ishaAfter', name: 'After Isha', detail: '2 rakʿahs', sym: 'moon.stars.fill', after: true },
    { id: 'witr', name: 'Witr', detail: 'An odd number, last of the night', sym: 'moon.stars.fill', when: 'An odd number of rakʿahs, after ʿIsha and before Fajr.', text: '“Make witr the last of your prayer at night.”', src: 'Sahih al-Bukhari 998 · Sahih Muslim 751' },
    { id: 'taraweeh', name: 'Taraweeh', detail: 'Ramadan nights, after Isha', sym: 'moon.stars.fill', ramadan: true, when: 'The night prayer of Ramadan, after ʿIsha.', text: '“Whoever stands in prayer in Ramadan out of faith and hoping for reward, his past sins are forgiven.”', src: 'Sahih al-Bukhari 37 · Sahih Muslim 759' },
    { id: 'qiyam', name: 'Qiyam', detail: 'Best in the last third of the night', sym: 'moon.stars.fill', extra: true, when: 'Any prayer in the night, best in its last third.', text: '“Our Lord descends every night to the lowest heaven when the last third of the night remains, and says: Who is calling upon Me, that I may answer him?”', src: 'Sahih al-Bukhari 1145 · Sahih Muslim 758' },
  ];
  for (const s of SUNNAH) if (s.after) Object.assign(s, { when: 'Two rakʿahs, after the obligatory prayer.', text: 'Ibn ʿUmar said: “I prayed with the Prophet ﷺ two rakʿahs before Dhuhr and two after it, two after Maghrib and two after ʿIsha.”', src: 'Sahih al-Bukhari 1172' });

  /* ---------- Tasbih's count (TasbihModel) ---------- */
  const WORDS = [
    { ar: 'سُبْحَانَ ٱللَّٰهِ', tr: 'Subḥāna-llāh', n: 33 },
    { ar: 'ٱلْحَمْدُ لِلَّٰهِ', tr: 'Al-ḥamdu li-llāh', n: 33 },
    { ar: 'ٱللَّٰهُ أَكْبَرُ', tr: 'Allāhu akbar', n: 34 },
  ];
  const STYLES = { water: { title: 'Water', sym: 'drop.fill', note: 'Sins forgiven, though they be like the foam of the sea.', src: 'Muslim 597' }, moon: { title: 'Moon', sym: 'moon.fill', note: 'And the moon, We have determined for it phases.', src: 'Quran 36:39' } };
  const GRAVITY = 2600, REST = 1.1, N = 80, sec = () => performance.now() / 1000, easeIn = (x) => H.smoothstep(0, 1, x);
  class Count {
    constructor(onChange) { this.mode = 'after'; this.onChange = onChange; this.id = 0; this.clear(); }
    clear() { Object.assign(this, { count: 0, round: 0, finished: false, resting: false, drops: [], settled: [0, 0, 0], filledAt: [], drained: null, shrinks: null }); }
    get target() { return WORDS[this.round].n; }
    fill(r, t) { const n = this.drops.reduce((a, d) => (d.round === r ? a + easeIn((t - d.lands) / 0.45) : a), this.settled[r]); return this.mode === 'free' ? 1 - Math.exp(-n / 90) : Math.min(1, n / WORDS[r].n); }
    level(t) {
      const current = this.fill(this.round, t); let shown = current;
      if (this.round > 0) { const at = this.filledAt[this.round - 1]; shown = Math.max(shown, this.fill(this.round - 1, t) * (1 - (at == null ? 0 : easeIn((t - at - 0.7) / 1.8)))); }
      if (this.drained) shown = Math.max(shown, this.drained[0] * (1 - easeIn((t - this.drained[1]) / 1.4)));
      return { level: current, shown };
    }
    growth(t) {
      const l = this.level(t).level; let g = this.mode === 'free' ? l : Math.min(1, (this.round * 33 + l * this.target) / 100);
      if (this.shrinks) g = Math.max(g, this.shrinks[0] * (1 - easeIn((t - this.shrinks[1]) / 1.4)));
      return g;
    }
    advance() { this.resting = false; if (this.round === 2) this.finished = true; else { this.round++; this.count = 0; } this.onChange(); }
    reset() {
      const t = sec(), from = this.level(t).shown, g = this.growth(t);
      this.clear(); this.shrinks = [g, t]; this.drained = from > 0.001 ? [from, t] : null; this.onChange();
    }
    tap(x, y, surface, quiet) {
      if (this.finished) { this.reset(); return; }
      if (this.resting) { this.advance(); if (this.finished) return; }
      const t = sec(), y0 = Math.min(surface - 60, y), fall = Math.sqrt((2 * Math.max(20, surface - y0)) / GRAVITY), r = this.round;
      for (const d of this.drops) if (t - d.lands > 3) this.settled[d.round]++;
      this.drops = this.drops.filter((d) => t - d.lands <= 3);
      this.drops.push({ x, y0, tapped: t, lands: t + fall, round: r, felt: false });
      this.count++; this.id++;
      const fills = this.mode !== 'free' && this.count >= this.target;
      if (fills) {
        this.resting = true; this.filledAt[r] = t + fall; const id = this.id;
        if (!quiet) for (let i = 0; i < 7; i++) setTimeout(() => H.feel.click(0.5 + 0.05 * i, 1600 + 120 * i), i * 110);
        setTimeout(() => { if (this.resting && this.round === r && this.id === id) this.advance(); }, REST * 1000);
      }
      this.onChange();
    }
  }

  class Phone {
    constructor(root, opts = {}) {
      this.root = root; this.opts = opts;
      this.tab = opts.tab || 'today';
      if (opts.solo) root.classList.add('solo');
      this.style = localStorage.getItem('halo.island') || 'detailed';
      this.niyyah = new H.Niyyah((why) => this.niyyahChanged(why));
      this.pulse = new H.Tween(0);
      this.arrival = null;
      this.scrub = { time: null, spring: new H.Spring(0), grabbed: false, x: null, snapped: null, active: false, lastHalf: null };
      this.visible = true;
      this.build();
      this.wire();
      this.setStyle(this.style);
      this.setTab(this.tab);
      this.lastFrame = performance.now(); this.lastNow = H.now();
      H.on(() => this.placeChanged()); this.placeChanged();
      this.fit(); addEventListener('resize', () => this.fit());
      if (opts.fit && 'ResizeObserver' in window) new ResizeObserver(() => this.fit()).observe(root.parentElement);
      if ('IntersectionObserver' in window) new IntersectionObserver((es) => { this.visible = es[0].isIntersecting; }).observe(root);
      requestAnimationFrame((t) => this.frame(t));
    }

    /* ---------- Build ---------- */
    build() {
      const r = this.root;
      r.innerHTML = `<div class="ph-screen">
        <section class="ph-page ph-today" data-tab="today">
          <canvas class="ph-bg"></canvas>
          <div class="ph-scroll">
            ${head('Prayer Times', `<button type="button" class="ph-loc" aria-label="Location">${H.icon('location.fill')}<span></span></button>`)}
            <div class="ph-key"><b class="ph-num"></b><span class="ph-unit"></span></div>
            <canvas class="ph-bar"></canvas>
            <p class="ph-detail ph-ends"></p>
            <canvas class="ph-stage" aria-label="The sun's path. Drag to see any time of day."></canvas>
            <ol class="ph-list ph-times"></ol>
            <p class="ph-detail ph-hijri"></p>
          </div>
        </section>
        <section class="ph-page ph-niyyah" data-tab="niyyah">
          <canvas class="ph-bg"></canvas>
          <div class="ph-fill">
            ${head('Niyyah')}
            <div class="ph-setup">
              <textarea class="ph-field" rows="3" maxlength="120" placeholder="What is this time for?" aria-label="Your intention"></textarea>
              <div class="ph-key apart"><b class="ph-num ph-len"></b><span class="ph-unit ph-until"></span></div>
            </div>
            <div class="ph-run" hidden>
              <div class="ph-key"><b class="ph-num ph-left"></b><span class="ph-unit ph-leftu"></span></div>
              <canvas class="ph-bar ph-candle"></canvas>
              <p class="ph-detail ph-endsn"></p>
            </div>
            <div class="ph-spacer"></div>
            <canvas class="ph-nscene" aria-label="Drag the sun to set how long"></canvas>
            <div class="ph-controls">
              <button type="button" class="ph-hold"><canvas></canvas><span class="ph-hold-t">Hold to begin</span></button>
              <p class="ph-detail ph-quote">“Actions are only by intentions.”&nbsp; Bukhari 1</p>
              <div class="ph-end" hidden><button type="button" class="ph-more">+15 min</button><button type="button" class="ph-done">Done</button></div>
            </div>
          </div>
        </section>
        <section class="ph-page ph-tasbih" data-tab="tasbih">
          <canvas class="ph-art" role="button" tabindex="0" aria-label="Tap to count"></canvas>
          <canvas class="ph-sky" hidden></canvas>
          <div class="ph-shade"></div>
          <div class="ph-over">${head('Tasbih', `<button type="button" class="ph-glyph ph-tmenu-b" aria-label="Style and count" aria-haspopup="menu"></button>`)}</div>
          <div class="ph-counter"><span class="ph-ar" lang="ar"></span><span class="ph-tr"></span><b class="ph-num ph-count">0</b><span class="ph-unit ph-of"></span><p class="ph-detail ph-tnote"></p><p class="ph-detail ph-tsrc"></p></div>
          <div class="ph-menu ph-tmenu" role="menu" hidden>
            <div class="ph-mh">Style</div>
            <button type="button" role="menuitemradio" data-style="water">Water<i>${H.icon('drop.fill')}</i></button>
            <button type="button" role="menuitemradio" data-style="moon">Moon<i>${H.icon('moon.fill')}</i></button>
            <hr><div class="ph-mh">Count</div>
            <button type="button" role="menuitemradio" data-mode="after">After prayer (33, 33, 34)</button>
            <button type="button" role="menuitemradio" data-mode="free">Free count</button>
            <hr><button type="button" role="menuitem" data-reset>Start again</button>
          </div>
        </section>
        <section class="ph-page ph-qibla" data-tab="qibla">
          <canvas class="ph-art" aria-label="Drag to turn"></canvas>
          <canvas class="ph-sky" hidden></canvas>
          <div class="ph-fill">${head('Qibla')}<div class="ph-spacer ph-drop"></div>
            <div class="ph-readout"><b class="ph-num ph-deg"></b><span class="ph-unit ph-way"></span><p class="ph-detail ph-km"></p><p class="ph-detail">No compass. Drag to turn.</p></div>
          </div>
        </section>
        <section class="ph-page ph-sunnah" data-tab="sunnah">
          <canvas class="ph-bg"></canvas>
          <div class="ph-scroll">
            ${head('Sunnah', `<button type="button" class="ph-glyph ph-info" aria-label="Why they matter">${H.icon('info.circle')}</button>`)}
            <div class="ph-week" aria-label="This week"></div>
            <ul class="ph-list ph-snn"></ul>
          </div>
        </section>
        <div class="ph-status" aria-hidden="true"><span class="ph-clock"></span><span class="ph-icons"><svg viewBox="0 0 18 12"><rect x="0" y="8" width="3" height="4" rx="1"/><rect x="5" y="5.5" width="3" height="6.5" rx="1"/><rect x="10" y="3" width="3" height="9" rx="1"/><rect x="15" y="0" width="3" height="12" rx="1"/></svg><svg viewBox="0 0 16 12"><path d="M8 11.5 5.6 8.9a3.4 3.4 0 0 1 4.8 0zM3.5 6.8a6.4 6.4 0 0 1 9 0l-1.3 1.4a4.5 4.5 0 0 0-6.4 0zM1.2 4.5a9.6 9.6 0 0 1 13.6 0l-1.3 1.4a7.7 7.7 0 0 0-11 0z"/></svg><svg viewBox="0 0 27 12"><rect x=".5" y=".5" width="23" height="11" rx="3.5" fill="none" stroke="currentColor" opacity=".4"/><rect x="2" y="2" width="17" height="8" rx="2"/><path d="M25 4v4a2 2 0 0 0 0-4z" opacity=".4"/></svg></span></div>
        <canvas class="ph-isl"></canvas>
        <div class="ph-wings" aria-hidden="true"><span class="l"></span><span class="r"></span></div>
        <button type="button" class="ph-islhit" aria-label="Prayer times"></button>
        <nav class="ph-tabs" role="tablist" aria-label="Halo tabs">${TABS.map(([id, name, sym]) => `<button type="button" role="tab" data-tab="${id}" aria-selected="false">${H.icon(sym)}<span>${name}</span></button>`).join('')}</nav>
        <div class="ph-sheet" hidden><div class="ph-sheet-card" role="dialog" aria-modal="true"><div class="ph-sheet-h"><span></span><b></b><button type="button" class="ph-sheet-done">Done</button></div><div class="ph-sheet-b"></div></div></div>
      </div>`;
      const q = (s) => $(s, r);
      this.el = {
        screen: q('.ph-screen'), isl: new H.Canvas(q('.ph-isl')), wl: q('.ph-wings .l'), wr: q('.ph-wings .r'), wings: q('.ph-wings'),
        clock: q('.ph-clock'), status: q('.ph-status'), tabs: [...r.querySelectorAll('.ph-tabs [role=tab]')], sheet: q('.ph-sheet'),
      };
      this.pages = {};
      for (const p of r.querySelectorAll('.ph-page')) this.pages[p.dataset.tab] = p;
      for (const p of Object.values(this.pages)) { const b = $('.ph-bg', p); if (b) p._bg = new H.Canvas(b); }
      this.buildToday(); this.buildNiyyah(); this.buildTasbih(); this.buildQibla(); this.buildSunnah();
    }

    fit() {
      const avail = Math.min(innerHeight * 0.86, 780) / HT, k = this.opts.fit ? this.opts.fit() : Math.max(0.5, Math.min(avail, (innerWidth - 40) / W, 0.9));
      if (!k) return;
      this.k = k; this.root.style.setProperty('--pk', k.toFixed(4));
    }
    local(ev, el) { const b = el.getBoundingClientRect(), k = b.width / (el._w || el.clientWidth || 1); return [(ev.clientX - b.left) / k, (ev.clientY - b.top) / k]; }

    wire() {
      const e = this.el;
      e.tabs.forEach((b) => b.addEventListener('click', () => { if (b.dataset.tab !== this.tab) { H.feel.click(0.3); this.setTab(b.dataset.tab); } }));
      $('.ph-islhit', this.root).addEventListener('click', () => { H.feel.click(0.4); this.setTab('today'); });
      this.root.querySelectorAll('.ph-gear').forEach((g) => g.addEventListener('click', () => this.openSettings()));
      $('.ph-sheet-done', this.root).addEventListener('click', () => this.closeSheet());
      e.sheet.addEventListener('click', (ev) => { if (ev.target === e.sheet) this.closeSheet(); });
      this.root.addEventListener('keydown', (ev) => { if (ev.key === 'Escape') { this.closeSheet(); this.toggleMenu(false); } });
      document.querySelectorAll('#islandStyle [role=radio]').forEach((b) => b.addEventListener('click', () => { H.feel.click(0.35); this.setStyle(b.dataset.v); }));
    }

    setTab(t) {
      this.tab = t;
      for (const [id, p] of Object.entries(this.pages)) { p.classList.toggle('on', id === t); p.inert = id !== t; }
      this.el.tabs.forEach((b) => b.setAttribute('aria-selected', String(b.dataset.tab === t)));
      const note = document.getElementById('tabNote'); if (note) note.textContent = NOTES[t];
      this.toggleMenu(false);
      if (t === 'tasbih') requestAnimationFrame(() => this.sizeArt(this.tas));
      if (t === 'qibla') requestAnimationFrame(() => this.sizeArt(this.qib));
    }

    setStyle(s) {
      this.style = s; try { localStorage.setItem('halo.island', s); } catch (e) {}
      this.root.dataset.island = s;
      document.querySelectorAll('#islandStyle [role=radio]').forEach((b) => b.setAttribute('aria-checked', String(b.dataset.v === s)));
      this.root.querySelectorAll('.ph-sheet [data-island]').forEach((b) => b.setAttribute('aria-checked', String(b.dataset.island === s)));
    }

    placeChanged() {
      const id = H.skylineId();
      if (this.layersId !== id) { this.layersId = id; H.skyline(id).then((L) => { if (this.layersId === id) this.layers = L; }); }
      if (!S.place) return;
      setText($('.ph-loc span', this.root), S.place.name);
      this.qibla && this.qiblaPlace();
    }

    /* ---------- Sheets ---------- */
    openSheet(title, html) {
      const s = this.el.sheet; setText($('.ph-sheet-h b', s), title); $('.ph-sheet-b', s).innerHTML = html; $('.ph-sheet-b', s).scrollTop = 0;
      s.hidden = false; requestAnimationFrame(() => s.classList.add('on'));
      return s;
    }
    closeSheet() { const s = this.el.sheet; if (s.hidden) return; s.classList.remove('on'); clearTimeout(this._sh); this._sh = setTimeout(() => { s.hidden = true; }, 350); }
    openSettings() {
      H.feel.click(0.3);
      const s = this.openSheet('Settings', `<div class="ph-group"><small>Location</small><div class="ph-row">${H.icon('location.fill')}<span>${esc(S.place ? S.place.name : '')}</span></div></div>
        <div class="ph-group"><small>Around the island</small>${[['detailed', 'Detailed', 'The prayer and its time either side, a light beneath.'], ['minimal', 'Minimal', 'One line of light around the island.'], ['rings', 'Rings', 'A ring beside the island, closing as the prayer passes.']].map(([v, t, d]) => `<button type="button" class="ph-row ph-pick" data-island="${v}" aria-checked="${v === this.style}"><span><b>${t}</b><small>${d}</small></span>${H.icon('checkmark')}</button>`).join('')}<p class="ph-foot">Your intention shows in amber.</p></div>`);
      s.querySelectorAll('[data-island]').forEach((b) => b.addEventListener('click', () => { H.feel.click(0.35); this.setStyle(b.dataset.island); }));
    }

    /* ---------- Frame ---------- */
    frame(ts) {
      requestAnimationFrame((t) => this.frame(t));
      const dt = Math.min(0.1, (ts - this.lastFrame) / 1000); this.lastFrame = ts;
      if (!S.place) return;
      const now = H.now();
      this.watchTime(this.lastNow, now); this.lastNow = now;
      this.niyyah.tick(dt, now);
      if (!this.visible) return;
      const d = H.today(), time = ts / 1000;
      this.steady = H.paletteAt(new Date(Math.floor(now / 60000) * 60000), d);
      this.drawIsland(now, d, time);
      this.root.style.setProperty('--tint', C(this.steady.accent));
      if (this.tab === 'today') this.drawToday(dt, now, d, time);
      else if (this.tab === 'niyyah') this.drawNiyyah(dt, now, d, time);
      else if (this.tab === 'tasbih') this.drawTasbih(dt);
      else if (this.tab === 'qibla') this.drawQibla(dt, time);
      else if (this.tab === 'sunnah') this.drawSunnah(now, d, time);
      if (ts - (this._slow || 0) > 1000) { this._slow = ts; this.slowText(now, d); }
    }

    watchTime(prev, now) {
      const d = H.today();
      for (const src of [d.times, d.tomorrow]) for (const k of H.PRAYERS) if (prev < src[k] && src[k] <= now) this.announce(k);
      if (prev < d.times.sunrise && d.times.sunrise <= now) this.swell();
    }
    swell() { this.pulse.set(1, 0.6); setTimeout(() => this.pulse.set(0, 1.8), 600); }
    announce(k) {
      this.swell(); clearTimeout(this._ar);
      this._ar = setTimeout(() => { this.arrival = k; this._ar = setTimeout(() => { this.arrival = null; }, 9000); }, 2400);
    }

    slowText(now, d) {
      setText(this.el.clock, H.time(now).replace(/\s?[AP]M$/i, ''));
      const f = new Intl.DateTimeFormat('en-u-ca-islamic-umalqura', { day: 'numeric', month: 'long', timeZone: S.place.tz });
      setText($('.ph-hijri', this.root), f.format(now));
      if (this.tab === 'sunnah') this.renderSunnah();
    }

    /* ---------- The island (Notch.swift) ---------- */
    drawIsland(now, d, time) {
      const ctx = this.el.isl.fit(W, 76), win = H.window(d, now), p = H.progress(win, now), accent = H.light(this.steady, win);
      const approaching = win.end - now <= 600000, pulse = this.pulse.get(), n = this.niyyah, np = n.progressAt(now);
      const st = this.style;
      this.el.status.classList.toggle('on', st !== 'detailed');
      this.el.wings.classList.toggle('on', st === 'detailed'); this.el.wings.classList.toggle('pair', np != null);
      if (st === 'detailed') {
        const reach = np == null ? WING : WIDE, w = ISL.w + reach * 2 + FLARE * 2, h = ISL.maxY + CHIN, x = W / 2 - w / 2;
        const shape = notchShape(x, w, h, FLARE, ISL.h / 2 + CHIN);
        ctx.save(); ctx.globalAlpha = Math.min(1, (approaching ? 0.15 : 0.07) + 0.5 * pulse);
        ctx.shadowColor = C(accent); ctx.shadowBlur = 16; ctx.shadowOffsetY = 3; ctx.shadowOffsetX = 2000;
        ctx.translate(-2000, 0); ctx.fillStyle = '#000'; ctx.fill(shape); ctx.restore();
        ctx.fillStyle = '#000'; ctx.fill(shape);
        const bx = W / 2 - (ISL.w + reach * 2 - 24) / 2, bw = ISL.w + reach * 2 - 24, cy = ISL.maxY + CHIN - 2.5;
        if (np != null) { const half = (bw - 8) / 2; H.glowBar(ctx, bx, cy, half, 2, p, accent, { drop: 1.5, bloom: 0.85, pulse }); H.candleBar(ctx, bx + half + 8, cy, half, 1.9, np, { drop: 1.5, pulse: n.pulse.get() }); }
        else H.glowBar(ctx, bx, cy, bw, 2, p, accent, { drop: 1.5, bloom: 0.85, pulse });
        const left = win.isWaiting ? `in ${H.span(win.end - now)}` : H.span(win.end - now);
        if (np != null) {
          const s = n.session;
          this.pair(this.el.wl, win.title, left); this.pair(this.el.wr, s.text || 'Niyyah', H.span(s.start + s.length - now));
        } else { setText(this.el.wl, win.title); setText(this.el.wr, left); this.el.wl._h = this.el.wr._h = null; }
      } else if (st === 'minimal') {
        ctx.fillStyle = '#000'; capsule(ctx, ISL.x, ISL.y, ISL.w, ISL.h); ctx.fill();
        ctx.save(); ctx.lineCap = 'round'; ctx.lineJoin = 'round'; ctx.strokeStyle = C(accent); ctx.lineWidth = 1.5;
        const path = TRACE(p);
        ctx.shadowColor = C(accent, 0.6); ctx.shadowBlur = 14; ctx.stroke(path);
        ctx.shadowColor = C(accent, approaching ? 0.95 : 0.75); ctx.shadowBlur = 5; ctx.stroke(path);
        if (pulse > 0.01) { ctx.globalAlpha = pulse; ctx.shadowColor = C(accent); ctx.shadowBlur = 24; ctx.stroke(TRACE(1)); }
        ctx.restore();
        if (np != null) {
          ctx.save(); ctx.lineCap = 'round'; ctx.globalAlpha = Math.min(1, np / 0.03);
          ctx.strokeStyle = C(AMBER); ctx.lineWidth = 1.5; ctx.shadowColor = C(AMBER, 0.6); ctx.shadowBlur = 4; ctx.stroke(CANDLE_TRACE(np)); ctx.restore();
        }
      } else {
        ctx.fillStyle = '#000'; capsule(ctx, ISL.x, ISL.y, ISL.w, ISL.h); ctx.fill();
        const cx = ISL.midX - (ISL.w / 2 + 6) - RING / 2, cy = ISL.midY, glow = (approaching ? 0.9 : 0.55) + 0.45 * pulse;
        const ring = (prog, col, size) => {
          const line = RING * 0.14, r = (size - line) / 2;
          ctx.save(); ctx.lineWidth = line; ctx.lineCap = 'round';
          ctx.strokeStyle = C(col, 0.22); ctx.beginPath(); ctx.arc(cx, cy, r, 0, Math.PI * 2); ctx.stroke();
          ctx.strokeStyle = C(col); ctx.shadowColor = C(col, Math.min(1, glow)); ctx.shadowBlur = RING * 0.2;
          ctx.beginPath(); ctx.arc(cx, cy, r, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * Math.max(0.001, Math.min(1, prog))); ctx.stroke();
          ctx.restore();
        };
        ring(p, accent, RING);
        if (np != null) ring(np, AMBER, RING - RING * 0.14 * 3 - RING * 0.12 + RING * 0.14);
      }
    }
    pair(el, title, time) { const h = `<b>${esc(title)}</b><small>${esc(time)}</small>`; if (el._h !== h) { el._h = h; el.innerHTML = h; } }

    /* ---------- Prayer Times (Tabs.swift: TodayTab) ---------- */
    buildToday() {
      const p = this.pages.today;
      this.stage = new H.Canvas($('.ph-stage', p)); this.bar = new H.Canvas($('.ph-bar', p));
      this.groundC = document.createElement('canvas');
      const list = $('.ph-times', p);
      list.innerHTML = H.KINDS.map((k) => `<li data-k="${k}"><button type="button"><i>${H.icon(H.SYMBOL[k])}</i><span>${H.TITLE[k]}</span><em></em><time></time></button></li>`).join('');
      this.rows = [...list.children];
      // Hold a time: the sun glides there, and back when you let go.
      this.rows.forEach((li) => {
        const b = li.querySelector('button');
        b.addEventListener('pointerdown', (ev) => { b.setPointerCapture(ev.pointerId); H.feel.click(0.4); this.scrub.pinned = li.dataset.k; });
        for (const k of ['pointerup', 'pointercancel', 'lostpointercapture']) b.addEventListener(k, () => { if (this.scrub.pinned === li.dataset.k) this.scrub.pinned = null; });
        b.addEventListener('keydown', (ev) => { if (ev.key === ' ' || ev.key === 'Enter') this.scrub.pinned = li.dataset.k; });
        b.addEventListener('keyup', () => { this.scrub.pinned = null; });
      });
      const st = this.stage.el;
      st.addEventListener('pointerdown', (ev) => { st.setPointerCapture(ev.pointerId); this.scrub.grabbed = true; this.scrub.pinned = null; this.scrub.x = this.local(ev, st)[0]; H.feel.click(0.45); });
      st.addEventListener('pointermove', (ev) => { if (this.scrub.grabbed) this.scrub.x = this.local(ev, st)[0]; });
      const up = () => { this.scrub.grabbed = false; this.scrub.x = null; };
      st.addEventListener('pointerup', up); st.addEventListener('pointercancel', up);
      $('.ph-loc', p).addEventListener('click', () => H.chooseCity && H.chooseCity());
    }

    updateScrub(dt, d, path, now) {
      const s = this.scrub; let target = null, snap = null;
      if (s.grabbed && s.x != null) {
        let f = H.clamp((s.x - 12) / path.w, 0.001, 0.999), best = 0.011;
        for (const m of ['lastThird', ...H.KINDS, 'midnight']) {
          const t = H.markerTime(d, m); if (!t) continue;
          const mf = H.fraction(t, path.noon); if (Math.abs(mf - f) < best) { best = Math.abs(mf - f); snap = m; f = mf; }
        }
        target = H.dateAt(f, path.noon);
      } else if (s.pinned) { const t = d.times[s.pinned]; if (t) { target = H.dateAt(H.fraction(t, path.noon), path.noon); snap = s.pinned; } }
      s.active = !!target;
      if (snap !== s.snapped) { s.snapped = snap; if (snap) H.feel.click(0.7, 1800); }
      const goal = target || now, shown = s.time || now;
      s.spring.v = (shown - goal) / 1000; if (!s.time) s.spring.vel = 0;
      const next = s.spring.step(0, Math.min(0.05, dt), s.grabbed ? (snap ? 0.04 : 0.06) : target ? 0.14 : 0.2);
      if (!target && Math.abs(next) < 120) { s.time = null; s.spring.vel = 0; s.lastHalf = null; return; }
      s.time = new Date(goal.getTime() + next * 1000);
      if (!s.grabbed) return;
      const half = Math.floor(H.fraction(s.time, path.noon) * 48);
      if (s.lastHalf != null && half !== s.lastHalf && !snap) H.feel.click(0.25, 3000, 0.006);
      s.lastHalf = half;
    }

    drawGround(ctx, x, y, w, horizonY, pal, o) {
      if (!this.layers) return;
      const rise = 62, height = rise + 60, gw = w, g = this.groundC, dpr = this.stage.dpr || 2;
      g.width = Math.round(gw * dpr); g.height = Math.round(height * dpr);
      const c = g.getContext('2d'); c.setTransform(dpr, 0, 0, dpr, 0, 0);
      H.drawWaterfront(c, this.layers, pal, { width: gw, horizon: rise, height, time: o.time, ox: (gw - 448) / 2, orbX: o.orbX, orbAbove: o.orbAbove, seed: o.seed, wake: o.wake || 0, wakeAlpha: o.wakeAlpha || 0 });
      c.globalCompositeOperation = 'destination-in';
      const m = c.createLinearGradient(0, 0, 0, height); m.addColorStop(0, '#fff'); m.addColorStop(0.72, '#fff'); m.addColorStop(1, 'rgba(255,255,255,0)');
      c.fillStyle = m; c.fillRect(0, 0, gw, height);
      ctx.drawImage(g, x, y + horizonY - rise, gw, height);
    }

    drawToday(dt, now, d, time) {
      const p = this.pages.today, SW = W - 24, SH = 158;
      const path = new H.SunPath(SW, SH, d);
      this.updateScrub(dt, d, path, now);
      const s = this.scrub, t = s.time || now, pal = s.time ? H.paletteAt(t, d) : this.steady;
      // The sky, three quarters of the screen, under black.
      const bg = p._bg.fit(W, HT * 0.75);
      H.drawSky(bg, W, HT * 0.75, pal, 0, time);
      const k = bg.createLinearGradient(0, 0, 0, HT * 0.75);
      k.addColorStop(0, 'rgba(0,0,0,0)'); k.addColorStop(0.35, 'rgba(0,0,0,0)'); k.addColorStop(0.67, 'rgba(0,0,0,.55)'); k.addColorStop(0.97, '#000'); k.addColorStop(1, '#000');
      bg.fillStyle = k; bg.fillRect(0, 0, W, HT * 0.75);
      // The stage: the city on the water, the sun's path, the sun.
      const ctx = this.stage.fit(W, SH);
      const [sx, sy] = path.point(t), rise = H.smoothstep(-5, 5, path.horizonY - sy);
      this.drawGround(ctx, 0, 0, W, path.horizonY, pal, { time, orbX: sx + 12, orbAbove: sy < path.horizonY, seed: d.day });
      ctx.save(); ctx.translate(12, 0);
      H.drawPathLines(ctx, path, d, pal.accent);
      if (s.active) {
        const m = s.snapped, text = m ? `${m === 'lastThird' ? 'Last third' : m === 'midnight' ? 'Midnight' : H.TITLE[m]} · ${H.time(t)}` : H.time(t);
        ctx.font = `${m ? 600 : 500} 12px ${ROUNDED()}`;
        const tw = ctx.measureText(text).width + (m ? 16 : 0), half = tw / 2 + 2;
        const lx = Math.min(Math.max(sx, half), SW - half), ly = Math.max(9, sy - 21);
        if (m) { ctx.fillStyle = 'rgba(255,255,255,.16)'; capsule(ctx, lx - tw / 2, ly - 10, tw, 20); ctx.fill(); ctx.strokeStyle = 'rgba(255,255,255,.25)'; ctx.lineWidth = 0.75; ctx.stroke(); }
        ctx.fillStyle = m ? '#fff' : 'rgba(255,255,255,.85)'; ctx.textAlign = 'center'; ctx.textBaseline = 'middle'; ctx.fillText(text, lx, ly + 0.5);
      }
      H.drawOrb(ctx, sx, sy, rise, pal, H.moonPhase(t), s.grabbed, !!s.snapped, 14);
      ctx.restore();
      // The hero.
      const win = H.window(d, now), tw = H.window(d, t), accent = H.light(pal, tw);
      const bctx = this.bar.fit(W - 40, 9);
      H.glowBar(bctx, 1, 4.5, W - 42, 3, H.progress(tw, t), accent, { track: 0.16 });
      setText($('.ph-eyebrow', p), this.arrival ? `${H.TITLE[this.arrival]} has begun` : 'Prayer Times');
      setText($('.ph-title', p), s.snapped === 'lastThird' ? 'Last third' : s.snapped === 'midnight' ? 'Midnight' : tw.title);
      if (s.time) { setText($('.ph-num', p), H.time(t)); setText($('.ph-unit', p), ''); }
      else {
        setText($('.ph-num', p), win.end - now < 60000 ? '1m' : H.span(win.end - now)); setText($('.ph-unit', p), win.isWaiting ? 'away' : 'left');
      }
      setText($('.ph-ends', p), `${tw.isWaiting ? 'Begins' : 'Ends'} at ${H.time(tw.end)}`);
      p.style.setProperty('--accent', C(this.steady.accent));
      // The six times.
      const current = win.isWaiting ? null : win.kind;
      for (const li of this.rows) {
        const k = li.dataset.k, at = d.times[k];
        const day = win.isWaiting && now > d.times.fajr ? d.tomorrow : d.times;
        setText(li.querySelector('time'), H.time(day[k]));
        li.classList.toggle('current', k === current);
        li.classList.toggle('past', !win.isWaiting && day[k] < now && k !== current);
        li.classList.toggle('shown', s.active && (s.snapped === k));
      }
    }

    /* ---------- Niyyah (Niyyah.swift) ---------- */
    buildNiyyah() {
      const p = this.pages.niyyah, n = this.niyyah;
      this.nscene = new H.Canvas($('.ph-nscene', p)); this.candleC = new H.Canvas($('.ph-candle', p));
      this.holdC = new H.Canvas($('.ph-hold canvas', p)); this.nsun = new H.Tween(0);
      const field = $('.ph-field', p);
      field.addEventListener('input', () => { n.text = field.value; });
      const hold = $('.ph-hold', p);
      hold.addEventListener('pointerdown', (ev) => { ev.preventDefault(); hold.setPointerCapture(ev.pointerId); H.feel.on = true; n.press(); });
      for (const k of ['pointerup', 'pointercancel', 'lostpointercapture']) hold.addEventListener(k, () => n.release());
      hold.addEventListener('keydown', (ev) => { if ((ev.key === ' ' || ev.key === 'Enter') && !ev.repeat) { ev.preventDefault(); n.press(); } });
      hold.addEventListener('keyup', (ev) => { if (ev.key === ' ' || ev.key === 'Enter') n.release(); });
      hold.addEventListener('click', (ev) => ev.preventDefault());
      $('.ph-more', p).addEventListener('click', () => { H.feel.click(0.4); n.extend(H.now()); });
      $('.ph-done', p).addEventListener('click', () => { H.feel.click(0.4); n.done(); });
      const sc = this.nscene.el;
      try { this.knowsSun = localStorage.getItem('halo.knowsSun') === '1'; } catch (e) {}
      const choose = (ev) => { const [x] = this.local(ev, sc); n.choose(H.clamp((x - 28) / (W - 56))); this.dragged = true; };
      sc.addEventListener('pointerdown', (ev) => { if (n.session || n.finished) return; sc.setPointerCapture(ev.pointerId); this.ndrag = true; choose(ev); });
      sc.addEventListener('pointermove', (ev) => { if (this.ndrag) choose(ev); });
      for (const k of ['pointerup', 'pointercancel']) sc.addEventListener(k, () => { if (this.ndrag) { this.knowsSun = true; try { localStorage.setItem('halo.knowsSun', '1'); } catch (e) {} } this.ndrag = false; });
      this.niyyahUI();
    }
    niyyahChanged() { this.niyyahUI(); }
    niyyahUI() {
      const p = this.pages.niyyah, n = this.niyyah, run = n.session || n.finished;
      if (!p) return;
      $('.ph-setup', p).hidden = !!run; $('.ph-run', p).hidden = !run;
      const running = !!n.session && !n.blessing;
      $('.ph-hold', p).hidden = !!n.finished; $('.ph-end', p).hidden = !n.finished;
      $('.ph-quote', p).hidden = !!run;
      $('.ph-hold', p).classList.toggle('running', running);
      setText($('.ph-hold-t', p), n.blessing ? 'Bismillah' : running ? 'Hold to end' : 'Hold to begin');
      setText($('.ph-title', p), run ? run.text || 'Niyyah' : 'Set an intention');
      const f = $('.ph-field', p); if (document.activeElement !== f && f.value !== n.text) f.value = n.text;
    }
    arcPoint(f) { const hz = 158 * 0.64; return [28 + (W - 56) * f, NTOP + hz - (hz - 14) * Math.sin(Math.PI * H.clamp(f))]; }
    drawNiyyah(dt, now, d, time) {
      const p = this.pages.niyyah, n = this.niyyah, run = n.session || n.finished, warmth = n.warmth;
      // HaloSky with the candle's warmth rising from below.
      const bg = p._bg.fit(W, HT);
      H.drawStarSky(bg, W, HT, this.steady, time, 0);
      if (warmth > 0.001) {
        const nb = H.niyyahPalette(1).skyBottom, g = bg.createLinearGradient(0, 0, 0, HT);
        g.addColorStop(0, C(nb, 0)); g.addColorStop(0.3, C(nb, 0.1 * warmth)); g.addColorStop(0.7, C(nb, 0.5 * warmth)); g.addColorStop(1, C(nb, 0.12 * warmth));
        bg.fillStyle = g; bg.fillRect(0, 0, W, HT);
      }
      // Words.
      if (!run) { setText($('.ph-len', p), H.span(n.minutes * 60000)); setText($('.ph-until', p), `until ${H.time(new Date(now.getTime() + n.minutes * 60000))}`); }
      else {
        const end = run.start + run.length;
        setText($('.ph-left', p), n.finished ? H.span(run.length) : H.span(end - now)); setText($('.ph-leftu', p), n.finished ? 'complete' : 'left');
        setText($('.ph-endsn', p), `${n.finished ? 'Ended' : 'Ends'} at ${H.time(new Date(end))}`);
        const cc = this.candleC.fit(W - 40, 9); H.candleBar(cc, 1, 4.5, W - 42, 3, n.finished ? 1 : n.progressAt(now) || 0, { pulse: n.pulse.get() });
      }
      // The scene: the city sleeps, the candle wakes it.
      const SH = 158, ctx = this.nscene.fit(W, SH + NTOP), hz = NTOP + SH * 0.64;
      this.nsun.set(n.sun(now), this.ndrag ? 0.2 : 0.6);
      const f = this.nsun.get(), [ox, oy] = this.arcPoint(f);
      const heat = n.heat();
      if (heat > 0.003) {
        ctx.save(); ctx.globalCompositeOperation = 'lighter'; ctx.globalAlpha = heat; ctx.translate(W / 2, hz); ctx.scale(1.15, 0.5 + 0.25 * heat);
        const rg = ctx.createRadialGradient(0, 0, 0, 0, 0, 220);
        rg.addColorStop(0, '#FFC068'); rg.addColorStop(0.33, 'rgba(255,122,34,.55)'); rg.addColorStop(0.66, 'rgba(208,74,20,.22)'); rg.addColorStop(1, 'rgba(208,74,20,0)');
        ctx.fillStyle = rg; ctx.fillRect(-240, -240, 480, 480); ctx.restore();
      }
      this.drawGround(ctx, 0, 0, W, hz, this.steady, { time, orbX: ox, orbAbove: true, seed: d.day, wake: warmth, wakeAlpha: 1 });
      const arc = (to) => { const q = new Path2D(), k = Math.max(1, Math.round(90 * to)); for (let i = 0; i <= k; i++) { const [x, y] = this.arcPoint((to * i) / k); i ? q.lineTo(x, y) : q.moveTo(x, y); } return q; };
      ctx.lineCap = 'round'; ctx.strokeStyle = 'rgba(255,255,255,.22)'; ctx.lineWidth = 1; ctx.stroke(arc(1));
      if (f > 0.001) {
        ctx.save(); ctx.shadowColor = 'rgba(255,128,36,.8)'; ctx.shadowBlur = 8; ctx.strokeStyle = H.LAVA_RIM; ctx.lineWidth = 2.4; ctx.stroke(arc(f));
        ctx.shadowBlur = 0; ctx.strokeStyle = H.LAVA_CORE; ctx.lineWidth = 1.1; ctx.stroke(arc(f)); ctx.restore();
      }
      // The prayers inside the intention's time: "Asr in 2h 5m".
      const start = run ? new Date(run.start) : now, length = run ? run.length : n.minutes * 60000, reach = run ? 1 : n.reach;
      if (reach > 0) {
        for (const s of H.prayersBetween(start, new Date(start.getTime() + length))) {
          const [x, y] = this.arcPoint((reach * (s.time - start)) / length);
          ctx.fillStyle = 'rgba(255,255,255,.9)'; capsule(ctx, x - 0.75, y - 4.5, 1.5, 9); ctx.fill();
          const into = Math.round((s.time - start) / 60000), label = `${H.TITLE[s.kind]} in ${into >= 60 ? Math.floor(into / 60) + 'h' + (into % 60 ? ' ' + (into % 60) + 'm' : '') : into + 'm'}`;
          ctx.font = `400 13px ${ROUNDED()}`;
          const lx = 12 + (x - 12) + H.clamp((W / 2 - x) * 0.6, -62, 62);
          ctx.textAlign = 'center'; ctx.textBaseline = 'middle'; ctx.fillStyle = '#fff'; ctx.shadowColor = 'rgba(0,0,0,.3)'; ctx.shadowBlur = 3;
          ctx.fillText(label, lx, y + 24); ctx.shadowBlur = 0;
        }
      }
      if (!run && !this.ndrag && !this.knowsSun) {
        ctx.font = `400 13px ${ROUNDED()}`; ctx.textAlign = 'center'; ctx.textBaseline = 'middle'; ctx.fillStyle = 'rgba(255,255,255,.7)';
        ctx.fillText('Drag the sun to set how long', W / 2, NTOP - 12);
      }
      H.drawOrb(ctx, ox, oy, 1, H.niyyahPalette(warmth), 0, !!this.ndrag, false, 14);
      // The hold: molten light fills the card; ending drains it.
      const hold = $('.ph-hold', p), hw = hold.clientWidth || W - 40, hh = hold.clientHeight || 64, hc = this.holdC.fit(hw, hh);
      if (!n.session && n.level > 0) H.drawMolten(hc, hw, hh, n.level, time);
      else if (n.session && !n.blessing && n.holding) {
        const l = n.held, g = hc.createLinearGradient(0, 0, hw, 0), e = (a) => `rgba(245,106,24,${a})`;
        g.addColorStop(0, e(0.6 * Math.min(1, l * 1.6))); g.addColorStop(Math.max(0.01, l * 0.7), e(0.42 * l)); g.addColorStop(Math.min(1, Math.max(0.02, l * 1.25)), e(0));
        hc.fillStyle = g; hc.fillRect(0, 0, hw, hh);
      } else if (n.blessing) H.drawMolten(hc, hw, hh, 1, time);
    }

    /* ---------- Tasbih (TasbihView, Fluid, TasbihArt) ---------- */
    buildTasbih() {
      const p = this.pages.tasbih, cv = $('.ph-art', p);
      const t = (this.tas = { page: p, cv, sky: $('.ph-sky', p), style: 'water', w: W, h: HT });
      t.sx = t.sky.getContext('2d');
      t.lens = null; // made when first shown, so hidden phones hold no WebGL context
      t.moon = null; // the moon has its own lens, made when first shown
      t.count = new Count(() => this.tasbihText());
      t.wave = new Float64Array(N); t.vel = new Float64Array(N); t.H = new Float32Array(81); t.B = new Float32Array(48);
      t.lean = 0; t.leanV = 0; t.tilt = 0;
      // Already counting: twelve drops in, as the app opens with -HaloDemoTaps.
      t.count.settled[0] = t.count.count = 12;
      const surface = () => HT - 40 - t.count.level(sec()).shown * HT * 0.62;
      const tap = (x, y) => {
        if (!$('.ph-tmenu', p).hidden) { this.toggleMenu(false); return; }
        H.feel.on = true;
        t.count.tap(H.clamp(x, 24, W - 24), y, surface());
        if (t.style === 'water') H.feel.click(0.55, 1300, 0.02); else H.feel.click(0.3, 2600, 0.01);
      };
      cv.addEventListener('pointerdown', (ev) => { if (ev.button) return; const [x, y] = this.local(ev, cv); tap(x, y); });
      cv.addEventListener('keydown', (ev) => { if ((ev.key === 'Enter' || ev.key === ' ') && !ev.repeat) { ev.preventDefault(); tap(W / 2, HT * 0.3); } });
      p.addEventListener('pointermove', (ev) => { if (ev.pointerType !== 'mouse' || H.reduced) return; const b = p.getBoundingClientRect(); t.tilt = ((ev.clientX - b.left) / b.width - 0.5) * 0.16; });
      p.addEventListener('pointerleave', (ev) => { if (ev.pointerType === 'mouse') t.tilt = 0; });
      addEventListener('deviceorientation', (ev) => { if (ev.gamma != null && !H.reduced && this.tab === 'tasbih') t.tilt = H.clamp((ev.gamma * Math.PI) / 180, -0.6, 0.6); });
      const mb = $('.ph-tmenu-b', p), menu = $('.ph-tmenu', p);
      mb.addEventListener('click', (ev) => { ev.stopPropagation(); H.feel.click(0.3); this.toggleMenu(menu.hidden); });
      menu.addEventListener('click', (ev) => {
        const b = ev.target.closest('button'); if (!b) return; H.feel.click(0.35);
        if (b.dataset.style) { t.style = b.dataset.style; this.tasbihText(); }
        if (b.dataset.mode && b.dataset.mode !== t.count.mode) { t.count.mode = b.dataset.mode; t.count.reset(); }
        if (b.hasAttribute('data-reset')) t.count.reset();
        this.toggleMenu(false);
      });
      document.addEventListener('pointerdown', (ev) => { if (!menu.hidden && !menu.contains(ev.target) && !mb.contains(ev.target)) this.toggleMenu(false); });
      this.tasbihText();
    }
    toggleMenu(on) { const m = this.tas && $('.ph-tmenu', this.tas.page); if (m) { m.hidden = !on; $('.ph-tmenu-b', this.tas.page).setAttribute('aria-expanded', String(!!on)); } }
    tasbihText() {
      const t = this.tas, c = t.count, p = t.page, wd = WORDS[c.round], free = c.mode === 'free', st = STYLES[t.style];
      setText($('.ph-title', p), free ? 'Free count' : 'After prayer');
      setText($('.ph-ar', p), wd.ar); setText($('.ph-tr', p), wd.tr);
      setText($('.ph-count', p), c.finished ? '100' : String(c.count));
      setText($('.ph-of', p), c.finished ? 'complete' : `of ${wd.n}`);
      setText($('.ph-tnote', p), st.note); setText($('.ph-tsrc', p), st.src);
      p.classList.toggle('free', free); p.dataset.style = t.style;
      $('.ph-tmenu-b', p).innerHTML = H.icon(st.sym);
      p.querySelectorAll('[data-style]').forEach((b) => b.setAttribute('aria-checked', String(b.dataset.style === t.style)));
      p.querySelectorAll('[data-mode]').forEach((b) => b.setAttribute('aria-checked', String(b.dataset.mode === c.mode)));
      t.cv.setAttribute('aria-label', `${free ? '' : wd.tr + ', '}${c.finished ? '100, complete' : free ? c.count : `${c.count} of ${wd.n}`}. Tap to count`);
    }
    sizeArt(a) {
      if (!a) return;
      const dpr = Math.min(2, (window.devicePixelRatio || 1) * (this.k || 1));
      for (const c of [a.cv, a.sky]) { c.width = Math.round(W * dpr); c.height = Math.round(HT * dpr); }
      a.sx.setTransform(dpr, 0, 0, dpr, 0, 0); a.cv._w = W;
    }
    drawTasbih(dt) {
      const a = this.tas, c = a.count, t = sec();
      if (a.cv.width === 0 || a.cv.width === 300) this.sizeArt(a);
      H.drawStarSky(a.sx, W, HT, this.steady, t, 0);
      const full = c.growth(t), light = H.qiblaColour(full);
      if (!a.lens) a.lens = new H.Lens(a.cv, H.SHADERS.TASBIH, ['close', 'light', 'heights', 'drops', 'dropCount']);
      if (a.style === 'moon') {
        if (!a.moonLens) {
          a.moonCv = document.createElement('canvas');
          // The moon needs its own context; draw it into the same canvas by swapping programs is not possible across contexts, so it gets its own canvas.
          a.moonCv.className = 'ph-art ph-moon'; a.page.insertBefore(a.moonCv, a.cv.nextSibling);
          a.moonCv.width = a.cv.width; a.moonCv.height = a.cv.height;
          a.moonLens = new H.Lens(a.moonCv, H.SHADERS.MOON, ['centre', 'R', 'lit']);
          const img = new Image(); img.onload = () => a.moonLens.setMap(img); img.src = 'site/img/moon.jpg';
        }
        if (a.moonCv.width !== a.cv.width) { a.moonCv.width = a.cv.width; a.moonCv.height = a.cv.height; }
        a.moonCv.hidden = false;
        const r = Math.min(W * 0.39, HT * 0.2), lit = 0.03 + 0.97 * full;
        a.moonLens.draw(a.sky, W, HT, (gl, U) => { gl.uniform2f(U.centre, W / 2, HT * 0.385); gl.uniform1f(U.R, r); gl.uniform1f(U.lit, lit); });
        return;
      }
      if (a.moonCv) a.moonCv.hidden = true;
      // WaveSim and Tilt.
      for (const d of c.drops) if (!d.felt && d.lands <= t) { d.felt = true; if (t - d.lands < 0.2) { const ci = (d.x / W) * (N - 1); for (let i = 0; i < N; i++) a.vel[i] += 95 * Math.exp(-((i - ci) ** 2) / 18); } }
      const s = dt / 4;
      for (let k = 0; k < 4; k++) {
        for (let i = 0; i < N; i++) a.vel[i] += (1100 * (a.wave[Math.max(0, i - 1)] + a.wave[Math.min(N - 1, i + 1)] - 2 * a.wave[i]) - 10 * a.wave[i] - 2.4 * a.vel[i]) * s;
        for (let i = 0; i < N; i++) a.wave[i] += a.vel[i] * s;
      }
      a.leanV += (38 * (a.tilt - a.lean) - 3.2 * a.leanV) * dt; a.lean += a.leanV * dt;
      const base = HT - 40 - c.level(t).shown * HT * 0.62, slope = Math.tan(-a.lean) * 0.9, calm = H.reduced ? 0 : 1;
      for (let i = 0; i <= 80; i++) {
        const u = i / 80, x = u * W, f = u * (N - 1), lo = Math.floor(f), hi = Math.min(N - 1, lo + 1);
        a.H[i] = base + slope * (x - W / 2) + calm * (a.wave[lo] * (1 - f + lo) + a.wave[hi] * (f - lo) + 0.8 * Math.sin(x * 0.012 + t * 0.7) + 2.4 * Math.sin(u * 4.2 - t * 0.8) + 1.3 * Math.sin(u * 7.4 + t * 1.1));
      }
      let n = 0;
      for (const d of c.drops.slice(-16)) if (t >= d.tapped && t < d.lands + 0.1) { const e = t - d.tapped; a.B[n * 3] = d.x; a.B[n * 3 + 1] = d.y0 + 0.5 * GRAVITY * e * e; a.B[n * 3 + 2] = 11 * Math.min(1, e / 0.12); n++; }
      const ok = a.lens.draw(a.sky, W, HT, (gl, U) => {
        gl.uniform1f(U.close, full); gl.uniform3fv(U.light, light.map((v) => v / 255));
        gl.uniform1fv(U.heights, a.H); gl.uniform3fv(U.drops, a.B); gl.uniform1i(U.dropCount, n);
      });
      if (!ok) this.flatWater(a, n, light);
    }
    flatWater(a, n, light) { // no WebGL: the same water and count, without the bending
      if (!a.flat) { a.flat = document.createElement('canvas'); a.flat.className = 'ph-art'; a.page.insertBefore(a.flat, a.cv.nextSibling); }
      const ctx = new H.Canvas(a.flat).fit(W, HT);
      ctx.drawImage(a.sky, 0, 0, W, HT);
      const path = new Path2D(); a.H.forEach((y, i) => path.lineTo((i / 80) * W, y));
      ctx.strokeStyle = 'rgba(255,255,255,.7)'; ctx.lineWidth = 1.2; ctx.stroke(path);
      path.lineTo(W, HT); path.lineTo(0, HT); ctx.fillStyle = C(light, 0.2); ctx.fill(path);
      ctx.fillStyle = 'rgba(255,255,255,.7)'; for (let i = 0; i < n; i++) { ctx.beginPath(); ctx.arc(a.B[i * 3], a.B[i * 3 + 1], a.B[i * 3 + 2], 0, Math.PI * 2); ctx.fill(); }
    }

    /* ---------- Qibla (QiblaView, QiblaDrop, Fluid) ---------- */
    buildQibla() {
      const p = this.pages.qibla, cv = $('.ph-art', p);
      const q = (this.qib = { page: p, cv, sky: $('.ph-sky', p), heading: 0, angle: 0, vel: 0, close: 0, locked: false, lockedAt: -9, lastClick: 0, clickAt: null });
      q.sx = q.sky.getContext('2d');
      q.lens = null;
      this.qibla = q;
      let from = null, x0 = 0;
      cv.addEventListener('pointerdown', (ev) => { cv.setPointerCapture(ev.pointerId); from = q.heading; x0 = this.local(ev, cv)[0]; H.feel.on = true; });
      cv.addEventListener('pointermove', (ev) => { if (from == null) return; const [x] = this.local(ev, cv); if (Math.abs(x - x0) < 4 && q.heading === from) return; q.heading = (from - (x - x0) * 0.6) % 360; });
      for (const k of ['pointerup', 'pointercancel']) cv.addEventListener(k, () => { from = null; });
      cv.addEventListener('keydown', (ev) => { if (ev.key === 'ArrowLeft') q.heading -= 2; if (ev.key === 'ArrowRight') q.heading += 2; });
      cv.tabIndex = 0;
      this.qiblaPlace();
    }
    qiblaPlace() {
      const q = this.qib; if (!q || !S.place) return;
      q.bearing = adhan.Qibla(new adhan.Coordinates(S.place.lat, S.place.lon));
      q.heading = q.bearing - 70; q.angle = (70 * Math.PI) / 180; q.close = 0; q.locked = false; q.clickAt = null;
      const R = 6371, rad = Math.PI / 180, [la1, lo1, la2, lo2] = [S.place.lat * rad, S.place.lon * rad, 21.4225 * rad, 39.8262 * rad];
      const km = 2 * R * Math.asin(Math.sqrt(Math.sin((la2 - la1) / 2) ** 2 + Math.cos(la1) * Math.cos(la2) * Math.sin((lo2 - lo1) / 2) ** 2));
      setText($('.ph-km', q.page), `${km < 10 ? km.toFixed(1) : new Intl.NumberFormat('en-US', { maximumFractionDigits: 0 }).format(km)} km to the Kaaba`);
    }
    drawQibla(dt, time) {
      const q = this.qib, p = q.page;
      if (q.cv.width === 0 || q.cv.width === 300) this.sizeArt(q);
      let delta = (((q.bearing - q.heading) % 360) + 540) % 360 - 180;           // + is to the right
      const off = Math.abs(delta);
      // The dial: clicks that get finer as you near, and a lock.
      const step = off <= 10 ? 1 : off <= 30 ? 2 : 5;
      if (q.clickAt == null) q.clickAt = q.heading;
      if (Math.abs(q.heading - q.clickAt) >= 0.7 * step && performance.now() - q.lastClick > 30) {
        q.clickAt = q.heading; q.lastClick = performance.now(); const k = 1 - Math.min(off, 90) / 90;
        if (!q.locked) H.feel.click(0.28 + 0.3 * k, 2200 + 1400 * k, 0.008);
      }
      if (!q.locked && off <= 2) { q.locked = true; q.lockedAt = time; H.feel.thud(1); setTimeout(() => H.feel.click(0.65, 1200, 0.02), 75); }
      else if (q.locked && off > 4) { q.locked = false; H.feel.click(0.4, 900, 0.02); }
      // The fluid follows the turn.
      const goal = (delta * Math.PI) / 180;
      let d = goal - q.angle; d = Math.atan2(Math.sin(d), Math.cos(d));
      q.vel += (d * 36 - q.vel * 11.5) * dt; q.angle += q.vel * dt;
      const near = 1 - Math.min(off, 90) / 90;
      q.close += (near - q.close) * Math.min(1, dt * 6);
      const since = time - q.lockedAt, settle = q.locked && since < 1 ? 0.11 * Math.exp(-7 * since) * Math.sin(22 * since) : 0;
      const x = H.clamp((q.close - 0.3) / 0.7), grow = 0.58 * Math.pow(x * x * (3 - 2 * x), 1.35) + settle;
      // The drop sits centred between the title and the readout.
      const area = $('.ph-drop', p), top = area.offsetTop, ah = area.offsetHeight || 380;
      const R = Math.min(W, ah) * (0.235 - 0.05 * grow);
      const cx = W / 2 - Math.sin(q.angle) * R * grow / 2, cy = top + ah / 2 + Math.cos(q.angle) * R * grow / 2;
      H.drawStarSky(q.sx, W, HT, this.steady, time, q.heading);
      if (!q.lens) q.lens = new H.Lens(q.cv, H.SHADERS.QIBLA, ['centre', 'R', 'angle', 'grow', 'sway', 't', 'close', 'light']);
      const light = H.qiblaColour(q.close);
      q.lens.draw(q.sky, W, HT, (gl, U) => {
        gl.uniform2f(U.centre, cx, cy); gl.uniform1f(U.R, R); gl.uniform1f(U.angle, q.angle); gl.uniform1f(U.grow, grow);
        gl.uniform1f(U.sway, H.clamp(-q.vel * 0.09, -0.22, 0.22)); gl.uniform1f(U.t, time % 3600); gl.uniform1f(U.close, q.close);
        gl.uniform3fv(U.light, light.map((v) => v / 255));
      });
      setText($('.ph-title', p), 'Face Makkah');
      setText($('.ph-deg', p), q.locked ? 'Ahead' : `${Math.round(off)}°`);
      setText($('.ph-way', p), q.locked ? 'facing the Qibla' : delta > 0 ? 'to your right' : 'to your left');
    }

    /* ---------- Sunnah (Tabs.swift: SunnahTab) ---------- */
    buildSunnah() {
      const p = this.pages.sunnah;
      setText($('.ph-title', p), 'Extra prayers');
      $('.ph-info', p).addEventListener('click', () => this.openReasons());
      this.renderSunnah();
    }
    dayKey(t) { return new Intl.DateTimeFormat('en-CA', { timeZone: S.place ? S.place.tz : undefined }).format(t); }
    marks() { try { return JSON.parse(localStorage.getItem('halo.sunnah') || '{}'); } catch (e) { return {}; } }
    ramadan(t) { try { return new Intl.DateTimeFormat('en-u-ca-islamic-umalqura', { month: 'numeric' }).format(t) === '9'; } catch (e) { return false; } }
    renderSunnah() {
      const p = this.pages.sunnah, now = H.now(), key = this.dayKey(now), all = this.marks(), done = all[key] || [];
      const items = SUNNAH.filter((s) => !s.ramadan || this.ramadan(now));
      const list = $('.ph-snn', p), sig = key + done.join() + items.length;
      if (list._sig !== sig) {
        list._sig = sig;
        list.innerHTML = items.map((s) => `<li class="${done.includes(s.id) ? 'done' : ''}"><button type="button" data-id="${s.id}" aria-pressed="${done.includes(s.id)}"><i>${H.icon(s.sym)}</i><span><b>${s.name}</b><small>${s.detail}</small></span><em>${H.icon(done.includes(s.id) ? 'checkmark.circle.fill' : 'circle')}</em></button></li>`).join('');
        list.querySelectorAll('button').forEach((b) => {
          let held = null;
          b.addEventListener('pointerdown', () => { held = setTimeout(() => { held = 'done'; this.openReasons(b.dataset.id); }, 550); });
          for (const k of ['pointerup', 'pointerleave', 'pointercancel']) b.addEventListener(k, () => { if (held !== 'done') clearTimeout(held); });
          b.addEventListener('click', () => { if (held === 'done') { held = null; return; } this.toggleSunnah(b.dataset.id); });
        });
      }
      // The week, each day a ring of the counted prayers.
      const counted = SUNNAH.filter((s) => !s.extra).map((s) => s.id), days = [];
      const letter = new Intl.DateTimeFormat('en-US', { weekday: 'narrow', timeZone: S.place.tz });
      for (let i = 6; i >= 0; i--) {
        const t = new Date(now.getTime() - i * 86400000), k = this.dayKey(t), cs = counted.filter((x) => x !== 'taraweeh' || this.ramadan(t));
        days.push({ letter: letter.format(t), today: i === 0, v: (all[k] || []).filter((x) => cs.includes(x)).length / cs.length });
      }
      const week = $('.ph-week', p), ws = days.map((x) => x.letter + x.v.toFixed(3)).join();
      if (week._sig !== ws) {
        week._sig = ws;
        week.innerHTML = days.map((x) => `<span class="${x.today ? 'today' : ''}"><small>${x.letter}</small><svg viewBox="0 0 32 32"><circle cx="16" cy="16" r="14" class="tr"/><circle cx="16" cy="16" r="14" class="fl" pathLength="100" stroke-dasharray="${(x.v * 100).toFixed(2)} 100" ${x.v ? '' : 'opacity="0"'}/></svg></span>`).join('');
      }
    }
    toggleSunnah(id) {
      const all = this.marks(), key = this.dayKey(H.now()), day = all[key] || [];
      const on = !day.includes(id); all[key] = on ? [...day, id] : day.filter((x) => x !== id);
      try { localStorage.setItem('halo.sunnah', JSON.stringify(all)); } catch (e) {}
      if (on) { H.feel.click(0.6, 1900); setTimeout(() => H.feel.click(0.4, 2400), 70); } else H.feel.click(0.3);
      this.renderSunnah();
    }
    openReasons(focus) {
      H.feel.click(0.3);
      const items = SUNNAH.filter((s) => !s.ramadan || this.ramadan(H.now()));
      const s = this.openSheet('Why they matter', `<div class="ph-intro"><p class="ph-q">“My servant keeps drawing near to Me with voluntary deeds until I love him.”</p><small>Hadith qudsi · Sahih al-Bukhari 6502</small>
        <p>Whoever keeps twelve rakʿahs in a day and night, a house is built for him in Paradise: four before Dhuhr and two after, two after Maghrib, two after ʿIsha, and two before Fajr.</p><small>Sahih Muslim 728 · Jamiʿ at-Tirmidhi 415</small></div>
        ${items.map((x) => `<article class="ph-reason" data-id="${x.id}"><h4><i>${H.icon(x.sym)}</i>${x.name}</h4><small>${x.when}</small><p>${x.text}</p><small>${x.src}</small></article>`).join('')}`);
      if (focus) { const a = s.querySelector(`[data-id="${focus}"]`); if (a) setTimeout(() => a.scrollIntoView({ block: 'start', behavior: H.reduced ? 'auto' : 'smooth' }), 360); }
    }
    drawSunnah(now, d, time) {
      const p = this.pages.sunnah;
      if (time - (this._snnSky || 0) > 0.05) { this._snnSky = time; H.drawStarSky(p._bg.fit(W, HT), W, HT, this.steady, time, 0); }
      p.style.setProperty('--accent', C(this.steady.accent));
    }
  }
  H.Phone = Phone;
})();

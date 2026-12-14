/* Halo demo: puts the apps' own notch (mac.js) and iPhone (phone.js) into the page's MacBook
   screen and tiles, and keeps them on the page's place, method and madhab. */
'use strict';
(function () {
  const H = window.Halo, S = H.state;
  const q = (s, r = document) => r.querySelector(s);
  let syncing = false, hero = null;

  // The page's place (PLACE, in the page script) becomes the apps' place.
  function toApp() {
    const P = typeof PLACE !== 'undefined' ? PLACE : null; if (!P) return;
    const c = H.city(P.id) || H.near(P.lat, P.lng);
    const place = { name: P.name, lat: P.lat, lon: P.lng, tz: P.tz, cc: c ? c.cc : '', city: c ? c.id : null, manual: !P.mine };
    syncing = true;
    H.set({ place, method: P.methodChoice || 'auto', madhab: P.madhab === 'Hanafi' ? 'hanafi' : 'shafi' });
    syncing = false;
  }
  // And a change made in Halo's own menu goes back to the page.
  H.on(() => {
    if (syncing || typeof PLACE === 'undefined') return;
    const P = PLACE, madhab = S.madhab === 'hanafi' ? 'Hanafi' : 'Shafi';
    if (P.methodChoice !== S.method || P.madhab !== madhab) { P.methodChoice = S.method; P.madhab = madhab; typeof refresh === 'function' && refresh(); }
  });
  H.chooseCity = () => window.openCityModal && window.openCityModal();
  H.locate = () => window.locate && window.locate(true);
  H.recents = () => [];
  H.setPlace = () => H.chooseCity();
  H.setClosedStyle = (v) => { if (hero) hero.closedStyle = v; };
  H.holdOpen = (on) => { if (hero) { hero.previewing = on; hero.sync(); } };

  // Fit a 720 × 360 notch canvas into a box: the open notch is 432 × 272 of it.
  function fitNotch(n, box, pad = 1) {
    const set = () => {
      const w = box.clientWidth, h = box.clientHeight; if (!w || !h) return;
      const k = Math.min((w * pad) / 480, (h * pad) / 300).toFixed(4); n.root.style.setProperty('--hk', k); box.style.setProperty('--hk-bar', k);
    };
    set(); if ('ResizeObserver' in window) new ResizeObserver(set).observe(box);
  }
  // A small MacBook screen, as the page's own: menu bar, stars, the notch.
  function miniMac(host) {
    host.innerHTML = '<div class="hx-mini"><canvas class="stars" aria-hidden="true"></canvas><div class="hx-mbar"><b>Halo</b><span>File</span><span>Edit</span><span class="r aclock"></span></div><div class="hx hx-in"></div></div>';
    const mini = q('.hx-mini', host);
    if (window.starfield) window.starfield(q('.stars', mini), 1400, 1.2);
    return mini;
  }

  // The prayer arriving: this notch's clock runs a few seconds before the next prayer.
  function arrival(host) {
    const mini = miniMac(host);
    host.insertAdjacentHTML('beforeend', '<div class="hx-arr"><span class="msg"></span><button type="button" class="go">Watch it arrive</button></div>');
    const n = new H.Notch(q('.hx-in', mini)), msg = q('.msg', host), go = q('.go', host);
    fitNotch(n, mini, 0.92);
    const st = { phase: 'idle' };
    const next = () => {
      const d = H.today(), now = H.now();
      for (const src of [d.times, d.tomorrow]) for (const k of H.PRAYERS) if (src[k] > now) return { k, t: src[k] };
      return null;
    };
    const idle = () => { const x = next(); msg.innerHTML = x ? `Next, <b>${H.TITLE[x.k]}</b> at ${H.time(x.t)}.` : ''; go.disabled = false; };
    const run = () => {
      const x = next(); if (!x || st.phase !== 'idle') return;
      st.phase = 'run'; go.disabled = true;
      n.offset = x.t - H.now() - 5000; n.lastNow = n.now();
      msg.innerHTML = `<b>${H.TITLE[x.k]}</b> is almost here.`;
      setTimeout(() => { msg.innerHTML = `<b>${H.TITLE[x.k]}</b> has begun.`; }, 5000);
      // In at five seconds, the pulse, open at 2.4 s for nine seconds, then the real time again.
      setTimeout(() => { n.offset = 0; n.lastNow = n.now(); st.phase = 'idle'; idle(); }, 5000 + 2400 + 9000 + 800);
    };
    go.addEventListener('click', (e) => { e.stopPropagation(); run(); });
    idle();
    return { st, run, idle };
  }

  // The intention, on the notch's Niyyah side, held open.
  function niyyah(host) {
    const mini = miniMac(host), n = HX.niyyahNotch = new H.Notch(q('.hx-in', mini));
    n.stay = true; n.pinned = true; n.setSide(true); n.sync();
    fitNotch(n, mini, 0.8);
    return n;
  }

  // An iPhone, on one tab.
  function phone(host, tab) {
    host.innerHTML = '<div class="hx-phone-stage"><div class="hx-phone"></div></div>';
    const stage = q('.hx-phone-stage', host);
    return new H.Phone(q('.hx-phone', host), {
      tab, solo: true,
      fit: () => { const h = stage.clientHeight, w = stage.clientWidth; return h && w ? Math.max(0.2, Math.min((h - 24) / 874, (w - 24) / 402)) : 0; },
    });
  }

  // The two device cards show the real thing, now.
  function cards() {
    const d = H.today(), now = H.now(), w = H.window(d, now), left = w.isWaiting ? `in ${H.span(w.end - now)}` : H.span(w.end - now);
    for (const el of document.querySelectorAll('.notch-demo-pill, .island-demo')) {
      H.setText(el.querySelector('span'), w.title); H.setText(el.querySelector('small'), left);
      el.querySelector('i').style.background = H.css(H.light(H.paletteAt(now, d), w));
    }
  }

  window.HX = {
    sync: toApp,
    isOpen: () => !!hero && hero.expanded,
    setOpen(o) { if (!hero) return; hero.pinned = o; hero.setHover(o); },
    arrival: null,
    async start() {
      await H.loadCities();
      toApp();
      const el = q('#hxNotch');
      hero = H.notch = new H.Notch(el);
      // The page's words fade while the notch is open, as before.
      new MutationObserver(() => {
        const o = el.classList.contains('is-open');
        document.body.classList.toggle('open', o); if (o) document.body.classList.add('tried');
      }).observe(el, { attributes: true, attributeFilter: ['class'] });
      const item = q('#haloItem');
      if (item) { item.innerHTML = H.icon('moon.stars'); item.addEventListener('click', (e) => { e.stopPropagation(); H.menu.openHalo(item, hero); }); }
      HX.arrival = arrival(q('#arrInst'));
      niyyah(q('#niyInst'));
      phone(q('#tasInst'), 'tasbih');
      phone(q('#qibInst'), 'qibla');
      phone(q('#snnInst'), 'sunnah');
      cards(); setInterval(cards, 1000);
    },
  };
})();

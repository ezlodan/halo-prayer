/* Halo demo: the page. Picks a place, runs the notch at the top, wires the buttons. */
'use strict';
(function () {
  const H = window.Halo, S = H.state;
  const $ = (s) => document.querySelector(s);
  const touch = matchMedia('(hover: none)').matches;

  /* ---------- Places ---------- */

  const RECENT_KEY = 'halo.recents', PLACE_KEY = 'halo.place';
  H.recents = () => { try { return JSON.parse(localStorage.getItem(RECENT_KEY)) || []; } catch (e) { return []; } };
  function remember(p) {
    const list = [p, ...H.recents().filter((r) => r.name !== p.name)].slice(0, 5);
    try { localStorage.setItem(RECENT_KEY, JSON.stringify(list)); localStorage.setItem(PLACE_KEY, JSON.stringify(p)); } catch (e) {}
  }
  function fromCity(c, manual = true) { return { name: c.name, lat: c.lat, lon: c.lon, tz: c.tz, cc: c.cc, city: c.id, manual }; }
  H.setPlace = function (p) {
    if (p.manual) remember(p);
    H.set({ place: p });
    document.querySelectorAll('.pl-name').forEach((e) => (e.textContent = p.name));
  };
  // A first guess with no prompt: a city in the visitor's own time zone.
  function guess() {
    try { const saved = JSON.parse(localStorage.getItem(PLACE_KEY)); if (saved && saved.tz) return saved; } catch (e) {}
    const tz = Intl.DateTimeFormat().resolvedOptions().timeZone;
    const prefer = { 'America/New_York': 'newYork', 'Europe/London': 'london', 'Asia/Riyadh': 'makkah', 'Asia/Kolkata': 'delhi', 'America/Los_Angeles': 'losAngeles', 'America/Chicago': 'chicago', 'Europe/Berlin': 'berlin', 'Asia/Karachi': 'karachi', 'Asia/Dubai': 'dubai', 'Australia/Sydney': 'sydney', 'America/Toronto': 'toronto' };
    const c = H.city(prefer[tz]) || H.cities.find((x) => x.tz === tz) || H.city('newYork');
    return fromCity(c, true);
  }
  H.locate = function () {
    if (!navigator.geolocation) return;
    navigator.geolocation.getCurrentPosition((pos) => {
      const lat = pos.coords.latitude, lon = pos.coords.longitude, near = H.near(lat, lon);
      const tz = Intl.DateTimeFormat().resolvedOptions().timeZone;
      const cc = near ? near.cc : (H.cities.find((c) => c.tz === tz) || {}).cc;
      H.setPlace({ name: near ? near.name : 'Current Location', lat, lon, tz, cc, city: near ? near.id : null, manual: false });
    }, () => { $('#useLoc').textContent = 'Location is off'; }, { timeout: 10000, maximumAge: 600000 });
  };

  // Choose City…: a searchable list of the app's own cities.
  H.chooseCity = function () {
    const dlg = $('#cities'), list = $('#cityList'), q = $('#citySearch');
    const render = () => {
      const term = q.value.trim().toLowerCase();
      const items = H.cities.filter((c) => !term || c.name.toLowerCase().includes(term) || c.region.toLowerCase().includes(term)).sort((a, b) => a.name.localeCompare(b.name));
      list.innerHTML = items.map((c) => `<li role="option" tabindex="-1" data-id="${c.id}" aria-selected="${S.place.city === c.id}"><span>${H.esc(c.name)}</span><small>${H.esc(c.region)}</small></li>`).join('') || '<li class="none">No city by that name</li>';
    };
    q.value = ''; render();
    q.oninput = render;
    list.onclick = (ev) => { const li = ev.target.closest('li[data-id]'); if (!li) return; H.setPlace(fromCity(H.city(li.dataset.id))); dlg.close(); };
    list.onkeydown = (ev) => { if (ev.key === 'Enter') { const li = ev.target.closest('li[data-id]'); li && li.click(); } };
    q.onkeydown = (ev) => { if (ev.key === 'Enter') { ev.preventDefault(); const li = list.querySelector('li[data-id]'); li && li.click(); } if (ev.key === 'ArrowDown') { ev.preventDefault(); const li = list.querySelector('li[data-id]'); li && li.focus(); } };
    list.addEventListener('keydown', (ev) => {
      const li = ev.target.closest('li'); if (!li) return;
      if (ev.key === 'ArrowDown') { ev.preventDefault(); (li.nextElementSibling || li).focus(); }
      if (ev.key === 'ArrowUp') { ev.preventDefault(); (li.previousElementSibling || q).focus(); }
    });
    if (H.notch) H.notch.pinned = H.notch.expanded;
    dlg.showModal(); q.focus();
  };

  /* ---------- Page sky: the place's hour, very low behind the page ---------- */

  function pageSky() {
    const c = new H.Canvas($('#pageSky'));
    let last = 0;
    const draw = (ts) => {
      requestAnimationFrame(draw);
      if (ts - last < 1000 / 20 || !S.place) return; last = ts;
      const w = innerWidth, h = innerHeight, ctx = c.fit(w, h), now = H.now(), d = H.today();
      const p = H.paletteAt(new Date(Math.floor(now / 60000) * 60000), d);
      const g = ctx.createLinearGradient(0, 0, 0, h);
      g.addColorStop(0, '#000'); g.addColorStop(0.45, '#000');
      g.addColorStop(1, H.css(H.mixRGB([0, 0, 0], p.skyTop, 0.55)));
      ctx.fillStyle = g; ctx.fillRect(0, 0, w, h);
      const rg = ctx.createRadialGradient(w / 2, h * 1.05, 0, w / 2, h * 1.05, Math.max(w, h) * 0.7);
      rg.addColorStop(0, H.css(p.glow, 0.10)); rg.addColorStop(1, H.css(p.glow, 0));
      ctx.fillStyle = rg; ctx.fillRect(0, 0, w, h);
    };
    requestAnimationFrame(draw);
  }

  /* ---------- The top of the page ---------- */

  function scaleTop() {
    const vw = document.documentElement.clientWidth;
    const k = Math.max(0.74, Math.min(1.25, (vw - 12) / 470, vw / 1150));
    document.documentElement.style.setProperty('--k', k.toFixed(4));
  }

  H.setClosedStyle = function (v) {
    H.notch.closedStyle = v;
    document.querySelectorAll('#closedStyle [role=radio]').forEach((b) => b.setAttribute('aria-checked', String(b.dataset.v === v)));
  };
  H.holdOpen = (on) => { if (H.notch) { H.notch.previewing = on; H.notch.sync(); } };

  // Watch a prayer arrive: move the clock to a few seconds before the next prayer, let it come,
  // then give the real time back once the notch has closed.
  function arrive() {
    const n = H.notch, now = H.now(), d = H.today();
    let next = null;
    for (const src of [d.times, d.tomorrow]) for (const k of H.PRAYERS) if (!next && src[k] > now) next = src[k];
    if (!next) return;
    n.pinned = false; n.hovering = false; n.setSide(false); n.sync();
    S.offset += next - now - 3000;
    n.lastNow = H.now();
    n.emitArrival = (kind) => {
      if (kind) return;
      setTimeout(() => { if (!n.arrival) { S.offset = 0; n.lastNow = H.now(); H.recompute(); } }, 900);
    };
    window.scrollTo({ top: 0, behavior: 'smooth' });
  }

  function clock() {
    const t = H.now();
    $('#clock').textContent = H.menuClock(t);
  }

  async function start() {
    await H.loadCities();
    const place = guess();
    S.place = place;
    document.querySelectorAll('.pl-name').forEach((e) => (e.textContent = place.name));
    scaleTop(); addEventListener('resize', scaleTop);
    const n = (H.notch = new H.Notch($('#notch')));
    $('#haloItem').innerHTML = H.icon('moon.stars');
    $('#haloItem').addEventListener('click', (ev) => { ev.stopPropagation(); H.menu.openHalo($('#haloItem'), n); });
    $('#pickCity').addEventListener('click', () => H.chooseCity());
    $('#useLoc').addEventListener('click', () => H.locate());
    $('#cities').addEventListener('close', () => { if (H.notch) H.notch.pinned = false; });
    document.querySelectorAll('#closedStyle [role=radio]').forEach((b) => b.addEventListener('click', () => { H.setClosedStyle(b.dataset.v); n.pinned = false; n.hovering = false; n.sync(); }));
    document.querySelectorAll('[data-do]').forEach((b) => b.addEventListener('click', () => {
      H.feel.on = true; H.feel.ctx();
      const what = b.dataset.do;
      if (what === 'open') { n.setSide(false); n.pinned = true; n.sync(); }
      if (what === 'arrive') arrive();
      if (what === 'niyyah') { n.setSide(true); n.pinned = true; n.sync(); setTimeout(() => n.el.input.focus({ preventScroll: true }), 520); }
    }));
    if (touch) { $('#hint').textContent = 'Tap the notch at the top of the page.'; }
    document.addEventListener('pointerdown', () => { H.feel.on = true; }, { once: true });
    clock(); setInterval(clock, 1000);
    pageSky();
    if (H.Phone) H.phone = new H.Phone($('#phone'));

    const q = new URLSearchParams(location.search);
    if (q.has('open')) { n.pinned = true; n.sync(); }
    if (q.has('niyyah')) { n.setSide(true); n.pinned = true; n.sync(); }
    if (q.get('closed')) H.setClosedStyle(q.get('closed'));
    if (q.has('solid')) n.glass = false;
    if (q.has('water')) n.waterfront = true;
    if (q.get('city') && H.city(q.get('city'))) H.setPlace(fromCity(H.city(q.get('city')), false));
    if (q.get('at')) { const [hh, mm] = q.get('at').split(':').map(Number); const d = H.today(); const base = new Date(d.times.dhuhr); const now = H.now(); const target = new Date(now); target.setTime(now.getTime()); const f = new Intl.DateTimeFormat('en-US', { timeZone: S.place.tz, hour: 'numeric', minute: 'numeric', hour12: false }).formatToParts(now); const ch = +f.find((x) => x.type === 'hour').value % 24, cm = +f.find((x) => x.type === 'minute').value; S.offset = ((hh - ch) * 60 + (mm - cm)) * 60000; H.recompute(); n.lastNow = H.now(); void base; void target; }
  }
  start();
})();

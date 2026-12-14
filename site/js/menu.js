/* Halo demo: the Mac menus. Halo's status-item menu (AppDelegate.menuNeedsUpdate) and the
   location menu from the open notch, drawn as macOS menus. Rows that only make sense on a Mac
   are shown but can't be chosen here. */
'use strict';
(function () {
  const H = window.Halo, S = H.state;
  const layer = () => document.getElementById('menuLayer');
  let stack = [];       // open menus, outermost first
  let onClose = null;

  function close() {
    stack.forEach((m) => m.el.remove()); stack = [];
    if (onClose) { const f = onClose; onClose = null; f(); }
  }
  function closeFrom(level) { while (stack.length > level) stack.pop().el.remove(); }

  // items: { title, check, disabled, sep, header, icon, sub: () => items, act, hover }
  function show(gen, x, y, level = 0, anchorW = 0) {
    closeFrom(level);
    const items = gen();
    const el = document.createElement('div');
    el.className = 'menu'; el.setAttribute('role', 'menu');
    items.forEach((it, i) => {
      if (it.sep) { el.insertAdjacentHTML('beforeend', '<div class="m-sep" role="separator"></div>'); return; }
      if (it.header) { el.insertAdjacentHTML('beforeend', `<div class="m-head">${H.esc(it.header)}</div>`); return; }
      const row = document.createElement('div');
      row.className = 'm-row' + (it.disabled ? ' off' : '') + (it.sub ? ' has-sub' : '');
      row.setAttribute('role', it.check != null ? 'menuitemradio' : 'menuitem');
      if (it.check != null) row.setAttribute('aria-checked', String(!!it.check));
      if (it.disabled) row.setAttribute('aria-disabled', 'true');
      row.tabIndex = -1;
      row.innerHTML = `<span class="m-ck">${it.check ? H.icon('checkmark') : ''}</span>${it.icon ? `<span class="m-ic">${H.icon(it.icon)}</span>` : ''}<span class="m-t">${H.esc(it.title)}</span>${it.sub ? `<span class="m-sub">${H.icon('chevron.right')}</span>` : ''}`;
      row.addEventListener('pointerenter', () => {
        el.querySelectorAll('.m-row.hot').forEach((r) => r.classList.remove('hot'));
        if (!it.disabled) row.classList.add('hot');
        if (it.hover) it.hover();
        clearTimeout(el._t);
        if (it.sub && !it.disabled) el._t = setTimeout(() => openSub(row, it, i, level), 120); else closeFrom(level + 1);
      });
      row.addEventListener('click', (ev) => {
        ev.stopPropagation();
        if (it.disabled) return;
        if (it.sub) { openSub(row, it, i, level); return; }
        if (it.act) { const keep = it.act(); if (keep === 'keep') { refresh(); return; } }
        close();
      });
      el.appendChild(row);
    });
    layer().appendChild(el);
    const r = el.getBoundingClientRect(), vw = innerWidth, vh = innerHeight;
    let left = x, top = y;
    if (left + r.width > vw - 6) left = level > 0 ? x - r.width - anchorW + 4 : vw - 6 - r.width;
    if (top + r.height > vh - 6) top = Math.max(6, vh - 6 - r.height);
    el.style.left = Math.max(6, left) + 'px'; el.style.top = top + 'px';
    stack.push({ el, gen, x, y, anchorW });
    el.addEventListener('keydown', (ev) => keys(ev, el, level));
    return el;
  }
  function openSub(row, it, index, level) {
    if (stack[level + 1] && stack[level + 1].from === index) return;
    const r = row.getBoundingClientRect();
    show(it.sub, r.right - 4, r.top - 5, level + 1, r.width);
    stack[level + 1].from = index;
    row.classList.add('hot');
  }
  // Rows that stay open on click (the Style rows do in the app): rebuild every open menu in place.
  function refresh() {
    const saved = stack.map((m) => ({ gen: m.gen, x: m.x, y: m.y, anchorW: m.anchorW, from: m.from }));
    saved.forEach((m, level) => {
      show(m.gen, m.x, m.y, level, m.anchorW);
      if (m.from != null) {
        stack[level].from = m.from;
        const rows = stack[level - 1] && stack[level - 1].el.children;
        if (rows && rows[m.from]) rows[m.from].classList.add('hot');
      }
    });
  }
  function keys(ev, el, level) {
    const rows = [...el.querySelectorAll('.m-row:not(.off)')], i = rows.indexOf(document.activeElement);
    if (ev.key === 'ArrowDown') { ev.preventDefault(); (rows[i + 1] || rows[0]).focus(); }
    else if (ev.key === 'ArrowUp') { ev.preventDefault(); (rows[i - 1] || rows[rows.length - 1]).focus(); }
    else if (ev.key === 'Enter' || ev.key === ' ') { ev.preventDefault(); document.activeElement.click(); }
    else if (ev.key === 'ArrowRight' && document.activeElement.classList.contains('has-sub')) { document.activeElement.click(); const s = stack[level + 1]; if (s) { const f = s.el.querySelector('.m-row:not(.off)'); f && f.focus(); } }
    else if (ev.key === 'ArrowLeft' && level > 0) { closeFrom(level); stack[level - 1].el.querySelector('.m-row.hot, .m-row').focus(); }
    else if (ev.key === 'Escape') { close(); }
  }
  document.addEventListener('pointerdown', (ev) => { if (stack.length && !ev.target.closest('.menu') && !ev.target.closest('[aria-haspopup]')) close(); });
  window.addEventListener('resize', () => close());
  window.addEventListener('scroll', () => { if (stack.length) close(); }, { passive: true });

  /* ---------- Halo's menu ---------- */

  function haloItems(notch) {
    const now = H.now(), d = H.today();
    let next = null;
    for (const src of [d.times, d.tomorrow]) for (const k of H.PRAYERS) if (!next && src[k] > now) next = { kind: k, time: src[k] };
    const showOpen = () => { notch.previewing = true; notch.sync(); };
    const showClosed = () => { notch.previewing = false; notch.hovering = false; notch.pinned = false; notch.sync(); };
    const method = S.method;
    return [
      next && { title: `${H.TITLE[next.kind]} at ${H.time(next.time)}  ·  in ${H.span(next.time - now)}`, disabled: true },
      { title: S.place.name, icon: 'location.fill', disabled: true },
      { sep: true },
      { title: 'Calculation Method', sub: () => [
        { title: 'Automatic (by region)', check: method === 'auto', act: () => H.set({ method: 'auto' }) }, { sep: true },
        ...H.METHODS.slice(1).map(([id, label]) => ({ title: label, check: method === id, act: () => H.set({ method: id }) })),
      ] },
      { title: 'Asr Time', sub: () => [
        { title: 'Standard (Shafiʿi, Maliki, Hanbali)', check: S.madhab === 'shafi', act: () => H.set({ madhab: 'shafi' }) },
        { title: 'Hanafi (later Asr)', check: S.madhab === 'hanafi', act: () => H.set({ madhab: 'hanafi' }) },
      ] },
      { sep: true },
      { title: 'Use Current Location', act: () => H.locate() },
      { title: 'Choose City…', act: () => H.chooseCity() },
      { sep: true },
      { title: 'Style', sub: () => [
        { header: 'Open Notch Background' },
        { title: 'Frosted Glass', check: notch.glass, hover: showOpen, act: () => { notch.glass = true; return 'keep'; } },
        { title: 'Solid', check: !notch.glass, hover: showOpen, act: () => { notch.glass = false; return 'keep'; } },
        { header: 'Scenery' },
        { title: 'City Skyline', check: !notch.waterfront, hover: showOpen, act: () => { notch.waterfront = false; return 'keep'; } },
        { title: 'City on the Water', check: notch.waterfront, hover: showOpen, act: () => { notch.waterfront = true; return 'keep'; } },
        { header: 'Closed Notch' },
        ...[['detailed', 'Detailed'], ['minimal', 'Minimal'], ['tiny', 'Tiny']].map(([v, t]) => ({ title: t, check: notch.closedStyle === v, hover: showClosed, act: () => { H.setClosedStyle(v); return 'keep'; } })),
      ] },
      { title: 'Skyline', sub: () => {
        const here = S.place.city && H.city(S.place.city);
        const regions = [...new Set(H.cities.map((c) => c.region))];
        return [
          { title: here ? `Automatic (${here.name})` : 'Automatic', check: S.skyline === 'auto', hover: showOpen, act: () => { H.set({ skyline: 'auto' }); return 'keep'; } },
          { title: 'Default', check: S.skyline === 'default', hover: showOpen, act: () => { H.set({ skyline: 'default' }); return 'keep'; } },
          { sep: true },
          ...regions.map((r) => ({ title: r, check: H.cities.some((c) => c.region === r && c.id === S.skyline) ? true : null, hover: showOpen, sub: () => H.cities.filter((c) => c.region === r).sort((a, b) => a.name.localeCompare(b.name)).map((c) => ({ title: c.name, check: S.skyline === c.id, hover: showOpen, act: () => { H.set({ skyline: c.id }); return 'keep'; } })) })),
        ];
      } },
      { title: 'Halo Reminders', check: true, disabled: true },
      { title: 'Preview Ramadan', disabled: true },
      { title: 'Open at Login', disabled: true },
      { title: 'Run Setup Again…', disabled: true },
      { sep: true },
      { title: 'Quit Halo', disabled: true },
    ].filter(Boolean);
  }

  H.menu = {
    openHalo(button, notch) {
      if (stack.length) { close(); return; }
      const r = button.getBoundingClientRect();
      button.setAttribute('aria-expanded', 'true'); button.classList.add('on');
      const el = show(() => haloItems(notch), r.left, r.bottom + 5);
      onClose = () => { button.setAttribute('aria-expanded', 'false'); button.classList.remove('on'); notch.previewing = false; notch.sync(); };
      const first = el.querySelector('.m-row:not(.off)'); first && first.focus({ preventScroll: true });
    },
    openPlaces(button) {
      if (stack.length) { close(); return; }
      const r = button.getBoundingClientRect();
      const recents = H.recents().filter((p) => p.name !== S.place.name || S.place.manual);
      show(() => [
        { title: 'Current Location', icon: 'location.fill', check: !S.place.manual, act: () => H.locate() },
        ...(recents.length ? [{ sep: true }, { header: 'Recent' }, ...recents.map((p) => ({ title: p.name, check: S.place.manual && S.place.name === p.name, act: () => H.setPlace(p) }))] : []),
        { sep: true },
        { title: 'Choose City…', act: () => H.chooseCity() },
      ], r.left, r.bottom + 4);
      H.holdOpen && H.holdOpen(true);
      onClose = () => H.holdOpen && H.holdOpen(false);
    },
    close,
    get isOpen() { return stack.length > 0; },
  };
})();

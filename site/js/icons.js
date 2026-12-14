/* Small stand-ins for the SF Symbols the apps use, drawn on a 24-unit grid. */
'use strict';
(function () {
  const rays = (r0, r1, n = 8, w = 2) => Array.from({ length: n }, (_, i) => {
    const a = (i / n) * Math.PI * 2, c = Math.cos(a), s = Math.sin(a);
    return `<line x1="${12 + c * r0}" y1="${12 + s * r0}" x2="${12 + c * r1}" y2="${12 + s * r1}" stroke="currentColor" stroke-width="${w}" stroke-linecap="round"/>`;
  }).join('');
  const crescent = 'M14.5 3.2a8.8 8.8 0 1 0 6.3 14.9A7.2 7.2 0 0 1 14.5 3.2z';
  const I = {
    'sun.max.fill': `<circle cx="12" cy="12" r="4.6" fill="currentColor"/>${rays(7.4, 10.2)}`,
    'sun.min.fill': `<circle cx="12" cy="12" r="4.4" fill="currentColor"/>${Array.from({ length: 8 }, (_, i) => { const a = (i / 8) * Math.PI * 2; return `<circle cx="${12 + Math.cos(a) * 8.2}" cy="${12 + Math.sin(a) * 8.2}" r="1.25" fill="currentColor"/>`; }).join('')}`,
    'sun.haze.fill': `<path d="M6.8 13a5.2 5.2 0 0 1 10.4 0z" fill="currentColor"/>${[[12, 2.4, 12, 4.4], [4.4, 6.2, 5.8, 7.6], [19.6, 6.2, 18.2, 7.6]].map((l) => `<line x1="${l[0]}" y1="${l[1]}" x2="${l[2]}" y2="${l[3]}" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>`).join('')}<path d="M3 16.2h18M5 19.6h14" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>`,
    'sunrise.fill': `<path d="M6.6 16.5a5.4 5.4 0 0 1 10.8 0z" fill="currentColor"/><path d="M12 2.6v5M9.6 5 12 2.6 14.4 5" stroke="currentColor" stroke-width="2" fill="none" stroke-linecap="round" stroke-linejoin="round"/><path d="M2.5 19.6h19M3.8 12.4l1.6 1M20.2 12.4l-1.6 1" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>`,
    'sunset.fill': `<path d="M6.6 16.5a5.4 5.4 0 0 1 10.8 0z" fill="currentColor"/><path d="M12 2.6v5M9.6 5.2 12 7.6l2.4-2.4" stroke="currentColor" stroke-width="2" fill="none" stroke-linecap="round" stroke-linejoin="round"/><path d="M2.5 19.6h19M3.8 12.4l1.6 1M20.2 12.4l-1.6 1" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>`,
    'moon.stars.fill': `<path d="${crescent}" fill="currentColor" transform="translate(-1.4 1.6) scale(.92)"/><path d="M18 2.6l.7 1.7 1.7.7-1.7.7-.7 1.7-.7-1.7-1.7-.7 1.7-.7zM21 8.8l.45 1.05 1.05.45-1.05.45L21 11.8l-.45-1.05-1.05-.45 1.05-.45z" fill="currentColor"/>`,
    'moon.stars': `<path d="${crescent}" fill="none" stroke="currentColor" stroke-width="1.8" transform="translate(-1.4 1.6) scale(.92)"/><path d="M18 2.6l.7 1.7 1.7.7-1.7.7-.7 1.7-.7-1.7-1.7-.7 1.7-.7z" fill="currentColor"/>`,
    'moon.fill': `<path d="${crescent}" fill="currentColor"/>`,
    'location.fill': '<path d="M20.6 3.4 3.4 10.6l7.4 2.6 2.6 7.4z" fill="currentColor" stroke="currentColor" stroke-width="1.4" stroke-linejoin="round"/>',
    'location.north.fill': '<path d="M12 2.5 19 20.5l-7-3.6-7 3.6z" fill="currentColor"/>',
    'chevron.down': '<path d="M6 9l6 6 6-6" fill="none" stroke="currentColor" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"/>',
    'chevron.right': '<path d="M9 6l6 6-6 6" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"/>',
    'checkmark': '<path d="M5 12.5l4.5 4.5L19 7.5" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/>',
    'checkmark.circle.fill': '<circle cx="12" cy="12" r="10" fill="currentColor"/><path d="M7.5 12.3l3 3 6-6.3" fill="none" stroke="#000" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"/>',
    'sun.horizon.fill': '<path d="M6.4 15.5a5.6 5.6 0 0 1 11.2 0z" fill="currentColor"/><path d="M2.5 18.8h19M12 3.6v2.6M4.6 7.4l1.8 1.8M19.4 7.4l-1.8 1.8" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>',
    'flame.fill': '<path d="M12 2.2c.6 3.2 2.6 4.8 4.3 6.8 1.7 2 2.7 4 2.7 6.3A7 7 0 0 1 12 22a7 7 0 0 1-7-6.7c0-2.6 1.3-4.6 2.9-6 .2 1.8 1 3 2.2 3.6-.5-4.2.9-8 1.9-10.7z" fill="currentColor"/>',
    'circle.hexagonpath.fill': `${Array.from({ length: 6 }, (_, i) => { const a = (i / 6) * Math.PI * 2 - Math.PI / 2; return `<circle cx="${12 + Math.cos(a) * 7.4}" cy="${12 + Math.sin(a) * 7.4}" r="2.6" fill="currentColor"/>`; }).join('')}<circle cx="12" cy="12" r="2.6" fill="currentColor"/>`,
    'gearshape.fill': `<circle cx="12" cy="12" r="6.6" fill="none" stroke="currentColor" stroke-width="3.6"/>${rays(8.2, 10.6, 8, 3.4)}`,
    'info.circle': '<circle cx="12" cy="12" r="9.2" fill="none" stroke="currentColor" stroke-width="1.8"/><path d="M12 10.8v6" stroke="currentColor" stroke-width="2" stroke-linecap="round"/><circle cx="12" cy="7.6" r="1.3" fill="currentColor"/>',
    'ellipsis.circle': '<circle cx="12" cy="12" r="9.2" fill="none" stroke="currentColor" stroke-width="1.8"/><circle cx="7.8" cy="12" r="1.4" fill="currentColor"/><circle cx="12" cy="12" r="1.4" fill="currentColor"/><circle cx="16.2" cy="12" r="1.4" fill="currentColor"/>',
    'drop.fill': '<path d="M12 2.6c3.4 4.6 6.6 8.4 6.6 12a6.6 6.6 0 0 1-13.2 0c0-3.6 3.2-7.4 6.6-12z" fill="currentColor"/>',
    'circle': '<circle cx="12" cy="12" r="9.4" fill="none" stroke="currentColor" stroke-width="1.6"/>',
    'xmark': '<path d="M6 6l12 12M18 6 6 18" stroke="currentColor" stroke-width="2.4" stroke-linecap="round"/>',
    'apple': '<path d="M16.4 12.6c0-2.6 2.1-3.8 2.2-3.9-1.2-1.8-3.1-2-3.8-2-1.6-.2-3.1.9-3.9.9-.8 0-2-.9-3.4-.9-1.7 0-3.3 1-4.2 2.6-1.8 3.1-.5 7.7 1.3 10.2.9 1.2 1.9 2.6 3.2 2.6 1.3-.1 1.8-.8 3.3-.8 1.6 0 2 .8 3.4.8 1.4 0 2.3-1.3 3.1-2.5 1-1.4 1.4-2.8 1.4-2.9 0 0-2.7-1-2.6-4.1zM13.9 4.9c.7-.9 1.2-2.1 1.1-3.3-1 0-2.3.7-3 1.6-.7.8-1.2 2-1.1 3.2 1.1.1 2.3-.6 3-1.5z" fill="currentColor"/>',
  };
  window.Halo.icon = (name, cls = '') => `<svg class="ic ${cls}" viewBox="0 0 24 24" aria-hidden="true">${I[name] || ''}</svg>`;
  window.Halo.SYMBOL = { fajr: 'sun.haze.fill', sunrise: 'sunrise.fill', dhuhr: 'sun.max.fill', asr: 'sun.min.fill', maghrib: 'sunset.fill', isha: 'moon.stars.fill' };
})();

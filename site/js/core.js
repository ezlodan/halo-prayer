/* Halo demo: the model both devices share. Ported from Sources/Shared (PrayerModel, Theme,
   SkyBackground, TimeSpan) so the times, words and colours match the apps. */
'use strict';

const Halo = (window.Halo = {});

/* ---------- Places ---------- */

// Time zone and country for each city in Sources/Shared/WorldCities.swift (by id).
Halo.ZONES = {
  abuDhabi: ['Asia/Dubai', 'AE'], amman: ['Asia/Amman', 'JO'], baghdad: ['Asia/Baghdad', 'IQ'],
  beirut: ['Asia/Beirut', 'LB'], damascus: ['Asia/Damascus', 'SY'], doha: ['Asia/Qatar', 'QA'],
  dubai: ['Asia/Dubai', 'AE'], istanbul: ['Europe/Istanbul', 'TR'], jeddah: ['Asia/Riyadh', 'SA'],
  jerusalem: ['Asia/Jerusalem', 'PS'], kuwaitCity: ['Asia/Kuwait', 'KW'], madinah: ['Asia/Riyadh', 'SA'],
  makkah: ['Asia/Riyadh', 'SA'], manama: ['Asia/Bahrain', 'BH'], muscat: ['Asia/Muscat', 'OM'],
  riyadh: ['Asia/Riyadh', 'SA'], tehran: ['Asia/Tehran', 'IR'],
  alexandria: ['Africa/Cairo', 'EG'], algiers: ['Africa/Algiers', 'DZ'], cairo: ['Africa/Cairo', 'EG'],
  capeTown: ['Africa/Johannesburg', 'ZA'], casablanca: ['Africa/Casablanca', 'MA'], dakar: ['Africa/Dakar', 'SN'],
  johannesburg: ['Africa/Johannesburg', 'ZA'], lagos: ['Africa/Lagos', 'NG'], marrakesh: ['Africa/Casablanca', 'MA'],
  nairobi: ['Africa/Nairobi', 'KE'], tunis: ['Africa/Tunis', 'TN'],
  agra: ['Asia/Kolkata', 'IN'], bangkok: ['Asia/Bangkok', 'TH'], beijing: ['Asia/Shanghai', 'CN'],
  colombo: ['Asia/Colombo', 'LK'], delhi: ['Asia/Kolkata', 'IN'], dhaka: ['Asia/Dhaka', 'BD'],
  hoChiMinh: ['Asia/Ho_Chi_Minh', 'VN'], hongKong: ['Asia/Hong_Kong', 'HK'], hyderabad: ['Asia/Kolkata', 'IN'],
  islamabad: ['Asia/Karachi', 'PK'], jakarta: ['Asia/Jakarta', 'ID'], karachi: ['Asia/Karachi', 'PK'],
  kolkata: ['Asia/Kolkata', 'IN'], kualaLumpur: ['Asia/Kuala_Lumpur', 'MY'], lahore: ['Asia/Karachi', 'PK'],
  mumbai: ['Asia/Kolkata', 'IN'], osaka: ['Asia/Tokyo', 'JP'], samarkand: ['Asia/Samarkand', 'UZ'],
  seoul: ['Asia/Seoul', 'KR'], shanghai: ['Asia/Shanghai', 'CN'], singapore: ['Asia/Singapore', 'SG'],
  taipei: ['Asia/Taipei', 'TW'], tokyo: ['Asia/Tokyo', 'JP'],
  amsterdam: ['Europe/Amsterdam', 'NL'], athens: ['Europe/Athens', 'GR'], barcelona: ['Europe/Madrid', 'ES'],
  berlin: ['Europe/Berlin', 'DE'], birmingham: ['Europe/London', 'GB'], brussels: ['Europe/Brussels', 'BE'],
  budapest: ['Europe/Budapest', 'HU'], cologne: ['Europe/Berlin', 'DE'], copenhagen: ['Europe/Copenhagen', 'DK'],
  dublin: ['Europe/Dublin', 'IE'], edinburgh: ['Europe/London', 'GB'], kyiv: ['Europe/Kyiv', 'UA'],
  lisbon: ['Europe/Lisbon', 'PT'], london: ['Europe/London', 'GB'], madrid: ['Europe/Madrid', 'ES'],
  manchester: ['Europe/London', 'GB'], milan: ['Europe/Rome', 'IT'], moscow: ['Europe/Moscow', 'RU'],
  munich: ['Europe/Berlin', 'DE'], paris: ['Europe/Paris', 'FR'], prague: ['Europe/Prague', 'CZ'],
  rome: ['Europe/Rome', 'IT'], sarajevo: ['Europe/Sarajevo', 'BA'], stockholm: ['Europe/Stockholm', 'SE'],
  venice: ['Europe/Rome', 'IT'], vienna: ['Europe/Vienna', 'AT'], warsaw: ['Europe/Warsaw', 'PL'],
  atlanta: ['America/New_York', 'US'], boston: ['America/New_York', 'US'], chicago: ['America/Chicago', 'US'],
  dallas: ['America/Chicago', 'US'], detroit: ['America/Detroit', 'US'], houston: ['America/Chicago', 'US'],
  lasVegas: ['America/Los_Angeles', 'US'], losAngeles: ['America/Los_Angeles', 'US'],
  mexicoCity: ['America/Mexico_City', 'MX'], miami: ['America/New_York', 'US'],
  minneapolis: ['America/Chicago', 'US'], montreal: ['America/Toronto', 'CA'], newYork: ['America/New_York', 'US'],
  ottawa: ['America/Toronto', 'CA'], philadelphia: ['America/New_York', 'US'],
  sanFrancisco: ['America/Los_Angeles', 'US'], seattle: ['America/Los_Angeles', 'US'],
  stLouis: ['America/Chicago', 'US'], toronto: ['America/Toronto', 'CA'], vancouver: ['America/Vancouver', 'CA'],
  washington: ['America/New_York', 'US'],
  buenosAires: ['America/Argentina/Buenos_Aires', 'AR'], rio: ['America/Sao_Paulo', 'BR'],
  santiago: ['America/Santiago', 'CL'], saoPaulo: ['America/Sao_Paulo', 'BR'],
  auckland: ['Pacific/Auckland', 'NZ'], melbourne: ['Australia/Melbourne', 'AU'], sydney: ['Australia/Sydney', 'AU'],
};

Halo.cities = [];
Halo.loadCities = async function () {
  const r = await fetch('site/skylines/cities.json');
  const j = await r.json();
  Halo.cities = j.cities.map((c) => ({ ...c, tz: (Halo.ZONES[c.id] || [])[0], cc: (Halo.ZONES[c.id] || [])[1] }));
  return Halo.cities;
};
Halo.city = (id) => Halo.cities.find((c) => c.id === id);

// CitySkylines.swift: City.near — the skyline of a known city within 70 km.
Halo.near = function (lat, lon) {
  let best = null;
  for (const c of Halo.cities) {
    const dLat = lat - c.lat, dLon = (lon - c.lon) * Math.cos((lat * Math.PI) / 180);
    const km = 111 * Math.hypot(dLat, dLon);
    if (km < 70 && (!best || km < best[1])) best = [c, km];
  }
  return best && best[0];
};

/* ---------- Methods (PrayerModel.swift: MethodChoice) ---------- */

Halo.METHODS = [
  ['auto', 'Automatic (by region)'],
  ['MuslimWorldLeague', 'Muslim World League', 'MWL'],
  ['NorthAmerica', 'ISNA (North America)', 'ISNA'],
  ['UmmAlQura', 'Umm al-Qura (Makkah)', 'Umm al-Qura'],
  ['Egyptian', 'Egyptian General Authority', 'Egyptian'],
  ['Karachi', 'University of Islamic Sciences, Karachi', 'Karachi'],
  ['Dubai', 'Dubai', 'Dubai'],
  ['Kuwait', 'Kuwait', 'Kuwait'],
  ['Qatar', 'Qatar', 'Qatar'],
  ['Singapore', 'Singapore / MUIS', 'MUIS'],
  ['Turkey', 'Diyanet (Turkey)', 'Diyanet'],
  ['Tehran', 'Institute of Geophysics, Tehran', 'Tehran'],
  ['MoonsightingCommittee', 'Moonsighting Committee', 'Moonsighting'],
];
Halo.recommended = function (cc) {
  switch ((cc || '').toUpperCase()) {
    case 'US': case 'CA': return 'NorthAmerica';
    case 'SA': case 'YE': case 'BH': case 'OM': return 'UmmAlQura';
    case 'EG': case 'SY': case 'IQ': case 'LB': case 'JO': case 'PS': case 'LY': case 'SD': case 'DZ': case 'MA': case 'TN': return 'Egyptian';
    case 'PK': case 'IN': case 'BD': case 'AF': case 'NP': case 'LK': return 'Karachi';
    case 'AE': return 'Dubai';
    case 'KW': return 'Kuwait';
    case 'QA': return 'Qatar';
    case 'SG': case 'MY': case 'ID': case 'BN': return 'Singapore';
    case 'TR': return 'Turkey';
    case 'IR': return 'Tehran';
    case 'GB': case 'IE': return 'MoonsightingCommittee';
    default: return 'MuslimWorldLeague';
  }
};

/* ---------- Clock and store ---------- */

const listeners = new Set();
const S = (Halo.state = {
  place: null,          // { name, lat, lon, tz, cc, city }
  method: 'auto',
  madhab: 'shafi',
  offset: 0,            // ms added to the real clock (the arrival demo moves it)
  skyline: 'auto',      // 'auto' | 'default' | city id
});
Halo.now = () => new Date(Date.now() + S.offset);
Halo.on = (f) => (listeners.add(f), () => listeners.delete(f));
Halo.emit = (what) => listeners.forEach((f) => f(what));

Halo.set = function (patch) {
  Object.assign(S, patch);
  Halo.recompute();
  Halo.emit('place');
};

Halo.resolvedMethod = () => (S.method === 'auto' ? Halo.recommended(S.place && S.place.cc) : S.method);
Halo.methodLabel = (id) => (Halo.METHODS.find((m) => m[0] === id) || [])[1];
Halo.methodShort = (id) => (Halo.METHODS.find((m) => m[0] === id) || [])[2];

/* ---------- Day schedule (PrayerModel.swift: DaySchedule) ---------- */

const KINDS = ['fajr', 'sunrise', 'dhuhr', 'asr', 'maghrib', 'isha'];
Halo.KINDS = KINDS;
Halo.PRAYERS = ['fajr', 'dhuhr', 'asr', 'maghrib', 'isha'];
Halo.TITLE = { fajr: 'Fajr', sunrise: 'Sunrise', dhuhr: 'Dhuhr', asr: 'Asr', maghrib: 'Maghrib', isha: 'Isha' };
Halo.windowTitle = (k) => (k === 'sunrise' ? 'Duha' : Halo.TITLE[k]);

// The calendar date (y, m, d) at instant t in a zone.
function ymd(t, tz) {
  const p = new Intl.DateTimeFormat('en-CA', { timeZone: tz, year: 'numeric', month: '2-digit', day: '2-digit' }).format(t);
  const [y, m, d] = p.split('-').map(Number);
  return [y, m, d];
}

function params() {
  const m = Halo.resolvedMethod();
  const p = adhan.CalculationMethod[m]();
  p.madhab = S.madhab === 'hanafi' ? adhan.Madhab.Hanafi : adhan.Madhab.Shafi;
  return p;
}

function times(y, m, d) {
  const c = new adhan.Coordinates(S.place.lat, S.place.lon);
  const p = params();
  p.highLatitudeRule = adhan.HighLatitudeRule.recommended(c);
  // adhan reads the date's local Y/M/D; build one that carries the place's date.
  const pt = new adhan.PrayerTimes(c, new Date(y, m - 1, d, 12), p);
  return pt;
}

function shift(y, m, d, by) {
  const t = new Date(Date.UTC(y, m - 1, d + by, 12));
  return [t.getUTCFullYear(), t.getUTCMonth() + 1, t.getUTCDate()];
}

Halo.schedule = function (at) {
  const [y, m, d] = ymd(at, S.place.tz);
  const p = times(y, m, d);
  const before = times(...shift(y, m, d, -1));
  const after = times(...shift(y, m, d, 1));
  const sun = new adhan.SunnahTimes(p);
  const sunBefore = new adhan.SunnahTimes(before);
  const s = {
    key: `${y}-${m}-${d}`,
    day: Math.floor(Date.UTC(y, m - 1, d) / 86400000),
    times: {}, lastThird: sun.lastThirdOfTheNight, midnight: sun.middleOfTheNight,
    lastIsha: before.isha, lastMidnight: sunBefore.middleOfTheNight, nextFajr: after.fajr,
    tomorrow: {},
  };
  for (const k of KINDS) { s.times[k] = p[k]; s.tomorrow[k] = after[k]; }
  return s;
};

// The time of a card or marker: lastThird is the one that ends at today's Fajr.
Halo.markerTime = function (d, m) {
  if (m === 'lastThird') return d.lastThird ? new Date(d.lastThird.getTime() - 86400000) : null;
  if (m === 'midnight') return d.midnight;
  return d.times[m];
};

Halo.window = function (d, t) {
  const T = d.times;
  if (t < T.fajr) return night(t, d.lastIsha, d.lastMidnight, T.fajr);
  for (let i = KINDS.length - 2; i >= 0; i--) {
    const k = KINDS[i], n = KINDS[i + 1];
    if (T[k] <= t && t < T[n]) return win(k, T[k], T[n]);
  }
  return night(t, T.isha, d.midnight, d.nextFajr);
};
function win(kind, start, end, waiting = false) {
  return { kind, start, end, isWaiting: waiting, title: waiting ? Halo.TITLE[kind] : Halo.windowTitle(kind) };
}
function night(t, isha, midnight, fajr) {
  if (!midnight || midnight <= isha) return win('isha', isha, fajr);
  return t < midnight ? win('isha', isha, midnight) : win('fajr', midnight, fajr, true);
}
Halo.progress = (w, t) => Math.min(1, Math.max(0, (t - w.start) / Math.max(1000, w.end - w.start)));

let today = null;
Halo.today = () => {
  const now = Halo.now();
  if (!today || ymd(now, S.place.tz).join('-') !== today.key) today = Halo.schedule(now);
  return today;
};
Halo.recompute = () => { today = null; };

// The next prayers between two instants (PrayerStore.prayers(from:to:)).
Halo.prayersBetween = function (a, b) {
  const d = Halo.today(), out = [];
  for (const src of [d.times, d.tomorrow]) for (const k of Halo.PRAYERS) if (src[k] > a && src[k] < b) out.push({ kind: k, time: src[k] });
  return out;
};

/* ---------- Words ---------- */

// TimeSpan.swift
Halo.span = function (ms) {
  const s = Math.max(0, Math.floor(ms / 1000)), h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60);
  if (s < 60) return `${s}s`;
  return h === 0 ? `${m}m` : m === 0 ? `${h}h` : `${h}h ${m}m`;
};
const fmt = {};
function formatter(kind) {
  const tz = S.place.tz, key = kind + tz;
  if (!fmt[key]) {
    fmt[key] = kind === 'short'
      ? new Intl.DateTimeFormat('en-US', { timeZone: tz, hour: 'numeric', minute: '2-digit', hour12: true })
      : kind === 'day'
        ? new Intl.DateTimeFormat('en-US', { timeZone: tz, weekday: 'short', hour: 'numeric', minute: '2-digit' })
        : new Intl.DateTimeFormat('en-US', { timeZone: tz, hour: 'numeric', minute: '2-digit' });
  }
  return fmt[key];
}
Halo.time = (t) => formatter('long').format(t);                                   // "5:42 PM"
Halo.shortTime = (t) => formatter('short').format(t).replace(/\s?[AP]M$/, '');    // "5:42"
Halo.menuClock = (t) => formatter('day').format(t).replace(',', '');              // "Mon 5:42 PM"

/* ---------- Colour (Theme.swift) ---------- */

const hex = (h) => [((h >> 16) & 255) / 255, ((h >> 8) & 255) / 255, (h & 255) / 255];
Halo.hex = hex;
const lin = (c) => (c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4));
const gam = (c) => { c = Math.min(1, Math.max(0, c)); return c <= 0.0031308 ? c * 12.92 : 1.055 * Math.pow(c, 1 / 2.4) - 0.055; };

// RGB.blend: weighted OKLab average.
function blend(parts) {
  const total = parts.reduce((a, p) => a + p[1], 0);
  let l = 0, m = 0, s = 0;
  for (const [c, w0] of parts) {
    const r = lin(c[0]), g = lin(c[1]), b = lin(c[2]), w = w0 / total;
    l += w * Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
    m += w * Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
    s += w * Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
  }
  l = l * l * l; m = m * m * m; s = s * s * s;
  return [gam(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
    gam(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
    gam(-0.0041960863 * l - 0.7034186147 * m + 1.707614701 * s)];
}
Halo.mixRGB = (a, b, t) => [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t];
Halo.css = (c, a = 1) => `rgba(${Math.round(c[0] * 255)},${Math.round(c[1] * 255)},${Math.round(c[2] * 255)},${a})`;

function P(top, bottom, glow, accent, hills, haze, stars) {
  return { skyTop: hex(top), skyBottom: hex(bottom), glow: hex(glow), accent: hex(accent), hills: hills.map(hex), haze: hex(haze), stars };
}
const PAL = (Halo.PAL = {
  deepNight: P(0x05061a, 0x1e1b45, 0x9c8fd9, 0xb3a8ec, [0x2a2556, 0x1f1b45, 0x161334, 0x0d0b22], 0x37306a, 0.9),
  fajr: P(0x1a1840, 0x6e4469, 0xe6a3b8, 0xebb0c6, [0x4e3466, 0x3d2856, 0x2c1d44, 0x1c1230], 0x6e4675, 0.4),
  sunrise: P(0x2b2a57, 0x9e6560, 0xf5c59a, 0xf2be95, [0x6e4456, 0x553449, 0x3d263b, 0x27182a], 0x8a5862, 0),
  morning: P(0x245866, 0x6f9488, 0xf3ebc9, 0xaee0cf, [0x43706a, 0x335a55, 0x244441, 0x162e2c], 0x5e8780, 0),
  dhuhr: P(0x205b60, 0x72978a, 0xf6f0d0, 0xb2e6d3, [0x3f7065, 0x2f5a51, 0x21443d, 0x142e29], 0x5e8a7f, 0),
  asr: P(0x5e3520, 0xa8774a, 0xf5d78e, 0xf2cd86, [0x7a4e2e, 0x613d24, 0x472c1b, 0x2e1c12], 0x8e6040, 0),
  maghrib: P(0x26163c, 0x86403a, 0xefa06c, 0xf2a684, [0x5a2838, 0x451f30, 0x321726, 0x200e19], 0x6e3440, 0.2),
  isha: P(0x060919, 0x1a2149, 0x9fb0ee, 0xb2bef2, [0x222851, 0x191e42, 0x121632, 0x0b0e22], 0x2d3566, 1),
  niyyah: P(0x260d08, 0x98431a, 0xffb05a, 0xff8024, [0x5e2a17, 0x451d10, 0x2f140c, 0x1d0c08], 0x7f3b1c, 0.1),
  asleep: P(0x0b0708, 0x2e1c19, 0x98522e, 0xff8024, [0x291a17, 0x1d1210, 0x150d0b, 0x0e0807], 0x35211b, 0.5),
});
Halo.LAVA_RIM = '#FFB347'; Halo.LAVA_CORE = '#FF7216'; Halo.AMBER = '#FF8024';

Halo.paletteBlend = function (parts) {
  parts = parts.filter((p) => p[1] > 0.0005);
  const total = parts.reduce((a, p) => a + p[1], 0);
  const color = (k) => blend(parts.map((p) => [p[0][k], p[1]]));
  return {
    skyTop: color('skyTop'), skyBottom: color('skyBottom'), glow: color('glow'), accent: color('accent'),
    hills: [0, 1, 2, 3].map((i) => blend(parts.map((p) => [p[0].hills[i], p[1]]))),
    haze: color('haze'), stars: parts.reduce((a, p) => a + p[0].stars * p[1], 0) / total,
  };
};
Halo.paletteMix = (a, b, t) => (t <= 0 ? a : t >= 1 ? b : Halo.paletteBlend([[a, 1 - t], [b, t]]));
Halo.niyyahPalette = (warmth) => Halo.paletteMix(PAL.asleep, PAL.niyyah, warmth);

// SunPath.fraction: the day as a turn, noon at one half.
Halo.fraction = (t, noon) => { const f = (t - noon) / 86400000 + 0.5; return f - Math.floor(f); };
Halo.dateAt = (f, noon) => new Date(noon.getTime() + (f - 0.5) * 86400000);

// Palette.at
Halo.paletteAt = function (t, d) {
  const T = d.times, noon = T.dhuhr;
  const keyed = [[T.fajr, PAL.fajr], [T.sunrise, PAL.sunrise], [new Date(T.sunrise.getTime() + 50 * 60000), PAL.morning],
    [T.dhuhr, PAL.dhuhr], [T.asr, PAL.asr], [T.maghrib, PAL.maghrib], [T.isha, PAL.isha]];
  const lt = Halo.markerTime(d, 'lastThird');
  if (lt) keyed.push([lt, PAL.deepNight]);
  const keys = keyed.map(([k, p]) => [Halo.fraction(k, noon), p]).sort((a, b) => a[0] - b[0]);
  const f = Halo.fraction(t, noon), n = keys.length;
  let after = keys.findIndex((k) => k[0] > f); if (after < 0) after = 0;
  const a = keys[(after - 1 + n) % n], b = keys[after];
  let span = b[0] - a[0]; if (span <= 0) span += 1;
  let pos = f - a[0]; if (pos < 0) pos += 1;
  const bl = Math.min(0.028, span * 0.6);
  if (pos <= span - bl) return a[1];
  const x = Math.min(1, Math.max(0, (pos - (span - bl)) / bl));
  return Halo.paletteMix(a[1], b[1], x * x * (3 - 2 * x));
};

// Palette.light(for:): dimmer while only waiting for Fajr.
Halo.light = (p, w) => (w && w.isWaiting ? Halo.mixRGB(p.accent, hex(0x05061a), 0.45) : p.accent);

// MoonPhase.fraction
Halo.moonPhase = (t) => { const f = (t - 947182440000) / (29.530588853 * 86400000); return f - Math.floor(f); };

/* ---------- Seeded random (SkyBackground.swift: SeededRandom) ---------- */

Halo.Random = class {
  constructor(seed) {
    const M = (1n << 64n) - 1n;
    let z = (BigInt(seed) + 0x9e3779b97f4a7c15n) & M;
    z = ((z ^ (z >> 30n)) * 0xbf58476d1ce4e5b9n) & M;
    z = ((z ^ (z >> 27n)) * 0x94d049bb133111ebn) & M;
    this.s = z ^ (z >> 31n);
  }
  next() {
    this.s = (this.s * 6364136223846793005n + 1442695040888963407n) & ((1n << 64n) - 1n);
    return Number(this.s >> 11n) / 9007199254740992;
  }
  range(a, b) { return a + (b - a) * this.next(); }
  chance(p) { return this.next() < p; }
};

/* ---------- Motion (Theme.swift: Motion) ---------- */

Halo.ease = (x) => { // cubic-bezier(.4,0,.2,1)
  if (x <= 0) return 0; if (x >= 1) return 1;
  let lo = 0, hi = 1, t = x;
  for (let i = 0; i < 20; i++) {
    t = (lo + hi) / 2;
    const bx = 3 * (1 - t) * (1 - t) * t * 0.4 + 3 * (1 - t) * t * t * 0.2 + t * t * t;
    if (bx < x) lo = t; else hi = t;
  }
  return 3 * (1 - t) * t * t * 1 + t * t * t; // y control points 0 and 1
};
Halo.smoothstep = (a, b, x) => { const t = Math.min(1, Math.max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t); };
Halo.clamp = (x, a = 0, b = 1) => Math.min(b, Math.max(a, x));

// An animated number that eases to its target like a SwiftUI animation.
Halo.Tween = class {
  constructor(v) { this.from = v; this.to = v; this.t0 = 0; this.dur = 0; }
  set(v, dur = 0.35, now = performance.now()) {
    if (v === this.to) return;
    this.from = this.get(now); this.to = v; this.t0 = now; this.dur = dur * 1000;
  }
  jump(v) { this.from = this.to = v; this.dur = 0; }
  get(now = performance.now()) {
    if (!this.dur) return this.to;
    const x = (now - this.t0) / this.dur;
    if (x >= 1) { this.dur = 0; return this.to; }
    return this.from + (this.to - this.from) * Halo.ease(x);
  }
  get moving() { return this.dur > 0; }
};

// Critically damped glide (ScrubModel.glide / NiyyahModel level).
Halo.Spring = class {
  constructor(v, time = 0.2) { this.v = v; this.vel = 0; this.time = time; }
  step(goal, dt, time = this.time) {
    const w = 2 / time, decay = Math.exp(-w * dt), gap = this.v - goal, push = (this.vel + w * gap) * dt;
    this.vel = (this.vel - w * push) * decay;
    this.v = goal + (gap + push) * decay;
    return this.v;
  }
};

/* ---------- Feel: sound for the haptics a browser can't give ---------- */

let audio = null;
Halo.feel = {
  on: false,
  ctx() {
    if (!audio) { try { audio = new (window.AudioContext || window.webkitAudioContext)(); } catch (e) { audio = null; } }
    if (audio && audio.state === 'suspended') audio.resume();
    return audio;
  },
  // A short click: a tiny noise burst through a band-pass, like a detent.
  click(strength = 0.5, pitch = 2400, len = 0.012) {
    if (navigator.vibrate && Halo.touch && (!navigator.userActivation || navigator.userActivation.hasBeenActive)) try { navigator.vibrate(Math.max(4, Math.round(strength * 14))); } catch (e) {}
    if (!this.on) return;
    const a = this.ctx(); if (!a) return;
    const n = Math.floor(a.sampleRate * len), buf = a.createBuffer(1, n, a.sampleRate), ch = buf.getChannelData(0);
    for (let i = 0; i < n; i++) ch[i] = (Math.random() * 2 - 1) * Math.pow(1 - i / n, 3);
    const src = a.createBufferSource(); src.buffer = buf;
    const f = a.createBiquadFilter(); f.type = 'bandpass'; f.frequency.value = pitch; f.Q.value = 2.2;
    const g = a.createGain(); g.gain.value = 0.55 * strength;
    src.connect(f).connect(g).connect(a.destination); src.start();
  },
  thud(strength = 0.7) { this.click(strength, 380, 0.05); },
};

Halo.touch = window.matchMedia && matchMedia('(hover: none)').matches;
/* ---------- Reduced motion ---------- */
Halo.reduced = window.matchMedia && matchMedia('(prefers-reduced-motion: reduce)').matches;

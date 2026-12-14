# Halo for iPhone

The Mac's open notch, grown from the Dynamic Island. Everything that isn't light is black or
glass; the hour's sky is the only colour.

- **The notch**: the current prayer and the time left in it, the sun's path over today's city
  (drag it to scrub the day, hold a card to send the sun there), and seven prayer cards. The
  Prayer | Niyyah switch sits beside the island, the place on the other side.
- **Closed styles**: tap the island, swipe the notch up, or scroll, and it closes into the island
  as **Detailed** (name and time left in wings, a bar under the island), **Minimal** (one line of
  light traced around the island) or **Tiny** (one capsule of light beside it). A prayer's arrival
  opens it for 9 s.
- **Niyyah**: drag the sun for the length, type what the time is for, hold the card to begin.
- **Sunnah**: the week as seven rings, then a full-width row for each of today's sunnah prayers, no
  streaks. ⓘ opens why each matters (Quran and hadith, with sources); hold a row for its own.
- **Tasbih**: Water that takes the colours of the day, iridescent Liquid Glass under a night sky,
  Ember as molten glass, one large olive, lote or date palm in white silhouette whose leaves come
  off the branch with each count while it grows fuller, a stalk of wheat that fills a grain at a time
  (Quran 48:29), or the real moon waxing to full. The liquid leans and sloshes as you tilt.
- **Qibla**: a drop of liquid, or a lens of clear glass (Glass.metal), that stretches towards Makkah and warms as you face it.
- **Reminders**: Halo's soft signal 10 and 5 minutes before a prayer's time ends; optionally a
  note when a prayer begins.
- **Widgets and Live Activity**: the current prayer on the home and Lock Screen, the Mac's Sunnah
  widget, and a Live Activity drawn in the chosen island style, with a running niyyah alongside.

Launch arguments for checking: `-HaloTab today|niyyah|tasbih|qibla|sunnah`,
`-HaloStyle detailed|minimal|tiny`, `-HaloSettings YES`,
`-HaloTasbih water|frosted|ember|olive|palm|sidr|wheat|moon`, `-HaloDemoTaps N`, `-HaloAutoTap N`
(counts on, for recording), `-HaloQibla liquid|glass`, `-HaloQiblaTurn <degrees>`,
`-HaloQiblaSweep <degrees>`, `-HaloNiyyah <minutes elapsed>`, `-HaloArrival YES`.

## Run

The glass is a Metal shader, so Xcode needs Apple's Metal Toolchain once:
`xcodebuild -downloadComponent MetalToolchain`.

```sh
brew install xcodegen   # once
cd ios && xcodegen && open HaloPhone.xcodeproj
```

Pick your team under Signing & Capabilities for HaloPhone and HaloPhoneWidgets, then run on an
iPhone or a simulator. The compass and haptics need a real iPhone.

The shared code lives in `../Sources/Shared` and `../Sources/HaloWidget`; this folder only adds
the iPhone app, its widgets, and nothing the Mac app builds.

## Credits

The moon is NASA's public-domain LROC colour map, made greyscale and cut to the near side:
NASA's Scientific Visualization Studio, CGI Moon Kit, https://svs.gsfc.nasa.gov/4720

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
- **Sunnah**: today's sunnah prayers as the Mac widget's cards, the week underneath, no streaks.
  ⓘ opens why each matters (Quran and hadith, with sources); hold a card for its own.
- **Tasbih**: frosted Water that takes the colours of the day, Ember that grows into a fire, an
  olive, date palm or sidr tree that grows and drops a leaf of light with each count, wheat
  (seven ears, Quran 2:261), or the moon waxing to full. The liquid leans and sloshes as you tilt.
- **Qibla**: a halo with one bead; ticks come closer as you turn, and the whole ring lights when
  you face it.
- **Reminders**: Halo's soft signal 10 and 5 minutes before a prayer's time ends; optionally a
  note when a prayer begins.
- **Widgets and Live Activity**: the current prayer on the home and Lock Screen, the Mac's Sunnah
  widget, and a Live Activity drawn in the chosen island style, with a running niyyah alongside.

Launch arguments for checking: `-HaloClosed YES`, `-HaloStyle detailed|minimal|tiny`,
`-HaloScroll sunnah|tasbih|qibla|halo`, `-HaloTasbih classic|ember|olive|palm|sidr|wheat|moon`,
`-HaloDemoTaps N`, `-HaloSide niyyah`, `-HaloNiyyah <minutes elapsed>`, `-HaloArrival YES`.

## Run

```sh
brew install xcodegen   # once
cd ios && xcodegen && open HaloPhone.xcodeproj
```

Pick your team under Signing & Capabilities for HaloPhone and HaloPhoneWidgets, then run on an
iPhone or a simulator. The compass and haptics need a real iPhone.

The shared code lives in `../Sources/Shared` and `../Sources/HaloWidget`; this folder only adds
the iPhone app, its widgets, and nothing the Mac app builds.

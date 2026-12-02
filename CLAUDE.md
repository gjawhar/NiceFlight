# Nice Flight! — DLG flight celebration widget for FrSky Ethos

Sister project to Throw Trainer (`~/Developer/ThrowTrainer`) and DLG Poker
(`~/Developer/DLGPoker`). **Read Throw Trainer's CLAUDE.md "Hard-won Ethos-Lua
facts" before touching file I/O, sources or events** — every rule there
applies here and the code was lifted from it (numeric `f:read(N)` only, logic
switches read +-100, `age()` is -1 when nothing was received, touch acts on
TOUCH_END only, FS1-4 are category 12, pcall every entry point).

The spec is the two approved mockups in `mockup/`. Do not redesign screens
without the pilot; change the mockup first.

## Layout

```
NiceFlt/            -> scripts/NiceFlt/ on the radio (widget key "niceflt")
  main.lua          glue, pcall-wrapped entry points, 1 Hz repaint gate
  core.lua          storage, sources, flight state machine, climbs, badges
  draw.lua          every lcd.* call: key row, values, pills, chips, graph, icons
  screen.lua        Live / Idle / Recap / History / Badges + keys and events
  config.lua        native settings form
  icons/*.png       24 px badge icons (tools/make_icons.py, original art)
  Files/            flights.csv badges.csv config.csv diag.csv (never ship data)
harness/            python3 harness/run.py  -- run before every deploy
                    python3 harness/render.py -- the widget's REAL paint calls as SVG
                    (harness/out/index.html); look at it after any layout change,
                    it caught the graph losing its launch peak on day one
tools/              make_icons.py, deploy_sim.sh
mockup/             the approved spec
```

## Stats screen (1.1.0)

`core.stats()` reads flights.csv and badges.csv whole and caches on
`S.dataRev` (bumped by loadFlights and closeFlight) plus units and climb
size. Thermal hit = `core.isThermal(launchFt, maxFt)`: max - launch >= the
CFG climb size, judged at viewing time from the stored numbers. Badges per
plane are one pill per family with that plane's best (`statsBadgeLabel`:
records read "Record 832 ft", not "New record"). The Flying table is painted
BEFORE the key row so `V.statsFit` is known when keysFor() decides whether
the DOWN key (scroll one plane, wrapping; rotary goes both ways) is shown;
the footer then says "1-6 of 9 planes - DOWN for more". No title line: the
pilot wanted the rows, the thermal definition lives on the bottom line. The idle screen's
second text line is today's version of the same measures (today() carries
launchSum / durSum / thermals, tallied from the ROUNDED values as stored).
Mockup: `mockup/stats_screen.html` (numbers from the pilot's real flights).

## Decisions that are easy to get wrong

- **Internal altitude is always feet.** The sensor's unit is detected once
  (`S.sensorUnit`) and converted. Display and every ladder use `cfg.units`.
  Metric ladders are separate round ladders (`LADDERS.m`), never converted
  feet, and badge rows carry their unit system so the two never mix.
- **Flight start** = flight mode leaves Launch (2) after having entered it.
  **Launch height** = running max until 3 s after leaving Launch/Zoom (10 s
  cap). **Flight end** = Landing mode (4) held 2 whole seconds AND altitude
  under `cfg.landAlt` (or telemetry lost); OR the next launch (ends at the
  last sample above 20 ft); OR 20 s on the ground.
- A "flight" that never reached 25 ft is a fumble: not logged, not a throw.
- **Nice** = beat `niceHeight` OR `niceTimeMin` OR earned any badge.
- `os.time()` is whole seconds. Anything timed is in whole seconds on purpose.
- **Climbs**: one online reversal detector at min(climb size, yo-yo floor);
  coarser views re-run `zigzag()` over the pivots. Yo-yo/Rebound/Save use the
  fixed ladder floors, the climb COUNT and graph use `cfg.climb` (default 50 ft /
  15 m since 2026-09-17; the graph still keeps at most six reversals, smallest
  dropped first, the count is uncapped).
- **badges.csv is append-only** (`sys,fam,kind,val,exact,ts,model,extra,seed`).
  Tallies are row counts; records and bests are derived at load. Only
  purgeSeed/erase rewrite it.
- The recap and the live pill show ONE pill per family (`core.displayBadges`);
  all rungs are still recorded.
- Mid-flight alert: one vibration per second at most, no sound (the vario owns
  audio). `cfg.alerts = 0` silences the landing alert, the vibration AND the
  pill.
- Records start at a floor (400 ft / 10 min), so the first flight over the
  floor is a record.
- Sample data (`seed = 1`) is purged the moment a flight passes 25 ft.
- Paint is gated to 1 Hz + input (`screen.needsPaint`): the recap graph is a
  few hundred `drawLine` calls.

## Release ZIP: FrSky Suite needs a manifest

`python3 tools/make_zip.py` builds and validates it. FrSky Suite's Lua
installer (rules read out of the 2.0.1 app code, 2026-09-30) refuses a ZIP
without `ethos_lua_manifest.json` at the ZIP ROOT ("JSON is missing" is what
a pilot sees). manifestVersion 1, name, key, version, folder, files (globs
allowed, must include main.lua), optional introduction and releaseNotes. It
installs to scripts/<folder>/ and strips a leading "<folder>/" from each
path, so the app folder sits at the ZIP root, NOT under `scripts/` (the
0.1.8 ZIP had the old `scripts/NiceFlt/` shape and could not be installed
that way). Only listed files are written and nothing is deleted, so
Files/*.csv survive an upgrade. Never list a data file in `files`.

## Simulator time scale

`cfg.timeScale` (CFG > Data, 1/4/8/16) multiplies the FLIGHT clock only
(`clock()` in core.lua); timestamps, the day boundary and the landing alert
delay stay on real time. Ignored when `system.getVersion().simulation ==
false`. Because os.time() is whole seconds the flight clock then moves N
seconds per step, so anything timed must tolerate a step > 1 (`sampleFlight`
gets `dt`). The macros keep launch hold, Zoom exit, brake and landing tail
in REAL seconds, since the model's own logic runs in real time.

There is deliberately no `configure` callback in main.lua: Ethos opens it
the moment the widget is added, which looked like the app launching on CFG
(FEEDBACK.md #1).

## Real-flight tooling

- `harness/replay.py <logs>` replays Ethos log CSVs through the real core
  (flight mode derived from the logged MOM_LAUNCH / ZOOM_MODE / LANDING_MODE
  switches). 60 real flights from 2026-09-13..16 segment correctly, including
  hand catches with no brake.
- `tools/make_macros.py <logdir>` builds `sim/NiceSim*/flight.lua`;
  `harness/macro_check.py` runs those files UNMODIFIED against the core with a
  mocked `simulator` namespace and asserts each flight's outcome in sequence.
- Facts read off the pilot's logs: launch button = switch SG (index 6),
  brake = throttle stick (about +1015 off, pulled negative = Landing mode),
  Zoom ends ~1 s after release on an elevator push, Altitude is BLANK while
  the launch button is held (SF11 reset), log rate ~4 Hz, the pilot's launches
  are 85-110 ft. Raw logs stay out of git (`sim/logs/` is ignored).
- UNVERIFIED in the simulator: `simulator.setSwitch(6, +-100)` and
  `simulator.setAnalog(1|2, -100..100)` argument scales. The macros pcall
  them and print a prompt to work the control by hand if one fails.

## Not yet verified on hardware

`lcd.loadBitmap` / `lcd.drawBitmap` with PNG alpha (falls back to a lettered
square), `FONT_XXL` / `FONT_STD` availability (falls back down the list),
`system.playTone` from a widget, and the whole thing on a real X14.

## Ethos caps a callback's Lua instructions (1.1.1, 2026-10-14)

Ethos aborts any single callback (paint, wakeup, create...) that runs past
an instruction budget: "Max instructions count reached" (since Ethos 1.5.3).
Measured with a probe widget on the X20RS 26.1.2 simulator (2026-10-14):
a PAINT may run about 33-40k VM instructions; a WAKEUP ran 1.3M without
complaint, so wakeup is effectively uncapped. Ethos 1.6 is likely tighter
(Rotorflight measured ~20k; a pilot's X20 on 1.6 died in Throw Trainer's
paint at ~26k app instructions). Rules here: keep every paint under ~18k
app instructions; never read a file or walk the whole flight log in a
paint (Stats comes from accumulators filled in loadFlights / closeFlight,
badges per plane from applyBadgeRow); heavy geometry goes to wakeup (the
recap graph: paint draws straight segments and sets draw.graphPending,
widgetWakeup calls draw.graphPrepare and invalidates); draw.font caches
the resolved font; paint errors are logged to diag.csv as "painterr". harness/test.lua counts instructions
per screen with debug.sethook (limits are harness counts, which include the
Lua lcd mocks); measure any new screen the same way before it ships.

## Lua RAM (1.1.5, 2026-12-01)

An X20 Pro on 26.2.0 showed "Lua has used too much RAM, it has been killed"
with Throw Trainer and Wingman 3.0 also installed. main.lua now loads the
four modules in the first create (or menu/configure), not at the top: Ethos
runs every main.lua at power-up on every model, so ~250 KB of compiled code
sat in RAM on models without the widget. Files are streamed (`openLines`:
2 KB chunks, lines cut out, the reader and its handle kept between load
wakeups and closed by `closeLoad` on a restart). The Stats accumulators keep
per-plane sums only; a climb-size change sets `S.reloadFlights` and wakeup
reloads the log (core.stats runs in paint). The nice list is cut to
HISTORY_CAP as it grows during a load. flights.csv is trimmed after a load
that counted more than FLIGHT_CAP + 500 lines (`S.trimFlights`). A `mem` diag
row gives Lua RAM once per power-up. Shared rule: BEST_PRACTICES.md 4b.

## create() is capped too: the log loads in wakeup (1.1.4, 2026-11-28)

An X20 Pro on Ethos 26.2.0 logged "Max instructions count reached" and the
widget came up as "Nice Flight! needs a full screen", which main.lua paints
only when create never returned an app. core.init (run from create) read all
of diag.csv just to count it and parsed every flight: 20k instructions at 21
flights, 145k at 500. Now core.init only starts the load (`S.load`) and
`bootLoadStep()` in wakeup runs it LOAD_SLICE (30) lines at a time, under 10k
per wakeup at 1000 flights; row counts use one `gsub` (`countLines`). Flight
detection keeps running during the load (skipping it lost the flight-mode
history and missed the first launch). Anything that reloads directly during
the boot load (erase, seed, purge, units) cancels it and reloads both files.

Paint: seven-segment strokes are three overlapping bands (was 2 px slices,
~290 rectangles on Idle at 800x480; the ends now read rounded rather than
sharply pointed), each string's rectangles are cached (`segRects`), and
bigLayout caches the digit height per canvas size. Idle 800x480: 9.0k ->
3.4k app instructions. The harness
measures create with a 1000-flight log (< 3k) and every load wakeup (< 12k).

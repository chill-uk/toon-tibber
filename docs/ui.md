# Tibber QML development preview

This is an offline UI candidate, not an installation or a working billing
service. It uses QtQuick 2.1 / ES5 and the native App, Screen, Tile, Widget,
FileIO and registry patterns previously exercised by the independent
[toon-ecoflow](https://github.com/chill-uk/toon-ecoflow) app on Toon 1 6.1.8.
The initial Tibber demo registered five tiles on Toon 1, but the thumbnail
previews were blank and the category was General. No proprietary QML or
assets are included; the five picker thumbnails are original small PNGs.

## Features
- Five optional native tiles: current import tariff, today's grid import,
  today's grid export, today's net variable electricity cost, and daily import price graph.
- Select a tile to open the overview; native tile long-press behavior stays
  with the firmware. An optional isolated picker bridge follows the EcoFlow
  pattern to register a dedicated Tibber category and set local PNG previews
  only on matching widget IDs and owner. If unavailable, it falls back to
  General with a native electricity icon. This private firmware interface
  is not guaranteed across firmware versions.
- Prices, Energy and Costs tabs with independent import/export series,
  lighter gridlines, labelled axes and compact daily metric cards. Quarter
  navigation by graph or previous/next buttons. Import or export price bars,
  including negative values and gaps; touch or
  drag to inspect a quarter. Day navigation supports the last seven days,
  today and tomorrow, as supplied by the backend. Both occurrences of a
  repeated local hour show their UTC offset.
- Daily energy, import cost, export revenue and net cost. Partial sums are
  labelled; a net cost is available only when both financial series cover
  all completed quarters. Future and still-open consumption is never final.
- Read-only settings status. No tokens in QML.
- Totals view: current calendar year-to-date and individual months with independent
  import/export/cost/revenue coverage, using the separate [summary publisher](summary.md).
  Prior-year navigation, full five-year history browsing and configuration
  controls remain future work; the bounded snapshots are not databases.

For a deliberately isolated physical Toon 1 trial see [UI demo package](ui-demo.md).

## Desktop preview (no thermostat)
Requires Python 3.9+ with time zone data (Europe/Amsterdam), and a host
Qt 5 Quick runtime with the qmlscene command. On Ubuntu, e.g.:

```sh
sudo apt install qmlscene qml-module-qtquick2 qml-module-qtquick-window2
python3 tools/mock-snapshot.py --output tools/preview/snapshot.json
QML_XHR_ALLOW_FILE_READ=1 QT_SELECT=qt5 qmlscene tools/preview/Main.qml
```

The desktop harness freezes time at the demo fixture's generation timestamp.
The option `--missing` introduces missing prices/energy; `--now EPOCH`
selects a date including DST transitions. All figures are invented, never
Tibber contract rates. The demo generator runs on a development host only;
it does not require Python on Toon. The generated JSON is ignored by git.
The standalone preview is not a native app and is not included in its folder.

## Snapshot contract (version 1)
The [read-only snapshot publisher](snapshot.md) can atomically replace
`/tmp/toon-tibber-live.json` (verify the path is RAM-backed on the target).
No RRD writes, HTTP calls, child processes or history updates from QML.
FileIO reads once at startup and every ten seconds; snapshots older than
180 seconds or more than 30 seconds ahead of the clock are unavailable.
A producer must refresh periodically even when rates are unchanged.
Invalid responses fail closed. Max payload 200,000 characters, max nine days.

```json
{
  "version": 1,
  "mode": "demo",
  "generatedAt": 1798844400,
  "days": [
    {
      "date": "2027-01-02",
      "start": 1798844400,
      "slots": [[60, null, null, 214000, null, null, null]]
    }
  ]
}
```

This is a truncated illustration, **not** a valid complete fixture.
Each day has exactly 92, 96 or 100 consecutive UTC quarter start keys;
a slot's key is day.start + index × 900. Days are contiguous and include
the current day. Offsets are 60 or 120 minutes for the Netherlands, provided
by the producer rather than inferred from the thermostat's system timezone.
Each slot has seven entries:

| Index | Meaning |
|---|---|
| 0 | Local UTC offset minutes |
| 1 | Import Wh |
| 2 | Export Wh |
| 3 | Import microEUR/kWh |
| 4 | Export microEUR/kWh |
| 5 | Import cost microEUR |
| 6 | Export revenue microEUR |

All six numeric samples are signed native RRD integers except that energy
must be nonnegative and INT32_MAX is reserved; use JSON null for missing.
Zero is valid. Costs/revenue may be negative. The display suppresses stale
or conflicting settlement samples when current energy/price does not
reproduce the stored value with existing backend rounding; it never
writes a corrected value. The same 120-second completion grace as the
settlement script is used. Totals exclude future/incomplete quarters.
Net = import cost − export revenue; fixed fees, netting and invoice-specific
rules are not included. Live data, when supplied, is labelled
a variable cost estimate. Demo data always has an explicit DEMO marker.
The host-fixture-tested publisher reads bounded existing RRD ranges and
handles missing samples without zero-filling. It is not automatically
started or deployed; native device validation remains pending.

## Tests
```sh
node tests/test_ui.js
QT_SELECT=qt5 QT_QPA_PLATFORM=xcb QT_QUICK_BACKEND=software xvfb-run -a qmltestrunner -input tests/qml
python3 -m unittest discover -s tests -v
```

The JS fixtures test actual model code and registry functions with synthetic
JSON and mocks; they do not prove native widget registration. The Qt
Quick Test fixture exercises standalone components without private Toon
modules. The separate UI CI workflow runs both suites and uploads three desktop
preview images of the 800×416 content area (the native header is excluded). Actual display size,
dim mode, application discovery, FileIO and native launcher behavior still
require hardware testing on both Toon versions. Use only the reversible UI demo package for device trials.

No installer, automatic service, archive mutation or migration is part of
this preview.

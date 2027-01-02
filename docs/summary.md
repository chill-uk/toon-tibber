# Calendar summaries (development)

The existing daily view uses the bounded live snapshot; this adds a
separate **Totals** view with current calendar year-to-date and individual
months of that year. It reports gross grid import/export, variable import
cost, export revenue and net cost, with independent coverage counts.
No annual netting, standing charges or invoice claims.

## Read-only manual publisher

Rebuild the existing pricing binary using `sh scripts/build-toon1.sh`.
The previous pricing binary does not implement the summary commands.
After hardware-test approval, stage the updated executable and
`scripts/publish-summary.sh` in a temporary directory on the test device.
The script defaults to a dry run:

```sh
sh /tmp/publish-summary.sh --dry-run
```

This does not publish or change the six RRDs. With the verified QML app
installed on a test device, explicitly publish the view:

```sh
sh /tmp/publish-summary.sh --publish
```

This atomically replaces **only** `/tmp/toon-tibber-summary.json` on
tmpfs, using private temporary response files and an exclusive summary
lock. At least 4 MiB free tmpfs space is required. Previous output
remains unchanged on failed reads or validation, and no new persistent
database/configuration is created. The app reads the summary via FileIO
and shows the through-time; it expires after 24 hours. The publication
timestamp is the original scan start. For the first few minutes of the
new month, the current month correctly has zero completed quarters.

## Resource limits and accounting

- All six archives are queried using exclusive `from`, inclusive `to`;
  each chunk has at most 672 quarter-hour slots and stays within a local
  calendar month. Only completed quarters (120-second grace) are queried.
- Current calendar year only. At worst approximately 60 chunks, six HTTP
  requests each. A full year is deliberately **not** fetched every minute.
  One-second pause per chunk, 15-second request timeout, maximum
  256 KiB response, and overall 15-minute scan expiry. Real hardware
  performance is not yet validated. No automatic summary schedule is enabled.
- Uses the existing Amsterdam calendar rules; spring/fall months contain
  4 fewer/more quarters respectively. Sums are signed 64-bit, with no
  intermediate floating-point money calculation.
- Missing samples and inconsistent settlement values are excluded rather
  than zero-filled. Each month retains separate known/expected counts.
  The UI shows partial sums and only shows net cost when both financial
  series cover every completed quarter.
- Prior-year selection, incremental cache/recovery, automatic refresh
  and invoice-specific rules remain future work.

The summary JSON contains version, generatedAt (UTC seconds), year,
through (exclusive UTC epoch), its local offset and ordered months.
Each month has expected quarter count and four `[count, total]` pairs
in the order import Wh, export Wh, import microEUR, export microEUR.
A zero count has JSON null total. The C helper validates all chunk
coverage before emitting any JSON; the QML model combines months into
year-to-date using exact integer totals (within JS safe-integer bounds).

## Validation

```sh
python3 -m unittest discover -s tests -v
node tests/test_ui.js
QT_SELECT=qt5 QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software qmltestrunner -input tests/qml
```

Fixture tests cover leap years, DST months, month boundaries, grace
period, 64-bit totals, missing and stale costs, read-only HTTP requests,
atomic output and failure preservation. Native Toon QML and revised
ARM binary are still awaiting device validation. Do not deploy to the
only working thermostat at this stage.

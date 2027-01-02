# Read-only RRD snapshot publisher

Host fixture-tested; the updated ARM binary, actual local RRD responses
and native FileIO rendering are not yet verified on a thermostat. No
configuration, archive or startup changes. The publisher does not call
Tibber, use a token, poll P1, touch EcoFlow or run the RRD installer.

## Build
Rebuild the existing pricing binary using the same pinned ARMv5 builder:

```sh
sh scripts/build-toon1.sh
```

The previous pricing binary does not implement `--snapshot-range` or
`--snapshot`. The updated binary retains its existing interfaces.
For offline host tests, compile `src/pricing.c` with C99 and the existing
warning flags. No new runtime or timezone database is required on Toon.

Once hardware testing is approved, stage only the new pricing executable
and `scripts/publish-snapshot.sh` together in a separate temporary
directory, without replacing an installed service binary. Check the
new executable mode and ABI report before executing it.

## Manual preview (no persistent changes)
On a supported test thermostat with the six archives installed, first
verify the temporary directory is RAM-backed:

```sh
df -k /tmp
```

Run the one-shot read-only preview (default mode):

```sh
sh /tmp/publish-snapshot.sh --dry-run --history-days 0
```

Use the actual staging directory instead of /tmp if the files are staged
elsewhere. This prints the JSON snapshot, not a financial statement.
It temporarily stages response files on tmpfs, cleans them up, and
does not publish the snapshot. Do not share household data publicly.
History days default to seven previous local calendar days in addition
to today and tomorrow; 0..7 are supported. Start with zero days to keep
the first device test small.

When explicitly ready to test the UI, one-shot publication is:

```sh
sh /tmp/publish-snapshot.sh --publish --history-days 7
```

This changes only `/tmp/toon-tibber-live.json` in RAM. QML consumes it
through FileIO. A single publisher lock prevents concurrent publication,
and an atomic same-filesystem rename prevents partially written JSON.
On error, the previous file is unchanged and expires normally (180 seconds
from its original timestamp). No persistent lock or checkpoint is written.
A stale lock after a killed process must be investigated before removing
it. This script does not install a daemon, cron job, or boot service.
A future scheduler can call it once per minute, after testing CPU/HTTP
load and RAM on the actual device. The QML preview and native app remain
separate from collection and settlement.

Both modes require at least 4 MiB free in the tmpfs containing the output.
The production default is /tmp; `TOON_SNAPSHOT_RAM` is a fixture/staging
override, must also be on tmpfs, and only the default path is read by the
QML app. No flash-backed fallback. The output is private (mode 600).
A dry-run uses RAM working files but never changes the published snapshot.

## RRD query bounds and data contract
The C helper computes the Amsterdam calendar from UTC epochs using
the current EU CET/CEST last-Sunday rule (supported epoch range 2020–2037).
No reliance on BusyBox date conversion, the device timezone, or tzdata.
Revisit the rule if Netherlands DST legislation changes.

- Read six project loggers only, via localhost `getRrdData`.
- Import/export price archives: first selected local midnight through the
  last quarter of tomorrow.
- Energy/cost/revenue: same first midnight through the last fully
  completed quarter, with the existing 120-second settlement grace.
  At midnight with zero history, skip those four queries if none qualify.
- Native `from` is exclusive and `to` inclusive; each response must match
  the full requested timestamp sequence and valid signed integer values.
  Missing native values (JSON null or INT32_MAX) remain null. Negative
  energy, truncated responses, invalid timestamps, duplicates or unknown
  loggers cause failure rather than zero-filling or publishing partial JSON.
- Independent queries are not an atomic transaction. Stored costs are
  shown only when they equal the existing settlement rounding applied to
  the corresponding stored energy and rate. Missing/mismatched values
  remain null; this process does not calculate replacements or write them.
- No open or future energy or settlement values are requested or displayed.
- Maximum nine local days, at most 1024 points per query, six sequential
  requests with 15-second timeout and 256 KiB response limit each.
  Reject a backward clock or overall collection older than 120 seconds.
  The output carries the original collection timestamp, not a fabricated
  later freshness timestamp.

The output implements [UI snapshot version 1](ui.md) with `mode: live`;
it is not a second database. Monthly and year-to-date rollups are handled
by the independent [summary publisher](summary.md), not the live snapshot. Prices and settlement
remain conditional on the contract tariff verification and backend data
being available; empty archives yield nulls, not an estimate of free energy.

## Tests

```sh
python3 -m unittest discover -s tests -v
node tests/test_ui.js
sh tests/run-busybox.sh
```

Calendar, signed/missing/zero samples, stale settlement, exact range
checks, bounded requests, tmpfs/lock checks, failed read preservation,
atomic output and the actual C-to-QML JS model are fixture-tested.
Native RRD API, ARM build and on-device performance still require
separate device validation. The tests never access the live thermostat.

# Quarter-hour energy collector (v0.2.0 development)

The native P1 aggregate counters remain managed by Toon. This one-shot
collector reads `elec_delivered_` and `elec_received_`, computes completed
quarter-hour Wh and can backfill the two dedicated Tibber energy archives.
It does not read or control EcoFlow, reconfigure the native logger, fetch
prices or write costs. The optional scheduler is described below.

## Observations and assumptions

A Toon 1 diagnostic returned a 5-minute RRD timestamp in the future while
the current interval was still accumulating. A previously observed latest
import counter also changed before that interval became historical. This
supports treating native RRD labels as **end boundaries**; exact meter
reporting latency and the active export path have not been independently
validated. The collector conservatively excludes bins ending less than 120
seconds before the clock captured before both reads. It uses UTC epoch
seconds throughout (the readableTime formatting is not used).

For each interval [start, end), subtract the cumulative value at start from
the value at end; require all four 5-minute boundaries and monotonically
non-decreasing counters. Import and export are validated independently.
Null, absent, negative, sentinel, decreasing or wrapped counters make that
direction missing, not zero. Interior missing bins are conservatively
excluded even when endpoints exist. An undetected reset between samples
remains possible. Constant counters give valid zero. Native counters have
an offset from physical P1 totals; their deltas are used, not absolute
totals. No raw device endpoint IDs or household data are required.

The project keys each energy sample by the **start** epoch, matching the
intended price interval's startsAt. The native source uses end labels;
that is why the calculation reads both boundaries. This key convention
must be maintained for prices and billing. Native RRD labels are just
sample keys for our explicit writes.

## Build on Mac/Linux

Use the same pinned ARMv5TE armel/glibc 2.19 Docker build image as the
EcoFlow project. Docker with linux/arm emulation is required.

```sh
sh scripts/build-toon1.sh
```

The build produces `dist/toon1/toon-tibber-quarter` and an ABI report.
It checks ELF32 ARM, soft-float loader, glibc and kernel baseline.
The initial ARM collector has run on Toon 1; each new build still needs a device smoke test.

Copy the binary, `scripts/collect-energy.sh`, and `scripts/rrd-install.sh`
into the same directory on Toon. For example, after a successful transfer
to /tmp:

```sh
chmod 700 /tmp/toon-tibber-quarter
sh /tmp/collect-energy.sh --dry-run --days 1
```

Dry-run is the default. CSV stdout shows start/end UTC epoch, Wh imported
and Wh exported. Blank cells mean unavailable. Summary goes to stderr.
Choose 1–7 days; the available native window is about seven days, so the
first quarter may be incomplete. Compare the output against the native
RRD history and P1 meter before authorizing writes.

## Explicit backfill (after dry-run validation)

```sh
sh /tmp/collect-energy.sh --apply --days 1 --years 5
```

The configured installer retention must match the installed archives.
The wrapper acquires the same lock as the installer and checks all six
exact installed definitions and archive files. Both native responses are
parsed and all batches planned before writes begin. Small batches of up
to twelve values are written only to `tibber_import_energy` and
`tibber_export_energy` via the confirmed local RRD API. Missing values
are not written; an existing value is not erased by a missing source.
Bounded reads use the verified native API convention (from,to]; one bin
is subtracted from the lower bound to include the first desired key.
Before writing, both destination ranges are strictly validated, then only
changed valid values are written. After writing, destination readback
must match all valid source values. Overlapping scans never add energy or
erase stored values for missing input. A failure can leave partial batches;
there is no cross-archive atomicity. Physical persistence still needs
hardware validation. The first implementation successfully backfilled
a seven-day window on Toon 1.

## Optional native counter source

After permanent archive registration and live validation, opt in with
`--source counters`. See [native counter profile](native-counters.md) for
exact commands, fill-only conflict handling and explicit historical ranges.
The default source and existing scheduler remain unchanged.

## Incremental scheduler

Copy `scripts/energy-service.sh` alongside the collector, installer and
new binary. A one-shot audit with no checkpoint starts with the seven-day
native window. It first compares every valid candidate against existing
Tibber samples and writes only differences:

```sh
sh /tmp/energy-service.sh --once --apply --years 5
```

It creates `/mnt/data/tsc/toon-tibber/energy.checkpoint` only after a
successful readback or a range already matching all valid source values.
The checkpoint records the **end of the last verified scan**, not a claim
that every source slot was available. Missing values remain missing.

After successful one-shot validation, run the scheduler in the foreground:

```sh
sh /tmp/energy-service.sh --run --apply --years 5
```

It checks the clock every 60 seconds, scans only after another quarter has
closed and the two-minute grace elapsed, and overlaps the last hour
(plus any downtime) with the next scan. It retries failures by reading the
stored data first, not by blindly replaying writes. The initial scan is
clipped to a maximum of seven days; downtime beyond that window cannot
be recovered. Older missing slots can be audited manually within native
retention. A backwards clock defers collection; malformed state stops
checkpoint advancement. The shell scheduling layer currently supports
UTC epochs from 2020 until the 32-bit 2038 limit.

The foreground scheduler has a volatile service lock and uses the
installer lock per write transaction. Abrupt termination may leave a
stale lock; inspect the process and active transaction before manually
removing it. Stop via Ctrl-C in the foreground. Boot registration, proper
init lifecycle and on-device restart recovery remain follow-up work;
this step does not modify native startup files. Do not run a recurring
full-week job alongside the scheduler.

## Host fixtures

```sh
python3 -m unittest discover -s tests -v
```

Synthetic fixtures cover completed/future intervals, grace, zero export,
missing data, resets, malformed responses, duplicate timestamp rejection,
timezones and mocked dry-run/explicit writes. No real device is contacted.

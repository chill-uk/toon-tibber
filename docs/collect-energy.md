# Quarter-hour energy collector (v0.2.0 development)

The native P1 aggregate counters remain managed by Toon. This one-shot
collector reads `elec_delivered_` and `elec_received_`, computes completed
quarter-hour Wh and can backfill the two dedicated Tibber energy archives.
It does not read or control EcoFlow, reconfigure the native logger, fetch
prices or write costs. Automatic scheduling is not implemented yet.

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
The ARM build needs to be executed and smoke-tested separately; the
initial implementation's host tests do not establish device compatibility.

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
Re-running with overlapping intervals overwrites the same keys rather
than adding energy. A failure can leave partial batches; there is no
cross-archive atomicity. Acknowledgements are checked, but independent
readback and physical persistence still need hardware validation.
Do not schedule recurring full-week backfills: a later service will
reconcile only a short rolling window and recover downtime explicitly.

## Host fixtures

```sh
python3 -m unittest discover -s tests -v
```

Synthetic fixtures cover completed/future intervals, grace, zero export,
missing data, resets, malformed responses, duplicate timestamp rejection,
timezones and mocked dry-run/explicit writes. No real device is contacted.

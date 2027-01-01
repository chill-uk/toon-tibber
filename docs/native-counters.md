# Permanent native P1 counter archives (experimental)

The one-minute probe demonstrated that two RRD loggers may subscribe to
the same native meter service: both probe counters populated without
sample injection, and subsequent import samples matched the original
five-minute native archive at shared closed boundaries. Initial
registration did not restart hcb_rrd. Active export, restart, exact
15-minute semantics, behavior during missing notifications and flash write
amplification are still hardware validation gates.

## Separate installation profile

Copy the latest scripts/rrd-install.sh to Toon. With the same retention
as the existing six archives:

```sh
sh /tmp/rrd-install.sh --native-counters --dry-run --years 5
```

This checks all six exact production logger definitions/files, discovers
the native aggregate device UUIDs and validates their distinct bindings.
It appends only the two new loggers:

| Logger | Archive | Interval | Five-year bins | Future |
|---|---|---:|---:|---:|
| tibber_import_counter | 15min | 900 s | 175680 | 0 |
| tibber_export_counter | 15min | 900 s | 175680 | 0 |

Integer Wh cumulative values, `last` consolidator, one minimum sample
per bin, saveInterval=1. The minimum sample count is intentionally stricter
than the short probe (which used zero): do not intentionally carry
forward a silent meter to manufacture a valid zero quarter. Verify this
behavior, including stable zero export and disconnects, on the real
native engine. Raw payload is 1,405,440 bytes (~1.34 MiB), in addition to
the six existing archives and probe. Existing calculated Wh archives
are not reinterpreted, resized, seeded, deleted or reassigned.

The guarded installer reserves flash for the new archives, a full
installation snapshot, a possible rollback snapshot, 8 MiB reserve
and overhead. The dry run may fail because of limited free space. Do
not bypass the check. Review existing backups, verify copies off the
device before moving obsolete recovery directories, and rerun the plan.
Provisioning is not automatic. Stop other configuration writers before
apply; have an off-device config/history backup and inspect the plan.

```sh
sh /tmp/rrd-install.sh --native-counters --apply --years 5
```

Registration and exact archive payload sizes are checked, not the
correctness of live values. Record the backup path. Once populated,
query a **bounded** recent range (never all five years):

```sh
NOW=$(date +%s)
TO=$((NOW / 900 * 900))
FROM=$((TO - 3600))
date; pidof hcb_rrd
for LOGGER in tibber_import_counter tibber_export_counter elec_delivered_ elec_received_; do
    case "$LOGGER" in tibber_*) RRA=15min;; *) RRA=5minweek;; esac
    echo "$LOGGER"
    curl -fsS -m 10 "http://127.0.0.1/hcb_rrd?action=getRrdData&loggerName=$LOGGER&rra=$RRA&from=$FROM&to=$TO&nullForNaN=1"
    echo
done
```

Compare counters at matching closed boundaries, excluding the just-closed
bin until the reporting grace has elapsed. Do not write counter samples.
Allow two completed quarters after registration before judging deltas.
Check active export separately. The one-minute probe is left intact;
it has separate rollback history and a negligible 480-byte payload.
Do not attempt to roll back the older probe transaction after adding
the permanent counters: its recorded candidate will no longer match.

Rollback of the new counter profile uses the exact printed backup path
and the existing explicit rollback procedure. No unrelated config
changes may have occurred. Rollback may remove collected counter data;
the fresh rollback snapshot preserves a private recovery copy.

## Counter-derived Wh (after hardware validation)

Rebuild the ARM binaries using scripts/build-toon1.sh and copy the new
quarter binary plus collect-energy.sh and rrd-install.sh. Default
collector behavior remains the original native five-minute backfill.
Opt in to the new source:

```sh
sh /tmp/collect-energy.sh --source counters --dry-run --days 1 --years 5
```

The counter archive labels are assumed to be end boundaries, as for the
native five-minute archive. For a slot [start,end), subtract the cumulative
Wh at start from the cumulative Wh at end; both must be valid, nonnegative
and nondecreasing. Timestamps are aligned UTC epochs. At least 120 seconds
must have elapsed since the end. Missing or decreasing values are blank,
not zero. Resets that occur and recover between two 15-minute endpoints
cannot always be detected; the original five-minute source offers finer
reset/gap visibility. Do not use the new source for billing until
validated on real hardware. It does not poll the P1 driver independently.

Counter mode checks the existing exact configuration even for dry-run,
and compares every valid candidate with existing stored Wh. A conflict
in either direction stops the entire operation before writing; preview
prints the conflicting candidate values and reports failure. Matching
historical values remain untouched; only missing slots can be filled.
No data is ever synthesized before counter archives were installed.

After verifying boundary alignment and comparing both source directions
on real hardware, use `--apply` instead of `--dry-run` for explicitly
approved gap filling. Do not enable the old scheduler alongside it
without agreeing a source transition. The existing cooperative lock
and bounded readback verification remain in place.

## Recover a longer gap

A single request is limited to seven days to bound resource usage, not to
limit historic recovery. Use explicit UTC quarter boundaries inside
retention, for example on a development machine generate the desired
epochs and substitute them:

```sh
sh /tmp/collect-energy.sh --source counters --dry-run --from START_EPOCH --to END_EPOCH --years 5
sh /tmp/settle-costs.sh --dry-run --from START_EPOCH --to END_EPOCH --years 5
```

Both commands accept [from,to) intervals, at most seven days per request.
The counter collector requires both boundary samples; the cost engine
uses stored per-quarter Wh and cached import/export prices only. Repeat
adjacent bounded ranges for longer recovery. Missing prices and missing
counter history remain missing. Automatic long-range catch-up,
checkpoint migration, service lifecycle, restart testing and flash
behavior are subsequent work. No service is enabled by this change.

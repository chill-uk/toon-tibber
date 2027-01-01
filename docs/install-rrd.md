# Native RRD installer

Status: the six-archive installer has been verified on rooted Toon 1.
Restart, rollback, rollover and comprehensive historical integrity on hardware
remain release gates. Toon 2 is untested.

## Requirements

- Rooted Toon 1 with the native hcb_config and hcb_rrd services running.
- BusyBox ash and utilities (awk, grep, tr, cmp, wc, mktemp, cp, df, etc.) and
  curl with URL encoding support. No Python, SQLite, jq or compilation on Toon.
- A verified **off-device** backup of the existing configuration and history
  before any apply. Installer copies are additional recovery aids, not an
  atomic native database backup. Stop other integrations/configuration tools
  during apply/rollback; don't stop the native meter logger.
- Flash space for the six new archives, local recovery copies of the existing
  archives and 8 MiB free reserve plus 256 KiB overhead. The check is conservative
  and can refuse installation even if a different mount has spare capacity.

## Install

Copy only `scripts/rrd-install.sh` from the repository to the thermostat (e.g.
with SCP). From the root SSH session, inspect the plan first:

```sh
sh /tmp/rrd-install.sh --dry-run
```

The default is five years of historical slots. Choose 1–10 years at initial
installation, e.g.:

```sh
sh /tmp/rrd-install.sh --dry-run --years 2
```

When hardware validation is authorized and the off-device backup is verified,
apply the exact same retention:

```sh
sh /tmp/rrd-install.sh --apply --years 2
```

Repeat with the same retention to validate an existing installation without
a configuration POST. Changing retention is intentionally rejected: no
automatic archive resizing, removal or migration. The experimental
`tibber_test_price` and EcoFlow loggers are not managed by this installer.

| Loggers | Unit | Future slots |
|---|---|---:|
| tibber_import_energy, tibber_export_energy | Wh | 0 |
| tibber_import_price, tibber_export_price | µEUR/kWh | 200 each |
| tibber_import_cost, tibber_export_revenue | µEUR | 0 |

All six use archive name `15min`, 900-second bins, integer samples and the
last consolidator. Historical slot count = years × 366 × 96; future bins
are included in each price archive's configured bin count. Default raw
allocation is 4,217,920 bytes (~4.02 MiB), excluding metadata. UUIDv5 values
are deterministic and unique to the project; the six virtual device UUIDs
are intentionally unbound. No native P1 sources are reassigned.

## Optional native subscription probe

See [native subscription experiment](native-subscription.md). This separate
profile adds two short, live cumulative counter archives only; the default
six-archive installer remains unchanged.

## Optional permanent native counter archives

See [native counter profile](native-counters.md). This separate guarded
profile adds two cumulative 15-minute archives at matching retention,
only after the six original archives are verified. No changes to the
existing six definitions or history.

## Optional off-device backups

See [two-stage RAM/off-device backup](off-device-backup.md). This option
keeps the normal flash safety reserve and requires a separately verified
off-device backup before applying.

## Safety and verification

- Read live and persistent XML; reject discrepancies other than formatting.
- Append only absent project definitions; reject UUID/name conflicts or
  orphaned files rather than adopting or overwriting them.
- Use the verified local HTTP registration endpoint, suppressing Expect.
  No direct native config edits, sample writes, service restart or reboot.
- Keep a private local recovery directory under
  `/mnt/data/tsc/toon-tibber/install.XXXXXX` containing original live and
  disk XML, candidate, retention, list of additions, original archive
  names/sizes and a best-effort copy of existing .rra/.dat files.
- Re-read live and disk XML immediately before posting; validate both again
  afterward, every original .rra filename/size and all six new/existing
  project archive sizes and .dat existence.
- Live archive contents can advance during the backup and checks. Size
  verification does **not** prove byte-for-byte historical integrity. The
  native API exposes no verified atomic compare-and-swap or snapshot; a
  concurrent native/config writer can still race the final check. An
  installer lock prevents simultaneous installer transactions only.
- Any uncertain POST outcome or validation failure stops without
  automatically retrying or rolling back. Backups remain available for
  investigation. A stale lock after abrupt termination requires manual
  investigation before removal.

No prices or meter samples are written by this installer; empty archives
are expected until the backend exists. The native API readback of samples,
reboot persistence and rollover need separate hardware testing. Avoid
downloading all five years of high-resolution archives to validate an
installation on the resource-constrained Toon 1.

## Explicit rollback

Use the exact backup directory printed during the install:

```sh
sh /tmp/rrd-install.sh --rollback /mnt/data/tsc/toon-tibber/install.XXXXXX --confirm-rollback
```

Replace the example directory with the actual one. Stop any Tibber writer
first. Rollback is allowed only if both current configs still match the
recorded candidate and that candidate can be reconstructed as an additive
installer transaction. It saves a fresh copy of the active archives in a
separate `rollback.XXXXXX` directory before restoring the original
configuration via the HTTP API. The native service may remove newly
registered archives (and their collected history); the installer never
manually deletes archive files. All other archive paths/sizes are checked.
No rollback is attempted if unrelated config has changed. If already
rolled back, the command is a no-op. Retained orphan files must be reviewed
manually before reinstalling.

Keep backups private: they contain household data. Copy them off-device
and manage their retention manually to avoid filling flash. Do not commit
or share them. No automated restoration of live archive files is provided:
that requires a separately verified recovery procedure.

## Developer tests

On a development machine, not on Toon:

```sh
python3 -m unittest discover -s tests -v
```

If BusyBox is installed locally, run the same fixtures through ash:

```sh
sh tests/run-busybox.sh
```

The test harness uses synthetic XML and a mock curl that simulates the native
registration endpoint and filesystem. It never connects to a thermostat.
`TOON_DATA_ROOT` is a fixture-only override; the real API URL remains loopback.

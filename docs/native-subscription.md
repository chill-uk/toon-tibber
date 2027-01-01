# Native P1 subscription probe

## Findings (Toon 1)

- The native aggregate electricity loggers subscribe to distinct device UUIDs
  through `ElectricityQuantityMeter / CurrentElectricityQuantity`. Their
  five-minute archive uses integer Wh counters and the `last` consolidator.
- Analysis of the user-supplied hcb_rrd binary shows listener registration,
  shared listener lists and notification fan-out into individual RRD loggers.
  This supports parallel subscriptions in principle; live hardware behavior
  requires verification.
- `diff` exists as a query-time resampler. Its processor's live consolidation
  callback is null, while the archive closing path calls that callback directly.
  Do not set `diff`, `sum`, or `sum_nanAsZero` as a live consolidator on this
  firmware: these processor entries have no live consolidation callback.
- A bounded read-only `sampleInterval=900&resampler=diff` query matched
  the C backend on completed intervals once one leading quarter was included.
  The first returned interval may be partial because the lower bound is
  exclusive. Request one leading interval and discard its result; native
  result timestamps label interval ends, whereas Tibber energy keys label
  interval starts. Behavior on resets, gaps and active export still needs
  independent validation.

Initial hardware probe registration and automatically populated cumulative samples matched both native counters without changing the RRD PID. A subsequent probe read matched the native import values at all four shared five-minute boundaries. Active export, native 15-minute boundary behavior and restart recovery remain open. See [permanent counter profile](native-counters.md).

No firmware binaries, household identifiers or meter history are distributed.

## Controlled hardware experiment

The existing installer supports a separate optional profile. It discovers
and validates the two aggregate device bindings from the current native XML;
no household-specific identifiers are embedded in source. It appends only
`tibber_native_probe_import` and `tibber_native_probe_export`, each with
60 one-minute integer bins in `1minprobe` and a `last` consolidator, matching
the native source's minimum-sample behavior (zero). The raw payload is
480 bytes total. These are **cumulative readings**, not interval differences.

The profile does not edit the existing six production logger definitions,
P1 driver, native loggers or EcoFlow loggers. It never writes meter samples;
only the native RRD service can populate the probe. Stop other config writers
and keep the automatic Tibber energy collector paused during the test.

1. Copy the updated `scripts/rrd-install.sh` to /tmp on Toon.
2. Run the default non-mutating plan:
   ```sh
   sh /tmp/rrd-install.sh --native-probe --dry-run
   ```
3. Review storage and ensure a verified off-device archive/config backup
   exists. The probe preflight reserves additional flash for a rollback
   snapshot. Only after approval, run:
   ```sh
   sh /tmp/rrd-install.sh --native-probe --apply
   ```
4. Record the backup path printed by the installer. Compare the RRD process
   PID before and after registration. Wait at least two minutes after
   registration, then query the new archives and native counters:
   ```sh
   date
   pidof hcb_rrd
   for logger in tibber_native_probe_import tibber_native_probe_export; do
       echo "$logger"
       curl -fsS -m 5 "http://127.0.0.1/hcb_rrd?action=getRrdData&loggerName=$logger&rra=1minprobe&nullForNaN=1" | tr ',' '\n' | tail -n 8
   done
   for logger in elec_delivered_ elec_received_; do
       echo "$logger"
       curl -fsS -m 5 "http://127.0.0.1/hcb_rrd?action=getRrdData&loggerName=$logger&rra=5minweek&nullForNaN=1" | tr ',' '\n' | tail -n 4
   done
   ```
   Confirm that the native counters continue to advance and the probes record
   the same cumulative counters at matching closed boundaries. A static
   export counter alone does not establish accuracy during active export.
5. Roll back using the exact backup path if needed; the profile in the backup
   is used automatically. This removes only the added configuration blocks
   when no unrelated configuration changes have occurred, via the guarded
   existing rollback mechanism. See [installer guide](install-rrd.md).

Do not start a permanent live subscription or promote the probe to a five-year
archive until live listener fan-out, boundary semantics, missing-data behavior
and restart recovery are verified. Preserve the existing six archives and
their historical data; cumulative counters and per-quarter Wh have different
semantics. No automatic archive resize or migration is performed.

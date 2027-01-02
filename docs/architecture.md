# Architecture

Native P1 cumulative import/export counters and Tibber price feeds ->
independent settlement backend -> native RRD archives -> QML widgets.

The six original project RRDs contain calculated quarter-hour consumption,
prices and financial results. An optional separate pair of native
subscriptions preserves cumulative meter readings at quarter-hour
boundaries for longer recovery without independent live P1 polling.
See [native counter profile](native-counters.md) for hardware gates.
The original native Toon and EcoFlow history remain separate.

All samples use UTC epoch seconds aligned to 900-second intervals. Counter
labels are assumed to be slot **ends**; calculated consumption, price and
cost keys are slot **starts**. Local time is presentation only. Confirm
native bin boundary semantics before settlement. Never infer import/export
from net power or battery/PV generation. Handle resets, missing readings
and delayed samples explicitly.

| Logger | Unit | Historical bins | Future bins |
|---|---|---:|---:|
| tibber_import_energy | Wh per quarter | 175680 | 0 |
| tibber_export_energy | Wh per quarter | 175680 | 0 |
| tibber_import_price | microEUR/kWh | 175680 | 200 |
| tibber_export_price | microEUR/kWh | 175680 | 200 |
| tibber_import_cost | microEUR | 175680 | 0 |
| tibber_export_revenue | microEUR | 175680 | 0 |
| tibber_import_counter (optional) | cumulative Wh | 175680 | 0 |
| tibber_export_counter (optional) | cumulative Wh | 175680 | 0 |

Signed 32-bit integer samples; reserve INT32_MAX for missing values. Future
bins are included in configured total, so price archives require 175880
bins each. Original six raw allocation 4,217,920 bytes (~4.02 MiB);
optional counters add 1,405,440 bytes (~1.34 MiB), for 5,623,360 bytes
(~5.36 MiB) total excluding metadata and test archives. Retention is
configurable, default approximately five years. Counter mode uses the
same retention as the original six to prevent incompatible coverage.

Use signed 64-bit intermediates and totals:
cost_microEUR = energy_Wh * price_microEUR_per_kWh / 1000, with documented
rounding. Negative export prices yield negative revenue. Missing tariffs
or energy must not become zero. Multi-archive writes are not atomic;
reconciliation must be idempotent. Counter-derived energy is fill-only,
rejecting conflicts with existing history.

Use separate import/export contract prices, including applicable taxes and
fees; do not assume export equals import or apply tax twice. Verify actual
Tibber API access and contract semantics. No credentials in QML or logs.

The [offline QML preview](ui.md) reads a versioned RAM snapshot; its synthetic
producer is host-only. The [read-only snapshot publisher](snapshot.md)
reads the six existing RRDs and atomically stages a bounded RAM view. It
is host fixture-tested; device validation and a verified contract pricing
rule are required before production use. The QML layer
never contacts Tibber, updates native configuration, or changes RRD archives.

The [calendar summary publisher](summary.md) uses independently scheduled,
manual bounded RRD queries and a separate RAM-only view for month/year-to-date
rollups; it does not extend or replace any archive.

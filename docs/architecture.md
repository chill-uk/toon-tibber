# Architecture

Native P1 cumulative import/export counters and Tibber price feeds -> independent settlement backend -> six native RRD archives -> QML widgets.

All samples use UTC epoch seconds aligned to 900-second intervals. Local time is presentation only. Confirm native bin boundary semantics before settlement. Never infer import/export from net power or battery/PV generation. Handle resets, missing readings and delayed samples explicitly.

| Logger | Unit | Historical bins | Future bins |
|---|---|---:|---:|
| tibber_import_energy | Wh | 175680 | 0 |
| tibber_export_energy | Wh | 175680 | 0 |
| tibber_import_price | microEUR/kWh | 175680 | 200 |
| tibber_export_price | microEUR/kWh | 175680 | 200 |
| tibber_import_cost | microEUR | 175680 | 0 |
| tibber_export_revenue | microEUR | 175680 | 0 |

Signed 32-bit integer samples; reserve INT32_MAX for missing values. Future bins are included in configured total, so price archives require 175880 bins each. Raw allocation 4,217,920 bytes (~4.02 MiB), excluding metadata. Retention is configurable; default approximately five years.

Use signed 64-bit intermediates and totals: cost_microEUR = energy_Wh * price_microEUR_per_kWh / 1000, with documented rounding. Negative export prices yield negative revenue. Missing tariffs or energy must not become zero. Multi-archive writes are not atomic; reconciliation must be idempotent.

Use separate import/export contract prices, including applicable taxes and fees; do not assume export equals import or apply tax twice. Verify actual Tibber API access and contract semantics. No credentials in QML or logs.

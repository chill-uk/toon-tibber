# toon-tibber

Experimental dynamic electricity accounting for rooted Toon thermostats, initially Toon 1. Uses native RRD storage rather than SQLite. Independent of toon-ecoflow.

## Status

Proof of concept: live custom logger registration, signed integer writes, batch updates and future quarter-hour prices verified on Toon 1. The RRD installer has been verified on rooted Toon 1, including idempotency and continued native logging. The initial ARM quarter-hour collector, native readback and seven-day backfill are verified on Toon 1. Incremental collection, automatic readback and checkpoint scheduling are host fixture-tested; updated hardware validation is pending. Initial native P1 subscription fan-out, HTTPS connectivity and authenticated Tibber access are verified on Toon 1 (the account returned no price slots). ARM pricing execution, authenticated empty-price handling and a read-only settlement query are verified on Toon 1. The optional five-year native counter profile and fill-only bounded recovery are host fixture-tested; permanent counter hardware validation, non-empty live prices, contract pricing rules and native QML deployment are pending. An offline QML preview with five native tile candidates, a quarter-hour graph and synthetic snapshots is available; see [UI development](docs/ui.md). A bounded read-only RRD-to-JSON [snapshot publisher](docs/snapshot.md) is host fixture-tested; updated ARM build and live snapshot validation are pending. Monthly and year-to-date [summaries](docs/summary.md) have a separate host-tested read-only publisher and QML view. Toon 2 compatibility is untested.

## Goals

- Separate quarter-hour grid import and export energy, prices and financial totals.
- Today/tomorrow price graph and historical cost overview.
- Preserve native electricity, gas, solar and thermostat history.
- Lightweight C backend and native QML interface.

See [installer instructions](docs/install-rrd.md), [off-device backups](docs/off-device-backup.md), [energy collector](docs/collect-energy.md), [native subscription probe](docs/native-subscription.md), [native counter archives](docs/native-counters.md), [pricing and settlement](docs/pricing.md), [architecture](docs/architecture.md), [native RRD findings](docs/native-rrd.md) and [roadmap](docs/roadmap.md).

Do not deploy experimental configuration writes without a verified backup. No proprietary firmware, personal meter data or credentials are distributed.

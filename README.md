# toon-tibber

Experimental dynamic electricity accounting for rooted Toon thermostats, initially Toon 1. Uses native RRD storage rather than SQLite. Independent of toon-ecoflow.

## Status

Proof of concept: live custom logger registration, signed integer writes, batch updates and future quarter-hour prices verified on Toon 1. The RRD installer has been verified on rooted Toon 1, including idempotency and continued native logging. The initial ARM quarter-hour collector, native readback and seven-day backfill are verified on Toon 1. Incremental collection, automatic readback and checkpoint scheduling are host fixture-tested; updated hardware validation is pending. Initial native P1 subscription fan-out, HTTPS connectivity and authenticated Tibber access are verified on Toon 1 (the account returned no price slots). The price/settlement backend is host fixture-tested; non-empty live prices, ARM/hardware validation and QML widgets are pending. Toon 2 compatibility is untested.

## Goals

- Separate quarter-hour grid import and export energy, prices and financial totals.
- Today/tomorrow price graph and historical cost overview.
- Preserve native electricity, gas, solar and thermostat history.
- Lightweight C backend and native QML interface.

See [installer instructions](docs/install-rrd.md), [energy collector](docs/collect-energy.md), [native subscription probe](docs/native-subscription.md), [pricing and settlement](docs/pricing.md), [architecture](docs/architecture.md), [native RRD findings](docs/native-rrd.md) and [roadmap](docs/roadmap.md).

Do not deploy experimental configuration writes without a verified backup. No proprietary firmware, personal meter data or credentials are distributed.

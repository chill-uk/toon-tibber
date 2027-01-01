# toon-tibber

Experimental dynamic electricity accounting for rooted Toon thermostats, initially Toon 1. Uses native RRD storage rather than SQLite. Independent of toon-ecoflow.

## Status

Proof of concept: live custom logger registration, signed integer writes, batch updates and future quarter-hour prices verified on Toon 1. The RRD installer is implemented and host fixture-tested; on-device installation is not yet validated. The production backend and QML widgets are not implemented. Toon 2 compatibility is untested.

## Goals

- Separate quarter-hour grid import and export energy, prices and financial totals.
- Today/tomorrow price graph and historical cost overview.
- Preserve native electricity, gas, solar and thermostat history.
- Lightweight C backend and native QML interface.

See [installer instructions](docs/install-rrd.md), [architecture](docs/architecture.md), [native RRD findings](docs/native-rrd.md) and [roadmap](docs/roadmap.md).

Do not deploy experimental configuration writes without a verified backup. No proprietary firmware, personal meter data or credentials are distributed.

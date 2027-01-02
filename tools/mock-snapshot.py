#!/usr/bin/env python3
"""Synthetic Netherlands quarter-hour snapshot. Host only; no device/API access."""
import argparse
from datetime import datetime, time, timedelta, timezone
import json
import os
from pathlib import Path
import tempfile
from zoneinfo import ZoneInfo

ZONE = ZoneInfo("Europe/Amsterdam")


def cost(wh, rate):
    if wh is None or rate is None:
        return None
    n = wh * rate
    return (1 if n >= 0 else -1) * ((abs(n) + 500) // 1000)


def snapshot(now, missing=False):
    today = datetime.fromtimestamp(now, ZONE).date()
    days = []
    for delta in range(-7, 2):
        date = today + timedelta(days=delta)
        start = int(datetime.combine(date, time(), ZONE).timestamp())
        end = int(datetime.combine(date + timedelta(days=1), time(), ZONE).timestamp())
        slots = []
        for t in range(start, end, 900):
            local = datetime.fromtimestamp(t, ZONE)
            offset = int(local.utcoffset().total_seconds() // 60)
            h = local.hour
            i = (t - start) // 900
            imp = (95 if 1 <= h < 6 else 280 if 17 <= h < 21 else 155) + (i*37 % 66)
            exp = (100 + i*11 % 90) if 11 <= h < 15 else 0
            price = (-24000 if 12 <= h < 14 else 105000 if h < 6 else 340000 if 17 <= h < 21 else 213000) + (i*1777 % 22000)
            export = price - 75000  # invented demo rates, not a Tibber tariff
            if missing and i % 13 == 4:
                price = None
            if missing and i % 17 == 5:
                imp = None
            if t + 900 > now - 120:
                imp = exp = None
            slots.append([offset, imp, exp, price, export, cost(imp, price), cost(exp, export)])
        days.append(dict(date=date.isoformat(), start=start, slots=slots))
    return dict(version=1, mode="demo", generatedAt=now, days=days)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--now", type=int, default=int(datetime.now(timezone.utc).timestamp()))
    parser.add_argument("--missing", action="store_true")
    parser.add_argument("--output", type=Path, help="Local development output; omit for stdout")
    args = parser.parse_args()
    raw = json.dumps(snapshot(args.now, args.missing), separators=(",", ":"))
    if args.output:
        # Atomic replacement; never write a production path by default.
        fd, tmp = tempfile.mkstemp(dir=args.output.parent, prefix=".mock-")
        try:
            with os.fdopen(fd, "w") as out:
                out.write(raw+"\n")
            os.replace(tmp, args.output)
        finally:
            if os.path.exists(tmp):
                os.unlink(tmp)
    else:
        print(raw)


if __name__ == "__main__":
    main()

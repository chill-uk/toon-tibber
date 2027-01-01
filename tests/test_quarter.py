"""Synthetic source counters; no household readings or live device access."""
import csv
import io
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from shell_fixture import run_shell_fixture

ROOT = Path(__file__).resolve().parents[1]
START = 1800000000  # synthetic epoch aligned to 900 seconds
class QuarterTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.work = tempfile.TemporaryDirectory()
        cls.addClassCleanup(cls.work.cleanup)
        cls.bin = Path(cls.work.name) / "toon-tibber-quarter"
        subprocess.run(["cc", "-std=c99", "-Wall", "-Wextra", "-Werror",
                        "-o", str(cls.bin), str(ROOT / "src/quarter.c")], check=True)

    def plan(self, a, b, now=START+900+120):
        with tempfile.TemporaryDirectory() as d:
            paths = [Path(d)/"import.json", Path(d)/"export.json"]
            for p, obj in zip(paths, (a,b)):
                p.write_text(obj if isinstance(obj, str) else json.dumps(obj))
            return subprocess.run([str(self.bin), *map(str, paths), str(now), "1"],
                                  capture_output=True, text=True)
    def series(self, values):
        return {str(START+i*300): v for i,v in enumerate(values)}
    def last(self, a, b, now=START+1020):
        r=self.plan(a,b,now)
        self.assertEqual(r.returncode,0,r.stderr)
        return list(csv.DictReader(io.StringIO(r.stdout)))[-1]
    def test_completed_and_zero_export(self):
        row=self.last(self.series([10000,10040,10070,10120]),self.series([200,200,200,200]))
        self.assertEqual(row,{"start_epoch":str(START),"end_epoch":str(START+900),
                              "import_wh":"120","export_wh":"0"})
    def test_future_and_grace(self):
        s=self.series([100,110,120,130,140])
        row=self.last(s,s,START+1019)
        self.assertLess(int(row["end_epoch"]),START+900)
        self.assertEqual(self.last(s,s,START+1020)["import_wh"],"30")
    def test_reset_between_boundaries(self):
        row=self.last(self.series([100,110,5,200]),self.series([9,10,12,15]))
        self.assertEqual(row["import_wh"],"")
        self.assertEqual(row["export_wh"],"6")
    def test_missing_interior(self):
        a=self.series([100,None,120,130])
        self.assertEqual(self.last(a,a)["import_wh"],"")
        del a[str(START+300)]
        self.assertEqual(self.last(a,a)["import_wh"],"")
    def test_sentinel_and_negative(self):
        self.assertEqual(self.last(self.series([100,2147483647,120,130]),
                                   self.series([1,-1,2,3]))["export_wh"],"")
    def test_order_independence(self):
        a=dict(reversed(list(self.series([100,110,120,130]).items())))
        self.assertEqual(self.last(a,a)["import_wh"],"30")
    def test_bad_json_rejects_all_output(self):
        good=self.series([1,2,3,4])
        for bad in ['{"result":"error"}','{"1800000000":1,"1800000000":2}',
                    '{"1800000000":1,}', '{"1800000001":1}',
                    '{"1800000000":1}garbage','{"1800000000":1.5}']:
            r=self.plan(bad,good)
            self.assertNotEqual(r.returncode,0,bad)
            self.assertEqual(r.stdout,"")
    def test_wrapper_dry_run_and_explicit_writes(self):
        with tempfile.TemporaryDirectory() as d:
            root=Path(d)
            script=root/"collect-energy.sh"
            script.write_bytes((ROOT/"scripts/collect-energy.sh").read_bytes())
            (root/"rrd-install.sh").write_text("#!/bin/sh\necho 'All six loggers already installed and verified; no changes.'\n")
            (root/"tsc/toon-tibber").mkdir(parents=True)
            mock=root/"bin"
            mock.mkdir()
            (mock/"date").write_text("#!/bin/sh\necho "+str(START+1020)+"\n")
            (mock/"curl").write_text("""#!/usr/bin/env python3
import json, os, sys
from pathlib import Path
from urllib.parse import urlparse, parse_qs
args=sys.argv[1:]
root=Path(os.environ["TOON_DATA_ROOT"])
if "getRrdData" in args[-1]:
    q=parse_qs(urlparse(args[-1]).query)
    logger=q["loggerName"][0]
    start,end=int(q["from"][0]),int(q["to"][0])
    if logger.startswith("elec_"):
        series={str(1800000000+i*300):i*25 for i in range(4) if start<1800000000+i*300<=end}
    else:
        path=root/logger
        saved=json.loads(path.read_text()) if path.exists() else {}
        series={str(t):saved.get(str(t)) for t in range(start+900,end+1,900)}
        if os.environ.get("BAD_READBACK") and saved:
            series["1800000000"]=999
    print(json.dumps(series))
else:
    assert "action=setRrdData" in args and "rra=15min" in args
    target=next(a for a in args if a.startswith("loggerName="))
    payload=next(a for a in args if a.startswith("samples="))
    with (Path(os.environ["TOON_DATA_ROOT"])/"writes").open("a") as f:
        print(target,payload,file=f)
    path=root/target.split("=",1)[1]
    saved=json.loads(path.read_text()) if path.exists() else {}
    saved.update(json.loads(payload.split("=",1)[1]))
    path.write_text(json.dumps(saved))
    print('{"result":"ok"}')
""")
            for p in mock.iterdir(): p.chmod(0o755)
            env=dict(os.environ,PATH=str(mock)+":"+os.environ["PATH"],
                     TOON_DATA_ROOT=str(root),TIBBER_QUARTER_BIN=str(self.bin))
            dry=run_shell_fixture(script,"--days","1",mock_dir=mock,env=env,text=True,capture_output=True)
            self.assertEqual(dry.returncode,0,dry.stderr)
            self.assertFalse((root/"writes").exists())
            self.assertIn(f"{START},{START+900},75,75",dry.stdout)
            applied=run_shell_fixture(script,"--apply","--days","1",mock_dir=mock,env=env,text=True,capture_output=True)
            self.assertEqual(applied.returncode,0,applied.stderr)
            writes=(root/"writes").read_text().splitlines()
            self.assertEqual(writes,[
                'loggerName=tibber_import_energy samples={"1800000000":75}',
                'loggerName=tibber_export_energy samples={"1800000000":75}'])
            self.assertFalse((root/"tsc/toon-tibber/rrd-install.lock").exists())
            second=run_shell_fixture(script,"--apply","--days","1",mock_dir=mock,env=env,text=True,capture_output=True)
            self.assertEqual(second.returncode,0,second.stderr)
            self.assertEqual((root/"writes").read_text().splitlines(),writes)
            self.assertIn("Verified through epoch",second.stdout)
            self.assertEqual(second.stdout.count("no changed valid samples"),2)
            bad=run_shell_fixture(script,"--apply","--days","1",mock_dir=mock,env=dict(env,BAD_READBACK="1"),text=True,capture_output=True)
            self.assertNotEqual(bad.returncode,0)
            self.assertIn("Readback mismatch",bad.stderr)

    def test_dst_independent_utc(self):
        a=self.series([1,2,3,4])
        # Slot labels are raw UTC seconds; local timezone never enters the engine.
        for zone in ("Europe/Amsterdam","UTC","Pacific/Auckland"):
            old=os.environ.get("TZ")
            try:
                os.environ["TZ"]=zone
                self.assertEqual(self.last(a,a)["start_epoch"],str(START))
            finally:
                if old is None: os.environ.pop("TZ",None)
                else: os.environ["TZ"]=old

if __name__ == "__main__":
    unittest.main()

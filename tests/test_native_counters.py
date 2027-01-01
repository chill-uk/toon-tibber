"""Native counter quarter aggregation and safe historical recovery fixtures."""
import csv
import io
import json
import os
from pathlib import Path
import shlex
import subprocess
import tempfile
import unittest

ROOT=Path(__file__).resolve().parents[1]
START=1800000000
NOW=START+4*900+120

class CounterTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.work=tempfile.TemporaryDirectory()
        cls.addClassCleanup(cls.work.cleanup)
        cls.bin=Path(cls.work.name)/"toon-tibber-quarter"
        subprocess.run(["cc","-std=c99","-Wall","-Wextra","-Werror","-o",str(cls.bin),
                        str(ROOT/"src/quarter.c")],check=True)
    def plan(self, a, b, now=NOW, start=START, end=START+4*900):
        with tempfile.TemporaryDirectory() as d:
            paths=[Path(d)/x for x in ("a","b")]
            for p,values in zip(paths,(a,b)):
                p.write_text(json.dumps({str(start+i*900):v for i,v in enumerate(values)}) if isinstance(values,list) else json.dumps(values))
            return subprocess.run([str(self.bin),"--counters",*map(str,paths),str(now),str(start),str(end)],capture_output=True,text=True)
    def rows(self,a,b,**kw):
        r=self.plan(a,b,**kw)
        self.assertEqual(r.returncode,0,r.stderr)
        return [(x["import_wh"],x["export_wh"]) for x in csv.DictReader(io.StringIO(r.stdout))]
    def test_independent_import_export(self):
        self.assertEqual(self.rows([1000,1020,1020,1100,1120],[30,30,40,40,50]),
                         [("20","0"),("0","10"),("80","0"),("20","10")])
    def test_null_absent_reset_wrap_and_sentinel(self):
        self.assertEqual(self.rows([100,120,None,150,20],[100,99,2147483647,3,7]),
                         [("20",""),("",""),("",""),("","4")])
        a={str(START):100,str(START+1800):120,str(START+2700):123,str(START+3600):123}
        self.assertEqual(self.rows(a,a),[("",""),("",""),("3","3"),("0","0")])
    def test_window_and_grace(self):
        a=[1,2,3,4,5]
        for now,start,end in [(NOW-1,START,START+3600),(NOW,START+1,START+3600),
                              (NOW,START-8*86400,START+3600),(NOW,START,START)]:
            r=self.plan(a,a,now=now,start=start,end=end)
            self.assertNotEqual(r.returncode,0); self.assertEqual(r.stdout,"")
    def test_bad_sample_grid_or_range(self):
        a={str(START):1,str(START+300):2}
        r=self.plan(a,a)
        self.assertNotEqual(r.returncode,0); self.assertEqual(r.stdout,"")
        a={str(START-900):1,str(START):2}
        r=self.plan(a,a)
        self.assertNotEqual(r.returncode,0)
    def test_recover_older_than_native_week(self):
        old=START-20*86400
        self.assertEqual(self.rows([10,14],[1,1],start=old,end=old+900),[("4","0")])
    def test_wrapper_recovery_fill_only(self):
        with tempfile.TemporaryDirectory() as d:
            base=Path(d); scripts=base/"scripts"; scripts.mkdir()
            (scripts/"collect-energy.sh").write_bytes((ROOT/"scripts/collect-energy.sh").read_bytes())
            (scripts/"rrd-install.sh").write_text("""#!/bin/sh
case "$*" in *--native-counters*) echo 'Both native counter loggers already installed and verified; no changes.';;
*) echo 'All six loggers already installed and verified; no changes.';; esac
""")
            (base/"tsc/toon-tibber").mkdir(parents=True)
            mock=base/"bin"; mock.mkdir()
            (mock/"date").write_text(f"#!/bin/sh\necho {NOW}\n")
            (mock/"curl").write_text("""#!/usr/bin/env python3
import json, os, sys
from pathlib import Path
from urllib.parse import urlparse, parse_qs
args=sys.argv[1:]; root=Path(os.environ["TOON_DATA_ROOT"])
if "getRrdData" in args[-1]:
    q=parse_qs(urlparse(args[-1]).query); logger=q["loggerName"][0]
    assert q["rra"]==["15min"]
    start,end=int(q["from"][0]),int(q["to"][0])
    path=root/logger
    saved=json.loads(path.read_text()) if path.exists() else {}
    result={str(t):saved.get(str(t)) for t in range(start+900,end+1,900)}
    print(json.dumps(result))
else:
    assert "action=setRrdData" in args and "rra=15min" in args
    target=next(a.split("=",1)[1] for a in args if a.startswith("loggerName="))
    payload=next(a.split("=",1)[1] for a in args if a.startswith("samples="))
    assert target in ["tibber_import_energy","tibber_export_energy"]
    with (root/"writes").open("a") as f: print(target,payload,file=f)
    path=root/target
    saved=json.loads(path.read_text()) if path.exists() else {}
    saved.update(json.loads(payload)); path.write_text(json.dumps(saved))
    print('{"result":"ok"}')
""")
            for p in mock.iterdir(): p.chmod(0o755)
            env=dict(os.environ,PATH=str(mock)+":"+os.environ["PATH"],TOON_DATA_ROOT=str(base),TIBBER_QUARTER_BIN=str(self.bin))
            old=START-20*86400
            for name,values in [("import_counter",[100,150,200,210]),("export_counter",[20,20,25,30])]:
                (base/("tibber_"+name)).write_text(json.dumps({str(old+i*900):v for i,v in enumerate(values)}))
            def run(*args,extra=()):
                return subprocess.run([*shlex.split(os.environ.get("TEST_SHELL","sh")),
                    str(scripts/"collect-energy.sh"),"--source","counters","--from",str(old),
                    "--to",str(old+2700),*args,*extra],env=env,text=True,capture_output=True)
            r=run("--dry-run")
            self.assertEqual(r.returncode,0,r.stderr); self.assertIn(f"{old},{old+900},50,0",r.stdout)
            self.assertFalse((base/"writes").exists())
            # Existing conflict in export must prevent any import writes.
            (base/"tibber_export_energy").write_text(json.dumps({str(old):9}))
            r=run("--apply")
            self.assertNotEqual(r.returncode,0); self.assertIn("conflict",r.stderr)
            self.assertFalse((base/"writes").exists())
            self.assertFalse((base/"tsc/toon-tibber/rrd-install.lock").exists())
            # Existing matching data is preserved, missing quarters filled only.
            (base/"tibber_export_energy").write_text(json.dumps({str(old):0}))
            r=run("--apply")
            self.assertEqual(r.returncode,0,r.stderr)
            self.assertEqual(json.loads((base/"tibber_export_energy").read_text()),{str(old):0,str(old+900):5,str(old+1800):5})
            self.assertEqual(json.loads((base/"tibber_import_energy").read_text()),{str(old):50,str(old+900):50,str(old+1800):10})
            writes=(base/"writes").read_text()
            self.assertEqual(run("--apply").returncode,0)
            self.assertEqual((base/"writes").read_text(),writes)
            r=run("--dry-run",extra=("--from",str(START-400*86400),"--years","1"))
            self.assertNotEqual(r.returncode,0)
            # Later counter gaps cannot erase already calculated values.
            (base/"tibber_import_counter").write_text(json.dumps({str(old):100,str(old+2700):210}))
            r=run("--apply")
            self.assertEqual(r.returncode,0,r.stderr)
            self.assertEqual((base/"writes").read_text(),writes)
if __name__=="__main__":
    unittest.main()

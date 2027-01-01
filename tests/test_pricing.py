"""Price and settlement fixtures, no real token, network or thermostat."""
import csv
from datetime import datetime, timedelta, timezone
import io
import json
import os
from pathlib import Path
import shlex
import subprocess
import tempfile
import unittest
from zoneinfo import ZoneInfo

ROOT = Path(__file__).resolve().parents[1]
START = 1800000000
NOW = START + 1020

def sample(t=START, total=0.234567, energy=0.123456, tax=0.111111):
    return dict(startsAt=datetime.fromtimestamp(t,timezone.utc).isoformat(),
                total=total, energy=energy, tax=tax, currency="EUR")

def response(today=(), tomorrow=(), history=None):
    sub = {"priceInfo": {"today": list(today), "tomorrow": list(tomorrow)}}
    if history is not None:
        sub["priceInfoRange"] = {"nodes": list(history)}
    return {"data":{"viewer":{"homes":[{"currentSubscription":sub}]}}}

class PricingTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.work=tempfile.TemporaryDirectory()
        cls.addClassCleanup(cls.work.cleanup)
        cls.bin=Path(cls.work.name)/"toon-tibber-pricing"
        subprocess.run(["cc","-std=c99","-Wall","-Wextra","-Werror","-o",str(cls.bin),
                        str(ROOT/"src/pricing.c")],check=True)
    def run_json(self, obj, mode="--prices", extra=()):
        with tempfile.TemporaryDirectory() as d:
            p=Path(d)/"input.json"
            p.write_text(obj if isinstance(obj,str) else json.dumps(obj))
            return subprocess.run([str(self.bin),mode,str(p),*extra],text=True,capture_output=True)
    def rows(self,obj,mode="--prices",extra=()):
        r=self.run_json(obj,mode,extra)
        self.assertEqual(r.returncode,0,r.stderr)
        return list(csv.DictReader(io.StringIO(r.stdout)))
    def test_import_only_and_negative(self):
        rows=self.rows(response([sample(total=-0.012345,energy=-0.15)]))
        self.assertEqual(rows,[dict(start_epoch=str(START),import_price="-12345",
                                    spot_price="-150000",tax="111111",export_price="")])
    def test_explicit_export(self):
        self.assertEqual(self.rows(response([sample()]),extra=("-20000",))[0]["export_price"],"103456")
    def test_exact_decimal_ties_and_exponents(self):
        for value, expected in [(0.0000005,"1"),(-0.0000005,"-1"),(1.2345675,"1234568"),
                                (-1.2345675,"-1234568"),(1e-20,"0"),(1e2,"100000000")]:
            with self.subTest(value=value):
                self.assertEqual(self.rows(response([sample(total=value)]))[0]["import_price"],expected)
    def test_empty(self):
        self.assertEqual(self.rows(response()),[])
    def test_daily_dst(self):
        zone=ZoneInfo("Europe/Amsterdam")
        for date,count in [((2027,1,1),96),((2027,3,28),92),((2027,10,31),100)]:
            first=datetime(*date,tzinfo=zone)
            end=first+timedelta(days=1)
            slots=[]
            for t in range(int(first.timestamp()),int(end.timestamp()),900):
                p=sample(t)
                p["startsAt"]=datetime.fromtimestamp(t,zone).isoformat()
                slots.append(p)
            rows=self.rows(response(slots))
            self.assertEqual(len(rows),count)
            self.assertTrue(all(int(b["start_epoch"])-int(a["start_epoch"])==900
                                for a,b in zip(rows,rows[1:])))
    def test_iso_zero_fraction(self):
        p=sample(); p["startsAt"]=p["startsAt"].replace("+00:00",".000Z")
        self.assertEqual(self.rows(response([p]))[0]["start_epoch"],str(START))
    def test_history_and_missing_slots(self):
        rows=self.rows(response(history=[sample(START+1800),sample()]),"--history")
        self.assertEqual([r["start_epoch"] for r in rows],[str(START),str(START+1800)])
    def test_full_history(self):
        self.assertEqual(len(self.rows(response(history=[sample(START+i*900) for i in range(672)]),"--history")),672)
    def test_bad_json_rejects_all_output(self):
        p=sample()
        multi=response([p]); multi["data"]["viewer"]["homes"]*=2
        for bad in [{"errors":[{"message":"unauthenticated"}],"data":None},
                    dict(response([p]),errors=[]), multi, response([p,p]),
                    response([dict(p,currency="USD")]),response([dict(p,total=None)]),
                    response([dict(p,total=2147.483647)]),
                    response([dict(p,startsAt="2027-02-30T00:00:00+01:00")]),
                    response([dict(p,startsAt="2027-01-01T00:01:00Z")]),
                    response([dict(p,startsAt="2027-01-01T00:00:00.001Z")]),
                    response([dict(p,startsAt="2027-01-01T00:00:00")]),
                    '{"data":{},"data":{}}',json.dumps(response([p]))+"garbage"]:
            with self.subTest(bad=bad):
                r=self.run_json(bad)
                self.assertNotEqual(r.returncode,0)
                self.assertEqual(r.stdout,"")
    def test_signed_rrd_dump(self):
        r=self.run_json({str(START+900):None,str(START):-45,str(START+1800):2147483647},"--dump")
        self.assertEqual(r.stdout,f"{START},-45\n{START+900},\n{START+1800},\n")
    def test_settlement(self):
        with tempfile.TemporaryDirectory() as d:
            files=[]
            # Missing input must remain blank, even when counterpart equals zero.
            for i,values in enumerate(([1000,1,0,None,20,2147483646],
                                       [500,1,0,20,None,2147483646],
                                       [200000,-500,None,0,0,2147483646],
                                       [-100000,500,None,0,0,-2147483647])):
                p=Path(d)/str(i); p.write_text(json.dumps({str(START+j*900):v for j,v in enumerate(values)})); files.append(str(p))
            r=subprocess.run([str(self.bin),"--settle",*files],text=True,capture_output=True)
            self.assertEqual(r.returncode,0,r.stderr)
            rows=list(csv.DictReader(io.StringIO(r.stdout)))
            self.assertEqual([(x["import_cost"],x["export_revenue"]) for x in rows],
                             [("200000","-50000"),("-1","1"),("",""),("","0"),("0",""),("","")])
            Path(files[0]).write_text(json.dumps({str(START):100}))
            bad=subprocess.run([str(self.bin),"--settle",*files],text=True,capture_output=True)
            self.assertNotEqual(bad.returncode,0); self.assertEqual(bad.stdout,"")

    def test_wrappers(self):
        with tempfile.TemporaryDirectory() as d:
            base=Path(d); scripts=base/"scripts"; scripts.mkdir()
            for name in ("fetch-prices.sh","pricing-common.sh","settle-costs.sh"):
                (scripts/name).write_bytes((ROOT/"scripts"/name).read_bytes())
            (scripts/"rrd-install.sh").write_text("#!/bin/sh\necho 'All six loggers already installed and verified; no changes.'\n")
            (base/"tsc/toon-tibber").mkdir(parents=True)
            mock=base/"bin"; mock.mkdir()
            (mock/"date").write_text(f"#!/bin/sh\necho {NOW}\n")
            (mock/"stat").write_text("#!/bin/sh\necho stat-unavailable >&2\nexit 127\n")
            (mock/"curl").write_text("""#!/usr/bin/env python3
import json, os, sys
from pathlib import Path
from urllib.parse import urlparse, parse_qs
args=sys.argv[1:]; root=Path(os.environ["TOON_DATA_ROOT"])
if args[-1].startswith("https://"):
    assert "TOKEN" not in " ".join(args)
    assert "--config" in args
    assert "Authorization: Bearer fake.fixture.token" in sys.stdin.read()
    query=json.loads(args[args.index("--data")+1])["query"]
    assert "QUARTER_HOURLY" in query and query.count("{")==query.count("}")
    if "priceInfoRange" in query: assert "last:672" in query
    print((root/"api.json").read_text())
elif "getRrdData" in args[-1]:
    q=parse_qs(urlparse(args[-1]).query); logger=q["loggerName"][0]
    start,end=int(q["from"][0]),int(q["to"][0])
    path=root/logger
    saved=json.loads(path.read_text()) if path.exists() else {}
    result={str(t):saved.get(str(t)) for t in range(start+900,end+1,900)}
    if os.environ.get("BAD_READBACK") and saved and logger=="tibber_import_price":
        result[str(end)]=999
    print(json.dumps(result))
else:
    assert "action=setRrdData" in args and "rra=15min" in args
    target=next(a.split("=",1)[1] for a in args if a.startswith("loggerName="))
    payload=next(a.split("=",1)[1] for a in args if a.startswith("samples="))
    assert target in ["tibber_import_price","tibber_export_price","tibber_import_cost","tibber_export_revenue"]
    with (root/"writes").open("a") as f: print(target,payload,file=f)
    path=root/target
    saved=json.loads(path.read_text()) if path.exists() else {}
    saved.update(json.loads(payload)); path.write_text(json.dumps(saved))
    print('{"result":"ok"}')
""")
            for p in mock.iterdir(): p.chmod(0o755)
            env=dict(os.environ,PATH=str(mock)+":"+os.environ["PATH"],TOON_DATA_ROOT=str(base),TIBBER_PRICING_BIN=str(self.bin))
            api=base/"api.json"; api.write_text(json.dumps(response([sample()])))
            token=base/"tsc/toon-tibber/token"; token.write_text("fake.fixture.token\n"); token.chmod(0o600)
            def run(name,*args,**overrides):
                result=subprocess.run([*shlex.split(os.environ.get("TEST_SHELL","sh")),str(scripts/name),*args],
                                      env=dict(env,**overrides),text=True,capture_output=True)
                return result
            r=run("fetch-prices.sh")
            self.assertEqual(r.returncode,0,r.stderr); self.assertIn("234567",r.stdout)
            self.assertFalse((base/"writes").exists())
            r=run("fetch-prices.sh","--apply")
            self.assertEqual(r.returncode,0,r.stderr)
            self.assertFalse((base/"tibber_export_price").exists())
            r=run("fetch-prices.sh","--apply","--export-adjustment","-20000")
            self.assertEqual(r.returncode,0,r.stderr)
            writes=(base/"writes").read_text()
            self.assertIn("tibber_import_price",writes); self.assertIn("tibber_export_price",writes)
            r=run("fetch-prices.sh","--apply","--export-adjustment","-20000")
            self.assertEqual(r.returncode,0,r.stderr)
            self.assertEqual((base/"writes").read_text(),writes)
            api.write_text(json.dumps(response()))
            r=run("fetch-prices.sh","--apply")
            self.assertEqual(r.returncode,0,r.stderr); self.assertIn("No prices available",r.stderr)
            self.assertEqual((base/"writes").read_text(),writes)
            api.write_text(json.dumps(response(history=[sample()])))
            r=run("fetch-prices.sh","--dry-run","--history-days","7")
            self.assertEqual(r.returncode,0,r.stderr); self.assertIn("234567",r.stdout)
            api.write_text(json.dumps(response([sample(START+10*86400)])))
            r=run("fetch-prices.sh","--apply")
            self.assertNotEqual(r.returncode,0); self.assertIn("outside safe",r.stderr)
            api.write_text(json.dumps({"errors":[{"message":"unauthenticated"}]}))
            r=run("fetch-prices.sh","--apply")
            self.assertNotEqual(r.returncode,0)
            self.assertEqual((base/"writes").read_text(),writes)
            # Store a valid energy quarter and test signed cost and revenue reconciliation.
            for name,value in [("import_energy",1000),("export_energy",500)]:
                (base/("tibber_"+name)).write_text(json.dumps({str(START):value}))
            r=run("settle-costs.sh","--days","1")
            self.assertEqual(r.returncode,0,r.stderr); self.assertIn(f"{START},234567,51728",r.stdout)
            r=run("settle-costs.sh","--days","1","--apply")
            self.assertEqual(r.returncode,0,r.stderr)
            self.assertEqual(json.loads((base/"tibber_import_cost").read_text()),{str(START):234567})
            self.assertEqual(json.loads((base/"tibber_export_revenue").read_text()),{str(START):51728})
            # Reconcile a completed older quarter using only archived
            # price and energy data (no live API request).
            old=START-20*86400
            for name,value in [("import_energy",10),("export_energy",4),("import_price",100000),("export_price",-50000)]:
                path=base/("tibber_"+name)
                saved=json.loads(path.read_text())
                saved[str(old)]=value
                path.write_text(json.dumps(saved))
            r=run("settle-costs.sh","--from",str(old),"--to",str(old+900),"--apply")
            self.assertEqual(r.returncode,0,r.stderr)
            self.assertEqual(json.loads((base/"tibber_import_cost").read_text())[str(old)],1000)
            self.assertEqual(json.loads((base/"tibber_export_revenue").read_text())[str(old)],-200)
            r=run("settle-costs.sh","--from",str(old),"--to",str(NOW))
            self.assertNotEqual(r.returncode,0)
            writes=(base/"writes").read_text()
            r=run("settle-costs.sh","--days","1","--apply")
            self.assertEqual(r.returncode,0,r.stderr); self.assertEqual((base/"writes").read_text(),writes)
            api.write_text(json.dumps(response([sample(total=0.4)])))
            r=run("fetch-prices.sh","--apply",BAD_READBACK="1")
            self.assertNotEqual(r.returncode,0); self.assertIn("Readback mismatch",r.stderr)
            self.assertFalse((base/"tsc/toon-tibber/rrd-install.lock").exists())
            token.chmod(0o644)
            r=run("fetch-prices.sh")
            self.assertNotEqual(r.returncode,0); self.assertIn("mode 600",r.stderr)
            self.assertNotIn("fake.fixture.token",r.stderr)
            token.chmod(0o400)
            r=run("fetch-prices.sh")
            self.assertEqual(r.returncode,0,r.stderr)
            symlink=token.with_name("token-link")
            symlink.symlink_to(token)
            r=run("fetch-prices.sh","--token-file",str(symlink))
            self.assertNotEqual(r.returncode,0); self.assertIn("symlinked",r.stderr)
            # Simulate another numeric owner, independently of the test host UID.
            (mock/"ls").write_text(f"#!/bin/sh\necho '-r-------- 1 {os.getuid()+1} 0 20 Jan 1 00:00 token'\n")
            (mock/"ls").chmod(0o755)
            r=run("fetch-prices.sh")
            self.assertNotEqual(r.returncode,0); self.assertIn("mode 600",r.stderr)

if __name__=="__main__":
    unittest.main()

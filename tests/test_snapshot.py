"""Read-only RRD snapshot fixtures; no real meter or HTTP calls."""
from datetime import datetime, time, timedelta
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from zoneinfo import ZoneInfo
from shell_fixture import run_shell_fixture

ROOT = Path(__file__).resolve().parents[1]
ZONE = ZoneInfo("Europe/Amsterdam")
NAMES = ("import_energy", "export_energy", "import_price", "export_price",
         "import_cost", "export_revenue")
VALUES = (1000, 500, -123456, 100000, -123456, 50000)


def bounds(dt, history):
    now = int(dt.timestamp())
    first = datetime.combine(dt.date()-timedelta(days=history), time(), ZONE)
    last = datetime.combine(dt.date()+timedelta(days=2), time(), ZONE)
    return now, int(first.timestamp()), (now-120)//900*900-900, int(last.timestamp())-900


class SnapshotTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.work = tempfile.TemporaryDirectory()
        cls.addClassCleanup(cls.work.cleanup)
        cls.bin = Path(cls.work.name)/"toon-tibber-pricing"
        subprocess.run(["cc", "-std=c99", "-Wall", "-Wextra", "-Werror",
                        "-o", str(cls.bin), str(ROOT/"src/pricing.c")], check=True)

    def cli(self, *args):
        return subprocess.run([str(self.bin), *map(str,args)], text=True, capture_output=True)

    def fixtures(self, folder, dt, history=7, mutate=None):
        now, start, completed, price_end = bounds(dt, history)
        paths = []
        for i, name in enumerate(NAMES):
            end = price_end if i in (2,3) else completed
            if end < start:
                paths.append("-")
                continue
            data = {str(t): VALUES[i] for t in range(start, end+1, 900)}
            if mutate:
                data = mutate(i, data)
            p = folder/name
            p.write_text(json.dumps(data) if not isinstance(data,str) else data)
            paths.append(p)
        return now, paths

    def snapshot(self, dt, history=7, mutate=None):
        with tempfile.TemporaryDirectory() as d:
            now, paths = self.fixtures(Path(d),dt,history,mutate)
            return self.cli("--snapshot",now,history,*paths)

    def test_calendar_range_and_offsets(self):
        for date,count in [((2027,1,2),96),((2027,3,28),92),((2027,10,31),100),
                           ((2028,2,29),96),((2027,1,1),96)]:
            dt = datetime(*date,12,tzinfo=ZONE)
            now,start,completed,price_end = bounds(dt,7)
            r = self.cli("--snapshot-range",now,7)
            self.assertEqual(r.returncode,0,r.stderr)
            self.assertEqual(r.stdout.strip(),f"{start} {completed} {price_end}")
            r = self.snapshot(dt)
            self.assertEqual(r.returncode,0,r.stderr)
            obj=json.loads(r.stdout)
            self.assertEqual(obj["version"],1)
            self.assertEqual(obj["mode"],"live")
            self.assertEqual(obj["generatedAt"],now)
            self.assertEqual(len(obj["days"]),9)
            self.assertEqual(len(obj["days"][7]["slots"]),count)
            for day in obj["days"]:
                for k,slot in enumerate(day["slots"]):
                    t=day["start"]+k*900
                    local=datetime.fromtimestamp(t,ZONE)
                    self.assertEqual(local.date().isoformat(),day["date"])
                    self.assertEqual(slot[0],local.utcoffset().total_seconds()//60)
                    self.assertEqual(slot[1:],list(VALUES) if t<=completed else
                                     [None,None,VALUES[2],VALUES[3],None,None])
            self.assertLess(len(r.stdout),200000)

    def test_midnight_without_completed_today(self):
        dt=datetime(2027,3,28,0,1,tzinfo=ZONE)
        r=self.snapshot(dt,0)
        self.assertEqual(r.returncode,0,r.stderr)
        obj=json.loads(r.stdout)
        self.assertEqual(len(obj["days"]),2)
        self.assertEqual(obj["days"][0]["slots"][0],[60,None,None,-123456,100000,None,None])

    def test_missing_and_stale_cost(self):
        dt=datetime(2027,1,2,12,tzinfo=ZONE)
        def mutate(i,d):
            keys=list(d)
            if i==0: d[keys[0]]=0; d[keys[1]]=None; d[keys[2]]=2147483647
            if i==4: d[keys[0]]=0; d[keys[3]]=999
            if i==3: d[keys[4]]=None
            return d
        r=self.snapshot(dt,0,mutate)
        self.assertEqual(r.returncode,0,r.stderr)
        slots=json.loads(r.stdout)["days"][0]["slots"]
        self.assertEqual(slots[0][1],0)
        self.assertEqual(slots[0][5],0)
        self.assertIsNone(slots[1][1])
        self.assertIsNone(slots[1][5])
        self.assertIsNone(slots[2][1])
        self.assertIsNone(slots[3][5])
        self.assertIsNone(slots[4][4])
        self.assertIsNone(slots[4][6])

    def test_invalid_archive_rejects_all_output(self):
        dt=datetime(2027,1,2,12,tzinfo=ZONE)
        def corrupt(c):
            def change(i,d):
                if i!=0:return d
                k=next(iter(d))
                if c=="missing": del d[k]
                if c=="range": d[str(int(k)-900)]=d.pop(k)
                if c=="negative": d[k]=-1
                if c=="fraction": d[k]=0.5
                if c=="duplicate": return '{"'+k+'":1,"'+k+'":2}'
                if c=="error": return '{"result":"error"}'
                return d
            return change
        for c in ["missing","range","negative","fraction","duplicate","error"]:
            with self.subTest(c=c):
                r=self.snapshot(dt,0,corrupt(c))
                self.assertNotEqual(r.returncode,0)
                self.assertEqual(r.stdout,"")

    def test_bounds_reject_invalid(self):
        for now,days in [(0,7),(2147483647,0),(1798844400,8),(1798844400,-1),
                         (1798844400,"07"),(1577836800,7)]:
            r=self.cli("--snapshot-range",now,days)
            self.assertNotEqual(r.returncode,0)
            self.assertEqual(r.stdout,"")

    def test_read_only_wrapper(self):
        dt=datetime(2027,1,2,12,tzinfo=ZONE)
        now,start,completed,price_end=bounds(dt,0)
        with tempfile.TemporaryDirectory() as d:
            base=Path(d); ram=base/"ram"; ram.mkdir()
            mock=base/"mock"; mock.mkdir()
            (mock/"date").write_text(f"#!/bin/sh\necho {now}\n")
            (mock/"df").write_text(
                '#!/bin/sh\nif [ "${BAD_FS:-}" = yes ]; then echo "ubi0:rootfs 99999 1 99998 1% /"; '
                'elif [ "${LOW_RAM:-}" = yes ]; then echo "tmpfs 4096 1 4095 1% /tmp"; '
                'else echo "tmpfs 65536 1024 64512 2% /tmp"; fi\n')
            (mock/"curl").write_text("""#!/usr/bin/env python3
import json,os,sys
from pathlib import Path
from urllib.parse import urlparse,parse_qs
args=sys.argv[1:]
assert args[:4]==['-q','-fsS','--noproxy','*']
assert '-m' in args and '--max-filesize' in args
assert not any('setRrdData' in x for x in args)
u=urlparse(args[-1])
assert (u.scheme,u.netloc,u.path)==('http','127.0.0.1','/hcb_rrd')
q=parse_qs(u.query)
assert q['action']==['getRrdData'] and q['rra']==['15min'] and q['nullForNaN']==['1']
logger=q['loggerName'][0]
names=('import_energy','export_energy','import_price','export_price','import_cost','export_revenue')
values=(1000,500,-123456,100000,-123456,50000)
i=names.index(logger.removeprefix('tibber_'))
start,end=int(q['from'][0]),int(q['to'][0])
assert start==int(os.environ['FIRST'])-900
assert end==int(os.environ['PRICE_END' if i in (2,3) else 'COMPLETED'])
with open(Path(os.environ['TOON_SNAPSHOT_RAM']).parent/'queries','a') as f: print(logger,file=f)
if os.environ.get('FAIL_READ')==logger: sys.exit(22)
data={str(t):values[i] for t in range(start+900,end+1,900)}
if os.environ.get('BAD_RANGE')==logger: del data[str(end)]
print(json.dumps(data))
""")
            for p in mock.iterdir(): p.chmod(0o755)
            env=dict(os.environ,PATH=str(mock)+":"+os.environ["PATH"],TOON_SNAPSHOT_RAM=str(ram),
                     TIBBER_PRICING_BIN=str(self.bin),FIRST=str(start),
                     COMPLETED=str(completed),PRICE_END=str(price_end))
            def run(*args,**more):
                return run_shell_fixture(ROOT/"scripts/publish-snapshot.sh","--history-days","0",*args,
                                         mock_dir=mock,env=dict(env,**more),text=True,capture_output=True)
            target=ram/"toon-tibber-live.json"
            target.write_text("previous")
            r=run(); self.assertEqual(r.returncode,0,r.stderr)
            self.assertEqual(json.loads(r.stdout)["mode"],"live")
            self.assertEqual(target.read_text(),"previous")
            self.assertEqual((base/"queries").read_text().splitlines(),["tibber_"+n for n in NAMES])
            r=run("--publish"); self.assertEqual(r.returncode,0,r.stderr)
            self.assertEqual(json.loads(target.read_text())["generatedAt"],now)
            previous=target.read_bytes()
            for overrides in [dict(FAIL_READ="tibber_export_price"),dict(BAD_RANGE="tibber_export_revenue"),
                              dict(BAD_FS="yes"),dict(LOW_RAM="yes")]:
                r=run("--publish",**overrides)
                self.assertNotEqual(r.returncode,0,r.stderr)
                self.assertEqual(target.read_bytes(),previous)
                self.assertEqual(list(ram.iterdir()),[target])
            lock=ram/"toon-tibber-snapshot.lock"; lock.mkdir()
            r=run("--publish"); self.assertNotEqual(r.returncode,0)
            self.assertTrue(lock.exists()); lock.rmdir()
            target.unlink()
            target.symlink_to(base/"unrelated")
            r=run("--publish"); self.assertNotEqual(r.returncode,0)
            self.assertFalse((base/"unrelated").exists())


if __name__=="__main__":
    unittest.main()

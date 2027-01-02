"""Calendar rollups and manual read-only publisher fixtures."""
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from zoneinfo import ZoneInfo
from shell_fixture import run_shell_fixture

ROOT=Path(__file__).resolve().parents[1]
ZONE=ZoneInfo("Europe/Amsterdam")
VALUES=(1000,500,200000,-100000,200000,-50000)


class SummaryTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.work=tempfile.TemporaryDirectory()
        cls.addClassCleanup(cls.work.cleanup)
        cls.bin=Path(cls.work.name)/"pricing"
        subprocess.run(["cc","-std=c99","-Wall","-Wextra","-Werror","-o",str(cls.bin),
                        str(ROOT/"src/pricing.c")],check=True)

    def cli(self,*args):
        return subprocess.run([str(self.bin),*map(str,args)],text=True,capture_output=True)

    def test_calendar_full_year(self):
        for year in (2027,2028):
            # End of year, last quarter still incomplete.
            now=int(datetime(year,12,31,23,59,tzinfo=ZONE).timestamp())
            r=self.cli("--summary-plan",now)
            self.assertEqual(r.returncode,0,r.stderr)
            rows=[tuple(map(int,line.split())) for line in r.stdout.splitlines()]
            start=int(datetime(year,1,1,tzinfo=ZONE).timestamp())
            through=(now-120)//900*900
            self.assertEqual(rows[0][0],start)
            self.assertEqual(rows[-1][1]+900,through)
            for i,(a,b) in enumerate(rows):
                self.assertLessEqual((b-a)//900+1,672)
                self.assertEqual(datetime.fromtimestamp(a,ZONE).month,datetime.fromtimestamp(b,ZONE).month)
                if i: self.assertEqual(a,rows[i-1][1]+900)
            # Synthetic valid chunk totals exercise 64-bit counts/sums and
            # all 12 month boundaries without making any network request.
            with tempfile.TemporaryDirectory() as d:
                p=Path(d)/"rows"
                p.write_text("".join(f"{a} {b} "+" ".join(f"{(b-a)//900+1} {((b-a)//900+1)*v}" for v in (2147483646,500,200000,-50000))+"\n" for a,b in rows))
                r=self.cli("--summary-json",now,p)
                self.assertEqual(r.returncode,0,r.stderr)
                data=json.loads(r.stdout)
                self.assertEqual(data["year"],year)
                self.assertEqual(len(data["months"]),12)
                for m,item in enumerate(data["months"],1):
                    self.assertEqual(item["month"],m)
                    first=int(datetime(year,m,1,tzinfo=ZONE).timestamp())
                    last=int(datetime(year+(m==12),m%12+1,1,tzinfo=ZONE).timestamp())
                    count=(min(last,through)-first)//900
                    self.assertEqual(item["expected"],count)
                    self.assertEqual(item["metrics"][0],[count,count*2147483646])
                    self.assertEqual(item["metrics"][3],[count,count*-50000])
                p.write_text(p.read_text().splitlines()[0]+"\n")
                r=self.cli("--summary-json",now,p)
                self.assertNotEqual(r.returncode,0)
                self.assertEqual(r.stdout,"")

    def test_no_completed_quarter_and_month_boundary(self):
        for date,expected in [(datetime(2027,1,1,0,1,tzinfo=ZONE),0),
                              (datetime(2027,2,1,0,1,tzinfo=ZONE),31*96-1)]:
            now=int(date.timestamp())
            r=self.cli("--summary-plan",now)
            self.assertEqual(r.returncode,0,r.stderr)
            lines=[tuple(map(int,line.split())) for line in r.stdout.splitlines()]
            self.assertEqual(sum((b-a)//900+1 for a,b in lines),expected)
            with tempfile.TemporaryDirectory() as d:
                p=Path(d)/"rows"
                p.write_text("".join(f"{a} {b} 0 0 0 0 0 0 0 0\n" for a,b in lines))
                s=json.loads(self.cli("--summary-json",now,p).stdout)
                self.assertEqual(s["months"][-1]["expected"],0)
                self.assertEqual(s["months"][-1]["metrics"],[[0,None]]*4)

    def test_chunk_missing_stale_and_negative(self):
        start=int(datetime(2027,1,2,tzinfo=ZONE).timestamp())
        end=start+900*3
        with tempfile.TemporaryDirectory() as d:
            paths=[]
            for i,v in enumerate(VALUES):
                p=Path(d)/str(i); paths.append(p)
                data={str(t):v for t in range(start,end+1,900)}
                if i==0: data[str(start)]=None
                if i==4: data[str(start+900)]=999
                if i==3: data[str(start+1800)]=None
                p.write_text(json.dumps(data))
            r=self.cli("--summary-chunk",start,end,*paths)
            self.assertEqual(r.returncode,0,r.stderr)
            self.assertEqual(list(map(int,r.stdout.split())),[start,end,3,3000,4,2000,2,400000,3,-150000])
            paths[1].write_text('{"result":"error"}')
            r=self.cli("--summary-chunk",start,end,*paths)
            self.assertNotEqual(r.returncode,0)
            self.assertEqual(r.stdout,"")

    def test_publisher_read_only_and_preserves_previous(self):
        now=int(datetime(2027,1,2,12,tzinfo=ZONE).timestamp())
        with tempfile.TemporaryDirectory() as d:
            base=Path(d); ram=base/"ram"; ram.mkdir()
            mock=base/"mock"; mock.mkdir()
            (mock/"date").write_text(f"#!/bin/sh\necho {now}\n")
            (mock/"sleep").write_text("#!/bin/sh\nexit 0\n")
            (mock/"df").write_text("#!/bin/sh\necho 'tmpfs 65536 1024 64512 2% /tmp'\n")
            (mock/"curl").write_text("""#!/usr/bin/env python3
import os,sys,json
from urllib.parse import urlparse,parse_qs
u=urlparse(sys.argv[-1]); q=parse_qs(u.query)
assert (u.scheme,u.netloc,u.path)==('http','127.0.0.1','/hcb_rrd')
assert q['action']==['getRrdData'] and q['rra']==['15min'] and q['nullForNaN']==['1']
names=('import_energy','export_energy','import_price','export_price','import_cost','export_revenue')
values=(1000,500,200000,-100000,200000,-50000)
i=names.index(q['loggerName'][0].removeprefix('tibber_'))
if os.environ.get('FAIL_READ')==str(i): sys.exit(22)
a,b=int(q['from'][0])+900,int(q['to'][0]); assert 0<=(b-a)//900<672
print(json.dumps({str(t):values[i] for t in range(a,b+1,900)}))
""")
            for p in mock.iterdir(): p.chmod(0o755)
            env=dict(os.environ,PATH=str(mock)+":"+os.environ["PATH"],TOON_SNAPSHOT_RAM=str(ram),
                     TIBBER_PRICING_BIN=str(self.bin))
            def run(*args,**more):
                return run_shell_fixture(ROOT/"scripts/publish-summary.sh",*args,mock_dir=mock,
                                         env=dict(env,**more),text=True,capture_output=True)
            target=ram/"toon-tibber-summary.json"
            target.write_text("previous")
            r=run(); self.assertEqual(r.returncode,0,r.stderr)
            self.assertEqual(json.loads(r.stdout)["year"],2027)
            self.assertEqual(target.read_text(),"previous")
            r=run("--publish"); self.assertEqual(r.returncode,0,r.stderr)
            previous=target.read_bytes()
            r=run("--publish",FAIL_READ="5"); self.assertNotEqual(r.returncode,0)
            self.assertEqual(target.read_bytes(),previous)
            self.assertEqual(list(ram.iterdir()),[target])


if __name__=="__main__":
    unittest.main()

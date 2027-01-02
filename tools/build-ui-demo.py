#!/usr/bin/env python3
"""Build a self-contained, frozen, synthetic native QML trial. Host only."""
import argparse
import hashlib
import importlib.util
import json
from pathlib import Path
import shutil
import tarfile
import tempfile

ROOT = Path(__file__).resolve().parents[1]
# A fixed synthetic local day with previous/tomorrow and completed quarters.
NOW = 1798887600
APP_NAME = "tibber-demo-0.1.3"


def build(output):
    spec = importlib.util.spec_from_file_location("mock_snapshot", ROOT/"tools/mock-snapshot.py")
    mock = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mock)
    demo = mock.snapshot(NOW)
    demo["days"] = demo["days"][-3:]
    # Frozen synthetic summary: one previous day plus completed quarters today.
    metrics = [[0, 0] for _ in range(4)]
    expected = 0
    for d in demo["days"][:2]:
        for i, slot in enumerate(d["slots"]):
            if d["start"]+i*900+900 > NOW-120:
                continue
            expected += 1
            for j, k in enumerate((1,2,5,6)):
                if slot[k] is not None:
                    metrics[j][0] += 1
                    metrics[j][1] += slot[k]
    # Include the prior year boundary only in the daily view; the fixture
    # date is January 2 and the two completed-day portions are in January.
    summary = dict(version=1, generatedAt=NOW, year=2027, through=(NOW-120)//900*900,
                   offset=60, months=[dict(month=1, expected=expected, metrics=metrics)])
    with tempfile.TemporaryDirectory() as tmp:
        pkg = Path(tmp)/"toon-tibber-ui-demo"
        app = pkg/"tibber"
        shutil.copytree(ROOT/"app/tibber", app)
        # Reuse the native registration, UI components, and decoder. Replace
        # only the source and refresh logic in the staged demo copy.
        p = app/"TibberApp.qml"
        qml = p.read_text()
        anchor = '    FileIO { id: snapshot;'
        if qml.count(anchor) != 1 or qml.count("import FileIO 1.0") != 1:
            raise RuntimeError("Unexpected app source; review demo generator")
        qml = qml[:qml.index(anchor)] + '''    function refresh() {
        // Frozen demo uses no external files, network or backend.
        if (tibberData.ok) return
        tibberData = Model.decode(Demo.snapshot(), Demo.now)
        tibberSummary = Model.summaryDecode(Demo.summary(), Demo.now)
    }
    Component.onCompleted: refresh()
    // Refresh only picker icons after the native chooser is constructed.
    Timer { interval: 10000; repeat:true; running:true; onTriggered:root.refreshPicker() }
}
'''
        qml = qml.replace('import FileIO 1.0','import "DemoData.js" as Demo')
        p.write_text(qml)
        # Always label the totals view as synthetic, including when its
        # fixture is unavailable. The daily model and metric tiles already
        # show DEMO from the demo snapshot.
        p = app/"TibberSummary.qml"
        s = p.read_text()
        old = 'text:root.model.ok ? (root.selected<0?'
        if s.count(old) != 1:
            raise RuntimeError("Unexpected summary source; review demo generator")
        p.write_text(s.replace(old, 'text:root.model.ok ? "DEMO • "+(root.selected<0?'))
        # Dedicated demo category, short labels, and demo-marked fallback.
        p = app/"TibberPicker.qml"
        p.write_text(p.read_text().replace('name:"Tibber"', 'name:"Tibber demo"'))
        p = app/"TibberApp.qml"
        p.write_text(p.read_text().replace('thumbLabel:label,',
            'thumbLabel:pickerCategory === "general" ? "D "+label : label,'))
        p = app/"TibberSettingsFrame.qml"
        p.write_text(p.read_text().replace("Tibber • development preview","Tibber • DEMO (simulated data)"))
        (app/"DemoData.js").write_text(
            "var now = "+str(NOW)+";\nfunction snapshot() { return "+
            json.dumps(json.dumps(demo,separators=(",",":")))+"; }\nfunction summary() { return "+
            json.dumps(json.dumps(summary,separators=(",",":")))+"; }\n")
        (app/"DEMO").write_text(APP_NAME+"\n")
        shutil.copyfile(ROOT/"packaging/ui-demo.sh", pkg/"ui-demo.sh")
        files=sorted(app.iterdir())+[pkg/"ui-demo.sh"]
        manifest="".join(hashlib.sha256(p.read_bytes()).hexdigest()+"  "+str(p.relative_to(pkg))+"\n" for p in files)
        (pkg/"SHA256SUMS").write_text(manifest)
        output.parent.mkdir(parents=True,exist_ok=True)
        with tarfile.open(output,"w:gz") as tar:
            tar.add(pkg,arcname=pkg.name)
    print(output)


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output",type=Path,default=ROOT/"dist/toon-tibber-ui-demo-0.1.3.tar.gz")
    args=parser.parse_args()
    build(args.output)

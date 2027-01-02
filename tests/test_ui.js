const assert = require("node:assert/strict");
const fs = require("node:fs");
const vm = require("node:vm");
const cp = require("node:child_process");
const path = require("node:path");
const root = path.join(__dirname,"..");
const context = vm.createContext({});
vm.runInContext(fs.readFileSync(path.join(root,"app/tibber/Model.js"),"utf8"),context);
const M=context;
function fixture(iso, missing=false) {
    const now=Date.parse(iso)/1000;
    const raw=cp.execFileSync("python3",[path.join(root,"tools/mock-snapshot.py"),"--now",String(now),...(missing?["--missing"]:[])],{encoding:"utf8"});
    return {now,raw,obj:JSON.parse(raw)};
}
let f=fixture("2027-01-02T18:17:00+01:00");
let model=M.decode(f.raw,f.now);
assert.equal(model.ok,true);
assert.equal(model.demo,true);
assert.equal(model.days.length,9);
assert.equal(model.todayIndex,7);
assert.equal(model.current.label,"18:15");
assert.equal(model.current.importWh,null);
let t=model.days[7].totals;
assert.equal(t.importWh.count,t.expected);
assert.equal(t.net,t.importCost.value-t.exportRevenue.value);
assert.ok(model.days[7].importScale.min<0);
assert.ok(model.days[7].importScale.max>0);
assert.equal(model.days[8].totals.net,null);
assert.equal(model.days[8].totals.importWh.value,null);
assert.equal(M.decode(f.raw,f.now+181).ok,false);
assert.equal(M.decode(f.raw,f.now-31).ok,false);
assert.equal(M.decode("{}",f.now).ok,false);
assert.equal(M.decode("not JSON",f.now).ok,false);
for(const [date,length] of [["2027-03-28T15:00:00+02:00",92],["2027-10-31T15:00:00+01:00",100]]) {
    let d=fixture(date);
    let parsed=M.decode(d.raw,d.now);
    assert.equal(parsed.ok,true);
    assert.equal(parsed.days[7].slots.length,length);
    let repeated=parsed.days[7].slots.filter(s=>s.label==="02:15");
    assert.equal(repeated.length,length===92?0:2);
    if(length===100) assert.notEqual(repeated[0].offset,repeated[1].offset);
}
let missing=fixture("2027-01-02T18:17:00+01:00",true);
let mt=M.decode(missing.raw,missing.now).days[7].totals;
assert.ok(mt.importWh.count<mt.expected);
assert.equal(mt.net,null);
assert.ok(mt.importWh.value>0);
const invalid = mutate => {
    const data=JSON.parse(f.raw); mutate(data);
    assert.equal(M.decode(JSON.stringify(data),f.now).ok,false);
};
invalid(d=>d.days[7].slots[0][1]=-1);
invalid(d=>d.days[7].slots[0][3]=2147483647);
invalid(d=>d.days[7].slots[0][3]="0");
invalid(d=>d.days[7].slots[0][0]=0);
invalid(d=>d.days[7].slots.pop());
invalid(d=>d.days[7].start+=900);
invalid(d=>d.days[7].slots[0][0]=120);
invalid(d=>d.days[7].date="2027-02-02");
invalid(d=>d.version=2);
invalid(d=>d.mode="unknown");
invalid(d=>d.days=[]);
assert.equal(M.price(0),"€0.000");
assert.equal(M.price(null),"--");
assert.equal(M.money(-10000),"€-0.01");
const row={completed:true,importWh:0,exportWh:0,importCost:0,exportRevenue:0};
assert.equal(M.totals([row]).net,0);
assert.equal(M.totals([{...row,exportRevenue:-100}]).net,100);
assert.equal(M.totals([{...row,exportRevenue:null}]).net,null);
assert.equal(M.metric(M.empty("No data"),"energy").value,"--");
assert.equal(M.metric(model,"price").unit,"/kWh");
console.log("UI snapshot, DST, negative/missing/zero, coverage and tile fixtures passed");
let staleCost=JSON.parse(f.raw);
staleCost.days[7].slots[0][5]=123;
let reconciled=M.decode(JSON.stringify(staleCost),f.now);
assert.equal(reconciled.days[7].slots[0].importCost,null);
assert.equal(reconciled.days[7].totals.net,null);
assert.equal(M.settled(1,-500),-1);
assert.equal(M.settled(2147483646,2147483646),null);
// Test actual registration functions with the same mocked registry approach as EcoFlow.
const qml=fs.readFileSync(path.join(root,"app/tibber/TibberApp.qml"),"utf8");
const init=qml.slice(qml.indexOf("    function init()"),qml.indexOf("    FileIO"));
function registration(bridge) {
    const calls=[], refreshes=[];
    const native=vm.createContext({
        registry:{registerWidget:(...a)=>{calls.push(a);return calls.length;}},
        Qt:{resolvedUrl:s=>s,createComponent:s=>({status:bridge?1:3,createObject:()=>bridge})},
        Component:{Ready:1},root:{},overviewUrl:"TibberOverview.qml",
        pickerBridge:null,pickerCategory:"general",pickerWidgets:[]
    });
    if(bridge) bridge.refreshIcons=(...a)=>refreshes.push(a);
    vm.runInContext(init+"\ninit()",native);
    assert.equal(calls.filter(a=>a[0]==="tile").length,5);
    assert.equal(calls.filter(a=>a[0]==="screen").length,1);
    assert.equal(calls.filter(a=>a[0]==="settingsFrame").length,1);
    for(const tile of calls.filter(a=>a[0]==="tile")) {
        assert.equal(tile[4].thumbCategory,bridge?"tscTibber":"general");
        assert.equal(tile[4].thumbIcon,"qrc:/apps/statusUsage/drawables/tile_elec_thumb.svg");
        assert.ok(tile[4].thumbLabel.length<=8);
        assert.ok(fs.existsSync(path.join(root,"app/tibber",tile[1])));
    }
    assert.equal(native.pickerWidgets.length,5);
    if(bridge) {
        assert.equal(refreshes.length,1);
        assert.equal(refreshes[0][0],"tscTibber");
        assert.equal(refreshes[0][2],native.root);
    }
}
registration(null);
registration({selectCategory:()=>"tscTibber"});
const picker=fs.readFileSync(path.join(root,"app/tibber/TibberPicker.qml"),"utf8");
const owner={}, other={};
const keys=["price","import","export","cost","graph"];
const images=keys.map(key=>({iconKey:key,status:1,source:"picker-"+key+".png"}));
const tiles=keys.map((key,i)=>({tileWidgetInfo:{context:owner,uid:i+1},iconSource:"stock"}));
const unrelated={tileWidgetInfo:{context:other,uid:1},iconSource:"other"};
const unknown={tileWidgetInfo:{context:owner,uid:99},iconSource:"unknown"};
const categories={general:{instance:{type:"general",addNewThumbnail:()=>{},thumbnailContainerChildren:[unrelated]}}};
const bridge=vm.createContext({HomeApp:{tileCategories:categories},categoryKey:"tscTibber",
    Image:{Ready:1},icons:{count:images.length,itemAt:i=>images[i]}});
vm.runInContext(picker.slice(picker.indexOf("    function selectCategory()"),picker.indexOf("    Repeater")),bridge);
assert.equal(bridge.selectCategory(),"tscTibber");
assert.equal(categories.tscTibber.name,"Tibber");
assert.equal(bridge.selectCategory(),"general"); // never overwrite existing category
categories.tscTibber.instance={thumbnailContainerChildren:[...tiles,unrelated,unknown]};
const widgets=keys.map((key,i)=>({uid:i+1,key}));
images[0].status=2;
bridge.refreshIcons("tscTibber",widgets,owner);
assert.equal(tiles[0].iconSource,"stock");
assert.equal(tiles[1].iconSource,"picker-import.png");
images[0].status=1;
bridge.refreshIcons("tscTibber",widgets,owner);
for (let i=0;i<keys.length;i++) {
    assert.equal(tiles[i].iconSource,images[i].source);
    const png=fs.readFileSync(path.join(root,"app/tibber",images[i].source));
    assert.equal(png.readUInt32BE(16),40);
    assert.equal(png.readUInt32BE(20),40);
}
assert.equal(unrelated.iconSource,"other");
assert.equal(unknown.iconSource,"unknown");
delete categories.tscTibber;
categories.general.instance.thumbnailContainerChildren=[];
assert.equal(bridge.selectCategory(),"general");
assert.equal(categories.tscTibber,undefined);
console.log("Settlement consistency, native registry and optional picker bridge fixtures passed");
// Feed the real C snapshot output through the actual QML JS model.
const tmp=fs.mkdtempSync(path.join(require("node:os").tmpdir(),"tibber-live-fixture-"));
try {
    const bin=path.join(tmp,"pricing");
    cp.execFileSync("cc",["-std=c99","-Wall","-Wextra","-Werror","-o",bin,path.join(root,"src/pricing.c")]);
    for (const [iso,quarters] of [["2027-01-02T18:17:00+01:00",96],
                                  ["2027-03-28T15:00:00+02:00",92],
                                  ["2027-10-31T15:00:00+01:00",100]]) {
        const now=Date.parse(iso)/1000;
        const [start,closed,end]=cp.execFileSync(bin,["--snapshot-range",String(now),"0"],{encoding:"utf8"}).trim().split(" ").map(Number);
        const paths=[1000,500,200000,-100000,200000,-50000].map((value,i)=>{
            const data={};
            for(let t=start;t<=(i===2||i===3?end:closed);t+=900) data[t]=value;
            const p=path.join(tmp,String(i)); fs.writeFileSync(p,JSON.stringify(data)); return p;
        });
        const raw=cp.execFileSync(bin,["--snapshot",String(now),"0",...paths],{encoding:"utf8"});
        const live=M.decode(raw,now);
        assert.equal(live.ok,true);
        assert.equal(live.demo,false);
        assert.equal(live.days[0].slots.length,quarters);
        assert.equal(live.current.importWh,null);
        assert.equal(live.current.exportPrice,-100000);
        assert.equal(live.days[0].totals.net,live.days[0].totals.expected*250000);
    }
} finally { fs.rmSync(tmp,{recursive:true,force:true}); }
console.log("C-to-QML live snapshot integration passed");
const summaryNow=Date.parse("2027-01-02T18:17:00+01:00")/1000;
const summaryFixture={version:1,generatedAt:summaryNow,year:2027,through:Math.floor((summaryNow-120)/900)*900,
    offset:60,months:[{month:1,expected:168,metrics:[[168,168000],[168,84000],[168,33600000],[168,-8400000]]}]};
let summary=M.summaryDecode(JSON.stringify(summaryFixture),summaryNow);
assert.equal(summary.ok,true);
assert.equal(summary.yearTotal.net,42000000);
assert.equal(summary.months[0].net,42000000);
summaryFixture.months[0].metrics[3]=[167,-8350000];
summary=M.summaryDecode(JSON.stringify(summaryFixture),summaryNow);
assert.equal(summary.yearTotal.net,null);
assert.equal(summary.yearTotal.metrics[3].count,167);
assert.equal(M.summaryDecode(JSON.stringify(summaryFixture),summaryNow+86401).ok,false);
summaryFixture.months[0].metrics[0]=[169,0];
assert.equal(M.summaryDecode(JSON.stringify(summaryFixture),summaryNow).ok,false);
const summaryTmp=fs.mkdtempSync(path.join(require("node:os").tmpdir(),"tibber-summary-fixture-"));
try {
    const bin=path.join(summaryTmp,"pricing");
    cp.execFileSync("cc",["-std=c99","-Wall","-Wextra","-Werror","-o",bin,path.join(root,"src/pricing.c")]);
    const now=Date.parse("2027-11-02T18:17:00+01:00")/1000;
    const plan=cp.execFileSync(bin,["--summary-plan",String(now)],{encoding:"utf8"}).trim().split("\n");
    const rows=plan.map(line=>{
        const [start,end]=line.split(" ").map(Number), count=(end-start)/900+1;
        return line+" "+[1000,500,200000,-50000].map(v=>count+" "+count*v).join(" ");
    }).join("\n")+"\n";
    const p=path.join(summaryTmp,"rows"); fs.writeFileSync(p,rows);
    const raw=cp.execFileSync(bin,["--summary-json",String(now),p],{encoding:"utf8"});
    const actual=M.summaryDecode(raw,now);
    assert.equal(actual.ok,true);
    assert.equal(actual.months.length,11);
    assert.equal(actual.months[2].expected,31*96-4);
    assert.equal(actual.months[9].expected,31*96+4);
    assert.equal(actual.yearTotal.net,actual.yearTotal.expected*250000);
} finally { fs.rmSync(summaryTmp,{recursive:true,force:true}); }
console.log("Monthly and yearly summary model fixtures passed");
const demoTmp=fs.mkdtempSync(path.join(require("node:os").tmpdir(),"tibber-native-demo-"));
try {
    const bundle=path.join(demoTmp,"demo.tar.gz");
    cp.execFileSync("python3",[path.join(root,"tools/build-ui-demo.py"),"--output",bundle]);
    cp.execFileSync("tar",["-xzf",bundle,"-C",demoTmp]);
    const staged=path.join(demoTmp,"toon-tibber-ui-demo","tibber");
    const D=vm.createContext({});
    vm.runInContext(fs.readFileSync(path.join(staged,"DemoData.js"),"utf8"),D);
    const demo=M.decode(D.snapshot(),D.now);
    assert.equal(demo.ok,true);
    assert.equal(demo.demo,true);
    assert.equal(demo.days.length,3);
    const summary=M.summaryDecode(D.summary(),D.now);
    assert.equal(summary.ok,true);
    assert.equal(summary.yearTotal.net!==null,true);
    assert.equal(summary.yearTotal.expected,demo.days[0].totals.expected+demo.days[1].totals.expected);
} finally { fs.rmSync(demoTmp,{recursive:true,force:true}); }
console.log("Frozen demo snapshot and summary decode passed");

assert.equal(M.seriesField("energy",false),"importWh");
assert.equal(M.seriesField("energy",true),"exportWh");
assert.equal(M.seriesField("costs",false),"importCost");
assert.equal(M.seriesField("costs",true),"exportRevenue");
assert.equal(M.seriesLabel("energy",1234),"1.23");
assert.equal(M.seriesLabel("costs",-24000),"€-0.024");
assert.equal(M.displayDate("2027-01-02"),"Sat, 2 Jan 2027");
assert.equal(M.quarterLabel(model.days[7],20),"05:00 – 05:15");
for(const [date, count] of [["2027-03-28T15:00:00+02:00",92],["2027-10-31T15:00:00+01:00",100]]) {
    let d=fixture(date), day=M.decode(d.raw,d.now).days[7];
    assert.equal(day.slots.length,count);
    let change=day.slots.findIndex((s,i)=>i>0&&s.offset!==day.slots[i-1].offset);
    assert.ok(M.quarterLabel(day,change-1).includes("→"));
    if(count===100) {
        let repeated=day.slots.map((s,i)=>s.label==="02:15"?i:-1).filter(i=>i>=0);
        assert.equal(repeated.length,2);
        assert.notEqual(M.quarterLabel(day,repeated[0]),M.quarterLabel(day,repeated[1]));
    }
}
console.log("Dashboard series, date and quarter labels passed");

// Presentation-only projections must never invent data or treat gaps as zero.
const history=vm.createContext({});
vm.runInContext(fs.readFileSync(path.join(root,"app/tibber/History.js"),"utf8"),history);
const H=history;
const d=fixture("2027-01-02T18:17:00+01:00");
const dm=M.decode(d.raw,d.now);
const bins=H.daySlots(dm.days[dm.todayIndex]);
assert.equal(bins.length,96);
assert.equal(bins[95].importWh,null);
assert.ok(H.values(bins,"importPrice",10000).some(v=>v<0));
assert.equal(H.field(1,1),"exportRevenue");
assert.equal(H.field(3,0),"net");
assert.equal(H.effective(0,0),null);
assert.equal(H.effective(1000,200000),200000);
assert.equal(H.complete({count:1,value:0},2),null);
assert.equal(H.complete({count:2,value:0},2),0);
assert.equal(H.monthSlots(dm,2027,1).length,31);
assert.equal(H.values(H.monthSlots(dm,2027,1),"importWh",1000)[29],null);
assert.equal(H.yearSlots(M.emptySummary("missing"),2027).length,12);
assert.ok(H.values(H.yearSlots(M.emptySummary("missing"),2027),"net",1000000).every(v=>v===null));
const axis=H.niceScale([-12,30,null]);
assert.ok(axis.min<=-12&&axis.max>=30&&axis.step>0);
console.log("Dashboard calendar projection and signed dual-axis fixtures passed");

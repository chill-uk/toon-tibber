// Display-only snapshot contract. ES5 / QtQuick 2.1; no network or disk writes.
var fields = ["importWh", "exportWh", "importPrice", "exportPrice", "importCost", "exportRevenue"];
function integer(v) { return typeof v === "number" && isFinite(v) && Math.floor(v) === v; }
function sample(v, energy) {
    return v === null || (integer(v) && v >= (energy ? 0 : -2147483648) && v < 2147483647);
}
function pad(n) { return n < 10 ? "0" + n : String(n); }
function localDate(t, offset) {
    var d = new Date((t + offset * 60) * 1000);
    return d.getUTCFullYear() + "-" + pad(d.getUTCMonth()+1) + "-" + pad(d.getUTCDate());
}
function timeLabel(t, offset) {
    var d = new Date((t + offset * 60) * 1000);
    return pad(d.getUTCHours()) + ":" + pad(d.getUTCMinutes());
}
function offsetLabel(offset) { return "UTC" + (offset < 0 ? "-" : "+") + pad(Math.floor(Math.abs(offset)/60)) + ":" + pad(Math.abs(offset)%60); }
function empty(reason) {
    return {ok:false, status:reason, days:[], todayIndex:-1, current:null, next:null, demo:false};
}
function decode(raw, now) {
    if (typeof raw !== "string" || raw.length > 200000 || !integer(now)) return empty("Invalid snapshot");
    var data;
    try { data = JSON.parse(raw); } catch (e) { return empty("No data"); }
    if (!data || data.version !== 1 || (data.mode !== "demo" && data.mode !== "live") ||
            !integer(data.generatedAt) || data.generatedAt < 1577836800 || data.generatedAt > now+30 ||
            !Array.isArray(data.days) || data.days.length < 1 || data.days.length > 9)
        return empty("Invalid snapshot");
    if (now-data.generatedAt > 180) return empty(data.mode === "demo" ? "Demo expired" : "Data stale");
    var result = {ok:true, status:data.mode === "demo" ? "DEMO • simulated data" : "Variable cost estimate", demo:data.mode === "demo",
                  days:[], todayIndex:-1, current:null, next:null};
    var previousEnd = null, allSlots = {};
    for (var i=0; i<data.days.length; i++) {
        var day = data.days[i];
        if (!day || typeof day.date !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(day.date) ||
                !integer(day.start) || day.start < 1577836800 || day.start%900 !== 0 ||
                !Array.isArray(day.slots) || [92,96,100].indexOf(day.slots.length) < 0 ||
                (previousEnd !== null && day.start !== previousEnd)) return empty("Invalid day");
        var end = day.start + day.slots.length*900;
        var normalized = {date:day.date, start:day.start, end:end, slots:[]};
        for (var j=0; j<day.slots.length; j++) {
            var a = day.slots[j], t = day.start+j*900;
            if (!Array.isArray(a) || a.length !== 7 || [60,120].indexOf(a[0]) < 0 ||
                    localDate(t,a[0]) !== day.date || (j===0 && timeLabel(t,a[0]) !== "00:00") ||
                    (j===day.slots.length-1 && timeLabel(t,a[0]) !== "23:45"))
                return empty("Invalid quarter");
            if (j>0 && a[0] !== day.slots[j-1][0]) {
                // Netherlands DST transitions only, never infer them from the device clock.
                if (!((a[0]===120 && day.slots[j-1][0]===60 && timeLabel(t,a[0])==="03:00") ||
                      (a[0]===60 && day.slots[j-1][0]===120 && timeLabel(t,a[0])==="02:00")))
                    return empty("Invalid offset");
            }
            var completed = t+900 <= now-120;
            var slot = {start:t, label:timeLabel(t,a[0]), offset:offsetLabel(a[0]), completed:completed};
            for (var k=0;k<fields.length;k++) {
                if (!sample(a[k+1],k<2)) return empty("Invalid sample");
                // Unclosed energy and settlement are never shown as final.
                slot[fields[k]] = !completed && (k<2 || k>=4) ? null : a[k+1];
            }
            // Settlement archives can lag behind revised prices or energy; never
            // present a cached cost that does not match the current inputs.
            if (slot.importCost !== settled(slot.importWh,slot.importPrice)) slot.importCost=null;
            if (slot.exportRevenue !== settled(slot.exportWh,slot.exportPrice)) slot.exportRevenue=null;
            normalized.slots.push(slot);
            allSlots[String(t)] = slot;
        }
        normalized.totals = totals(normalized.slots);
        normalized.importScale = scale(normalized.slots,"importPrice");
        normalized.exportScale = scale(normalized.slots,"exportPrice");
        if (now >= day.start && now < end) result.todayIndex=i;
        previousEnd=end;
        result.days.push(normalized);
    }
    if (result.todayIndex<0) return empty("No current day");
    var current = Math.floor(now/900)*900;
    result.current=allSlots[String(current)] || null;
    result.next=allSlots[String(current+900)] || null;
    return result;
}
function settled(wh, rate) {
    if (wh===null || rate===null) return null;
    var n=wh*rate;
    // A representable RRD result has a product within the exact JS integer range.
    if (Math.abs(n)>2147483648000) return null;
    var v=(n<0?-1:1)*Math.floor((Math.abs(n)+500)/1000);
    return sample(v,false) ? v : null;
}
function totals(slots) {
    var result={expected:0, net:null};
    var keys=["importWh","exportWh","importCost","exportRevenue"];
    for (var k=0;k<keys.length;k++) result[keys[k]]={value:null,count:0};
    for (var i=0;i<slots.length;i++) {
        var s=slots[i];
        if (!s.completed) continue;
        result.expected++;
        for (var j=0;j<keys.length;j++) {
            var key=keys[j], v=s[key], metric=result[key];
            if (v !== null) { metric.value=(metric.value===null?0:metric.value)+v; metric.count++; }
        }
    }
    if (result.expected>0 && result.importCost.count===result.expected && result.exportRevenue.count===result.expected)
        result.net=result.importCost.value-result.exportRevenue.value;
    return result;
}
function scale(slots, field) {
    var min=0,max=0,low=null,high=null;
    for (var i=0;i<slots.length;i++) {
        var v=slots[i][field];
        if (v===null) continue;
        min=Math.min(min,v); max=Math.max(max,v);
        if (low===null || v<low[field]) low=slots[i];
        if (high===null || v>high[field]) high=slots[i];
    }
    return {min:min,max:max,span:Math.max(1,max-min),low:low,high:high};
}
function money(v) { return v===null || v===undefined ? "--" : "€"+(v/1000000).toFixed(2); }
function price(v) { return v===null || v===undefined ? "--" : "€"+(v/1000000).toFixed(3); }
function energy(v) { return v===null || v===undefined ? "--" : (v/1000).toFixed(2)+" kWh"; }
function coverage(m, total) { return m.count+" / "+total+" completed"; }
function metric(model, name) {
    var day=model.ok ? model.days[model.todayIndex] : null, t=day ? day.totals : null;
    if (name==="price") return {title:"Import price",value:price(model.current ? model.current.importPrice : null),
        detail:model.next ? "Next "+price(model.next.importPrice)+"/kWh" : "Next unavailable", unit:"/kWh"};
    if (name==="energy") return {title:"Import today",value:energy(t?t.importWh.value:null),unit:"",
        detail:t ? coverage(t.importWh,t.expected) : model.status};
    if (name==="export") return {title:"Export today",value:energy(t?t.exportWh.value:null),unit:"",
        detail:t ? coverage(t.exportWh,t.expected) : model.status};
    return {title:"Net cost today",value:money(t?t.net:null),unit:"",
        detail:t && t.net!==null ? "Import less export" : "Incomplete settlement"};
}

// Separate, slower-moving calendar summary; never a source for live quarter data.
function emptySummary(reason) { return {ok:false,status:reason,months:[],yearTotal:null}; }
function summaryDecode(raw,now) {
    var data;
    if(typeof raw!=="string" || raw.length>8192 || !integer(now)) return emptySummary("No summary");
    try { data=JSON.parse(raw); } catch(e) { return emptySummary("No summary"); }
    if(!data || data.version!==1 || !integer(data.generatedAt) || data.generatedAt<1577836800 ||
        data.generatedAt>now+30 || !integer(data.year) || data.year<2020 || data.year>2038 ||
        !integer(data.through) || data.through%900 || data.through<1577836800 ||
        data.through>data.generatedAt || [60,120].indexOf(data.offset)<0 ||
        !Array.isArray(data.months) || data.months.length<1 || data.months.length>12)
        return emptySummary("Invalid summary");
    // A summary is always dated as-of even when not refreshed. Hide after 24h.
    if(now-data.generatedAt>86400) return emptySummary("Summary expired");
    var total={expected:0,metrics:[],net:null};
    for(var k=0;k<4;k++) total.metrics.push({count:0,value:null});
    var months=[];
    for(var i=0;i<data.months.length;i++) {
        var row=data.months[i];
        if(!row || row.month!==i+1 || !integer(row.expected) || row.expected<0 || row.expected>2980 ||
            !Array.isArray(row.metrics) || row.metrics.length!==4) return emptySummary("Invalid month");
        var month={month:row.month,expected:row.expected,metrics:[],net:null};
        total.expected+=row.expected;
        for(var j=0;j<4;j++) {
            var a=row.metrics[j];
            if(!Array.isArray(a) || a.length!==2 || !integer(a[0]) || a[0]<0 || a[0]>row.expected ||
                (a[0]===0 ? a[1]!==null : (!integer(a[1]) || a[1]<a[0]*(j<2?0:-2147483648) || a[1]>a[0]*2147483646)))
                return emptySummary("Invalid summary value");
            month.metrics.push({count:a[0],value:a[1]});
            var metric=total.metrics[j];
            metric.count+=a[0];
            if(a[1]!==null) metric.value=(metric.value===null?0:metric.value)+a[1];
        }
        month.net=summaryNet(month);
        months.push(month);
    }
    total.net=summaryNet(total);
    return {ok:true,status:"Read-only summary",year:data.year,months:months,yearTotal:total,
            through:localDate(data.through,data.offset)+" "+timeLabel(data.through,data.offset)+" "+offsetLabel(data.offset)};
}
function summaryNet(period) {
    return period.expected>0 && period.metrics[2].count===period.expected &&
        period.metrics[3].count===period.expected?period.metrics[2].value-period.metrics[3].value:null;
}

// Presentation-only helpers: all source quantities retain their original units.
function seriesField(mode, exported) {
    if (mode==="energy") return exported?"exportWh":"importWh";
    if (mode==="costs") return exported?"exportRevenue":"importCost";
    return exported?"exportPrice":"importPrice";
}
function seriesLabel(mode, value) {
    if (mode==="energy") return value===null || value===undefined?"--":(value/1000).toFixed(2);
    // Per-quarter amounts also need millieuro precision on the graph.
    return price(value);
}
function displayDate(date) {
    var parts=date.split("-");
    var months=["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"];
    var weekdays=["Sun","Mon","Tue","Wed","Thu","Fri","Sat"];
    var d=new Date(Date.UTC(+parts[0],+parts[1]-1,+parts[2]));
    return weekdays[d.getUTCDay()]+", "+(+parts[2])+" "+months[+parts[1]-1]+" "+parts[0];
}
function slotEnd(slot) {
    var m=Number(slot.label.slice(0,2))*60+Number(slot.label.slice(3))+15;
    return ("0"+Math.floor(m/60)).slice(-2)+":"+("0"+m%60).slice(-2);
}
function quarterLabel(day, index) {
    if (!day || index<0 || index>=day.slots.length) return "--";
    var s=day.slots[index], next=day.slots[index+1], end=next?next.label:slotEnd(s);
    // On the autumn repeated hour, distinguish both occurrences. When a
    // slot crosses the clock change show the actual end and both offsets.
    var repeated=day.slots.length===100 && s.label.slice(0,2)==="02";
    return s.label+" – "+end+(next && next.offset!==s.offset?" ("+s.offset+" → "+next.offset+")":repeated?" ("+s.offset+")":"");
}

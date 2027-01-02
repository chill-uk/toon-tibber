// Display-only calendar projection; amounts in original snapshot units.
var views=["Grid import","Grid export","Electricity prices","Net cost"];
var months=["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"];
function valid(v) { return typeof v==="number" && isFinite(v); }
function complete(m,n) { return m && n>0 && m.count===n ? m.value : null; }
function effective(wh,amount) { return valid(wh)&&wh>0&&valid(amount)?amount*1000/wh:null; }
function dayBin(day) {
    var t=day.totals, n=t.expected;
    // Incomplete days can still be displayed as measured-to-date, but gaps
    // within the completed interval must not be interpreted as zero.
    return {label:day.date,importWh:complete(t.importWh,n),exportWh:complete(t.exportWh,n),
        importCost:complete(t.importCost,n),exportRevenue:complete(t.exportRevenue,n),
        importPrice:effective(complete(t.importWh,n),complete(t.importCost,n)),
        exportPrice:effective(complete(t.exportWh,n),complete(t.exportRevenue,n)),net:t.net};
}
function monthBin(m) {
    var v=[],n=m.expected;
    for(var i=0;i<4;i++) v.push(complete(m.metrics[i],n));
    return {label:months[m.month-1],importWh:v[0],exportWh:v[1],importCost:v[2],exportRevenue:v[3],
        importPrice:effective(v[0],v[2]),exportPrice:effective(v[1],v[3]),net:m.net};
}
function daySlots(day) {
    if(!day) return [];
    return day.slots.map(function(s){
        return {label:s.label,importWh:s.importWh,exportWh:s.exportWh,importCost:s.importCost,
            exportRevenue:s.exportRevenue,importPrice:s.importPrice,exportPrice:s.exportPrice,
            net:valid(s.importCost)&&valid(s.exportRevenue)?s.importCost-s.exportRevenue:null};
    });
}
function monthSlots(model,year,month) {
    var bins=[], n=new Date(Date.UTC(year,month,0)).getUTCDate();
    for(var i=1;i<=n;i++) bins.push({label:String(i)});
    if(model.ok) for(var j=0;j<model.days.length;j++){
        var d=model.days[j],p=d.date.split("-");
        if(+p[0]===year&&+p[1]===month) bins[+p[2]-1]=dayBin(d);
    }
    return bins;
}
function yearSlots(summary,year) {
    var bins=months.map(function(m){return {label:m};});
    if(summary.ok&&summary.year===year) for(var i=0;i<summary.months.length;i++){
        var m=summary.months[i]; bins[m.month-1]=monthBin(m);
    }
    return bins;
}
function field(view,unit) {
    if(view===2)return "importPrice";
    if(view===3)return "net";
    return view===1?(unit===0?"exportWh":"exportRevenue"):(unit===0?"importWh":"importCost");
}
function divisor(view,unit){return view===2?10000:view===3||unit===1?1000000:1000;}
function unitLabel(view,unit){return view===2?"ct/kWh":view===3||unit===1?"€":"kWh";}
function values(bins,field,divisor){
    return bins.map(function(b){return valid(b[field])?b[field]/divisor:null;});
}
function sum(bins,field) {
    var n=0,v=0;
    for(var i=0;i<bins.length;i++) if(valid(bins[i][field])){n++;v+=bins[i][field];}
    return {value:n?v:null,count:n};
}
function niceScale(vals){
    var lo=0,hi=0;
    for(var i=0;i<vals.length;i++)if(valid(vals[i])){lo=Math.min(lo,vals[i]);hi=Math.max(hi,vals[i]);}
    if(lo===hi) hi=1;
    var raw=(hi-lo)/3, base=Math.pow(10,Math.floor(Math.log(raw)/Math.LN10)), f=raw/base;
    var step=(f<=1?1:f<=2?2:f<=2.5?2.5:f<=5?5:10)*base;
    return {min:Math.floor(lo/step)*step,max:Math.ceil(hi/step)*step,step:step};
}
function format(v,digits,suffix){return valid(v)?v.toFixed(digits)+(suffix||""):"—";}

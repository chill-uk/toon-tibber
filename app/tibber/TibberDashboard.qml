import QtQuick 2.1
import "Model.js" as Model
import "History.js" as H
Rectangle {
    id:root
    property var model:Model.empty("No data")
    property var summary:Model.emptySummary("No summary")
    property bool dim:false
    property int view:0
    property int unit:0
    property int period:0
    property int dayOffset:0
    property int monthOffset:0
    property int yearOffset:0
    property int selected:-1
    property bool menuOpen:false
    property int dayIndex:model.ok?model.todayIndex+dayOffset:-1
    property var day:dayIndex>=0&&dayIndex<model.days.length?model.days[dayIndex]:null
    property var today:model.ok?model.days[model.todayIndex]:null
    property var baseDate:today?today.date.split("-"):summary.ok?summary.through.slice(0,10).split("-"):["2027","01","01"]
    property var monthDate:new Date(Date.UTC(+baseDate[0],+baseDate[1]-1+monthOffset,1))
    property int calendarYear:period===1?monthDate.getUTCFullYear():+baseDate[0]+yearOffset
    property int calendarMonth:monthDate.getUTCMonth()+1
    property var bins:period===0?H.daySlots(day):period===1?H.monthSlots(model,calendarYear,calendarMonth):H.yearSlots(summary,calendarYear)
    property string field:H.field(view,unit)
    property string rateField:view===1?"exportPrice":"importPrice"
    property var bars:H.values(bins,field,H.divisor(view,unit))
    property var rates:H.values(bins,rateField,10000)
    property bool overlay:view<2
    property color ink:dim?"#e5ebee":"#181f22"
    property color muted:dim?"#a4b0b7":"#676e71"
    property color panel:dim?"#29373f":"#ffffff"
    color:dim?"#202b33":"#f1f2f4"
    function navigate(offset){dayOffset=offset;selected=-1}
    function selectView(v){view=v;unit=v===3?1:0;selected=-1;menuOpen=false}
    function selectPeriod(p){period=p;selected=-1;menuOpen=false}
    function shift(n){if(period===0)navigate(dayOffset+n);else if(period===1)monthOffset+=n;else yearOffset+=n;selected=-1}
    function resetPeriod(){if(period===0)navigate(0);else if(period===1)monthOffset=0;else yearOffset=0;selected=-1}
    function canShift(n){
        if(period===0)return dayIndex+n>=0&&dayIndex+n<model.days.length;
        if(period===1)return monthOffset+n<=0&&monthOffset+n>=-11;
        return yearOffset+n===0 || (summary.ok&&+baseDate[0]+yearOffset+n===summary.year);
    }
    function dateLabel(){
        if(period===0)return !day?"No day available":dayOffset===0?"Today":dayOffset===-1?"Yesterday":dayOffset===1?"Tomorrow":Model.displayDate(day.date);
        if(period===1)return H.months[calendarMonth-1]+" "+calendarYear;
        return String(calendarYear);
    }
    function metric(key){
        if(period===0&&day){var t=day.totals;if(key==="net")return t.net;return t[key]?t[key].value:null;}
        if(period!==0&&summary.ok&&summary.year===calendarYear){
            var p=period===2?summary.yearTotal:null;
            if(period===1)for(var j=0;j<summary.months.length;j++)if(summary.months[j].month===calendarMonth)p=summary.months[j];
            if(p){if(key==="net")return p.net;var ix=["importWh","exportWh","importCost","exportRevenue"].indexOf(key);return ix>=0?p.metrics[ix].value:null;}
        }
        if(key==="net")return null;
        return H.sum(bins,key).value;
    }
    function partial(key){
        if(period===0&&day){var t=day.totals;return t[key]&&t[key].count<t.expected&&t[key].count>0;}
        if(period!==0&&summary.ok&&summary.year===calendarYear){
            var p=period===2?summary.yearTotal:null;
            if(period===1)for(var j=0;j<summary.months.length;j++)if(summary.months[j].month===calendarMonth)p=summary.months[j];
            if(p){var ix=["importWh","exportWh","importCost","exportRevenue"].indexOf(key);return ix>=0&&p.metrics[ix].count<p.expected;}
        }
        return period!==0&&H.valid(metric(key));
    }
    property string energyKey:view===1?"exportWh":"importWh"
    property string amountKey:view===1?"exportRevenue":"importCost"
    property var currentRate:period===0&&dayOffset===0&&model.current?model.current[rateField]:null
    property var effectiveRate:partial(energyKey)||partial(amountKey)?null:H.effective(metric(energyKey),metric(amountKey))
    function rateMean(){var s=H.sum(bins,"importPrice");return s.count?s.value/s.count:null}
    function rateRange(high){var v=null;for(var i=0;i<bins.length;i++){var r=bins[i].importPrice;if(H.valid(r)&&(v===null||(high?r>v:r<v)))v=r;}return v;}
    function cents(v){return H.valid(v)?H.format(v/10000,1," ct/kWh"):"—"}
    onModelChanged:if(model.ok&&(dayIndex<0||dayIndex>=model.days.length))navigate(0)
    Item {
        id:frame; anchors.fill:parent; anchors.margins:24
        Text { x:0;y:-10;text:"Energy history";color:root.ink;font.pixelSize:23;font.bold:true }
        Text { anchors.right:parent.right;y:-2;text:root.model.demo?"DEMO":root.model.ok?"":root.model.status;color:root.muted;font.pixelSize:12 }
        Rectangle {
            id:drop;objectName:"viewDropdown";x:0;y:24;width:parent.width*0.426;height:36;radius:18;color:root.panel;border.color:root.dim?"#46545d":"#d1d4d7"
            Text { anchors.left:parent.left;anchors.leftMargin:18;anchors.verticalCenter:parent.verticalCenter;text:H.views[root.view];color:root.ink;font.pixelSize:17;font.bold:true }
            Text { anchors.right:parent.right;anchors.rightMargin:17;anchors.verticalCenter:parent.verticalCenter;text:"⌄";color:root.ink;font.pixelSize:25 }
            MouseArea {anchors.fill:parent;onClicked:root.menuOpen=!root.menuOpen}
        }
        TibberSegments { id:units;objectName:"unitSelector";x:drop.width+16;y:24;width:parent.width*0.185;height:36;labels:root.view===2?["ct/kWh"]:root.view===3?["€"]:["kWh","€"];selected:root.view>=2?0:root.unit;available:root.view<2;dim:root.dim;onChosen:{root.unit=index;root.selected=-1} }
        TibberSegments { objectName:"periodSelector";anchors.right:parent.right;y:24;width:parent.width*0.345;height:36;labels:["Day","Month","Year"];selected:root.period;dim:root.dim;onChosen:root.selectPeriod(index) }
        Item {
            x:0;y:67;width:parent.width;height:39
            Text { objectName:"previousDay";width:parent.width/3;height:parent.height;x:0;horizontalAlignment:Text.AlignRight;verticalAlignment:Text.AlignVCenter;text:root.period===0&&root.dayOffset===0?"‹ Yesterday":"‹ Previous";font.pixelSize:16;color:root.muted;opacity:root.canShift(-1)?1:0.35
                MouseArea{anchors.fill:parent;enabled:root.canShift(-1);onClicked:root.shift(-1)} }
            Text { id:date;anchors.centerIn:parent;text:root.dateLabel();color:root.ink;font.pixelSize:18;font.bold:true
                Rectangle{anchors.top:parent.bottom;anchors.topMargin:3;width:parent.width+8;height:2;anchors.horizontalCenter:parent.horizontalCenter;color:root.ink}
                MouseArea{anchors.fill:parent;onClicked:root.resetPeriod()} }
            Text { objectName:"nextDay";width:parent.width/3;height:parent.height;anchors.right:parent.right;horizontalAlignment:Text.AlignLeft;verticalAlignment:Text.AlignVCenter;text:root.period===0&&root.dayOffset===0?"Tomorrow ›":"Next ›";font.pixelSize:16;color:root.muted;opacity:root.canShift(1)?1:0.35
                MouseArea{anchors.fill:parent;enabled:root.canShift(1);onClicked:root.shift(1)} }
        }
        Rectangle {
            x:0;y:113;width:parent.width;height:64;radius:12;color:root.panel
            Row {
                anchors.fill:parent;anchors.leftMargin:20;anchors.rightMargin:20
                Repeater {
                    model:root.view===2?(root.period===0?["Lowest","Average","Highest"]:["Lowest effective","Mean effective","Highest effective"]):root.view===3?["Import cost","Net cost","Export revenue"]:[root.view===1?"Exported":"Imported",root.view===1?"Revenue":"Cost",root.period===0&&root.dayOffset===0?"Current price":"Effective rate"]
                    Column {
                        width:parent.width/3;y:8;spacing:2
                        Text { width:parent.width;horizontalAlignment:index===0?Text.AlignLeft:index===1?Text.AlignHCenter:Text.AlignRight;text:modelData;color:root.muted;font.pixelSize:13 }
                        Text {
                            width:parent.width;horizontalAlignment:index===0?Text.AlignLeft:index===1?Text.AlignHCenter:Text.AlignRight
                            color:root.ink;font.bold:true;font.pixelSize:index===2?22:27
                            text:root.view===2?root.cents(index===0?root.rateRange(false):index===1?root.rateMean():root.rateRange(true)):
                                root.view===3?Model.money(root.metric(index===0?"importCost":index===1?"net":"exportRevenue")):
                                index===0?Model.energy(root.metric(root.energyKey))+(root.partial(root.energyKey)?"*":""):index===1?Model.money(root.metric(root.amountKey))+(root.partial(root.amountKey)?"*":""):root.cents(root.period===0&&root.dayOffset===0?root.currentRate:root.effectiveRate)
                        }
                    }
                }
            }
        }
        TibberHistoryChart { id:chart;objectName:"historyGraph";x:0;y:186;width:parent.width;height:parent.height-y-4;bins:root.bins;bars:root.bars;rates:root.rates;unit:H.unitLabel(root.view,root.unit);overlay:root.overlay;dim:root.dim;period:root.period;selected:root.selected;onBinSelected:root.selected=i }
        Text { anchors.horizontalCenter:parent.horizontalCenter;anchors.bottom:parent.bottom;anchors.bottomMargin:-12; font.pixelSize:10;color:root.muted
            text:root.period===1?(root.view===2?"Effective import rates • recent snapshot only":"Daily bars: recent snapshot only • blank = unavailable"):root.period===2?(root.summary.ok?"Monthly totals through "+root.summary.through:"No calendar summary"):root.partial(root.energyKey)||root.partial(root.amountKey)?"* Partial data • blank = unavailable":"" }
        Rectangle {
            visible:root.selected>=0&&root.selected<root.bins.length;z:2;anchors.bottom:parent.bottom;anchors.horizontalCenter:parent.horizontalCenter;width:Math.min(parent.width,460);height:57;radius:8;color:root.panel;border.color:root.dim?"#46545d":"#d1d4d7"
            property var b:visible?root.bins[root.selected]:null
            Text { x:12;y:6;color:root.ink;font.pixelSize:15;font.bold:true;text:parent.b?(root.period===0?Model.quarterLabel(root.day,root.selected):parent.b.label):"" }
            Text { x:12;y:30;color:root.ink;font.pixelSize:14;text:parent.b?(root.overlay?Model.energy(parent.b[root.energyKey])+"   |   "+root.cents(parent.b[root.rateField])+"   |   "+Model.money(parent.b[root.amountKey]):H.format(root.bars[root.selected],3," "+H.unitLabel(root.view,root.unit))):"" }
            Text { anchors.right:parent.right;anchors.rightMargin:12;anchors.verticalCenter:parent.verticalCenter;text:"×";font.pixelSize:26;color:root.ink;MouseArea{anchors.fill:parent;anchors.margins:-5;onClicked:root.selected=-1} }
        }
        Rectangle {
            visible:root.menuOpen;z:3;x:drop.x;y:drop.y+drop.height+4;width:drop.width;height:4*40;radius:12;color:root.panel;border.color:root.dim?"#46545d":"#d1d4d7"
            Column { anchors.fill:parent
                Repeater { model:H.views
                    Rectangle { objectName:"viewOption"+index;width:parent.width;height:40;color:"transparent"
                        Text { anchors.left:parent.left;anchors.leftMargin:18;anchors.verticalCenter:parent.verticalCenter;text:modelData;color:root.ink;font.pixelSize:16;font.bold:root.view===index }
                        MouseArea{anchors.fill:parent;onClicked:root.selectView(index)}
                    }
                }
            }
        }
    }
}

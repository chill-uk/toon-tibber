import QtQuick 2.1
import "Model.js" as Model
Rectangle {
    id: root
    property var model: Model.empty("No data")
    property bool dim: false
    property var summary: Model.emptySummary("No summary")
    property bool summaryMode: false
    property int dayOffset: 0
    property int selected: -1
    property bool exportRate: false
    property bool detailsOpen: false
    property string viewMode: "prices"
    property int dayIndex: model.ok ? model.todayIndex+dayOffset : -1
    property var day: dayIndex>=0 && dayIndex<model.days.length ? model.days[dayIndex] : null
    property int slotIndex: !day ? -1 : selected>=0 && selected<day.slots.length ? selected :
          dayOffset===0 && model.current ? Math.floor((model.current.start-day.start)/900) : 0
    property var slot: day && slotIndex>=0 ? day.slots[slotIndex] : null
    property color ink: dim ? "#e5eef2" : "#233e50"
    property color muted: dim ? "#b5c8d0" : "#526975"
    property color panel: dim ? "#293740" : "#f1f5f6"
    property color importColor: dim ? "#7dc3f0" : "#257bb2"
    property color exportColor: dim ? "#65d1c5" : "#087e80"
    color: dim ? "#1d2931" : "#ffffff"
    function navigate(offset) { dayOffset=offset; selected=-1; detailsOpen=false }
    function selectView(mode) { viewMode=mode; exportRate=false; detailsOpen=false }
    function totalText(m, formatter) { return formatter(m ? m.value : null) }
    function metricDetail(m, formatter) {
        if (!m || !day || !day.totals.expected) return "No completed data"
        if (!m.count) return "Unavailable"
        return formatter(m.value)+(m.count<day.totals.expected ? " · partial" : "")
    }
    function energyTotal(m) {
        return totalText(m,Model.energy)+(m && day && m.count>0 && m.count<day.totals.expected?" (partial)":"")
    }
    onModelChanged: if (model.ok && (dayIndex<0 || dayIndex>=model.days.length)) navigate(0)
    Column {
        id: daily
        visible: !root.summaryMode
        anchors.fill: parent; anchors.margins: 12; spacing: 6
        Row {
            width: parent.width; height: 32; spacing: 5
            Item {
                width: parent.width-344; height: parent.height
                Text {
                    id:appTitle
                    anchors.verticalCenter: parent.verticalCenter
                    text:"Tibber"; color:root.ink; font.pixelSize:21; font.bold:true
                }
                Text {
                    anchors.left:appTitle.right; anchors.leftMargin:8; anchors.verticalCenter:parent.verticalCenter
                    anchors.right:parent.right; elide:Text.ElideRight
                    text:root.model.demo?"DEMO":root.model.status
                    font.pixelSize:12; font.bold:false
                    color:root.model.demo?(root.dim?"#efb879":"#946027"):root.muted
                }
            }
            TibberButton { objectName:"pricesTab"; width:80; height:32; label:"Prices"; dim:root.dim; active:root.viewMode==="prices"; onClicked:root.selectView("prices") }
            TibberButton { objectName:"energyTab"; width:80; height:32; label:"Energy"; dim:root.dim; active:root.viewMode==="energy"; onClicked:root.selectView("energy") }
            TibberButton { objectName:"costsTab"; width:80; height:32; label:"Costs"; dim:root.dim; active:root.viewMode==="costs"; onClicked:root.selectView("costs") }
            TibberButton { width:80; height:32; label:"History"; dim:root.dim; onClicked:root.summaryMode=true }
        }
        Item {
            width: parent.width; height: 34
            TibberButton { anchors.left:parent.left; width:70; height:34; label:"Today"; dim:root.dim; active:root.dayOffset===0; enabled:root.model.ok; onClicked:root.navigate(0) }
            Row {
                anchors.centerIn:parent; spacing:8
                TibberButton { objectName:"previousDay"; width:44; height:34; label:"‹"; dim:root.dim; enabled:root.dayIndex>0; onClicked:root.navigate(root.dayOffset-1) }
                Text {
                    width:240; height:34; horizontalAlignment:Text.AlignHCenter; verticalAlignment:Text.AlignVCenter
                    text:root.day?Model.displayDate(root.day.date)+(root.dayOffset===1?" · Tomorrow":""):"No day available"
                    color:root.ink; font.pixelSize:15; font.bold:false; elide:Text.ElideRight
                }
                TibberButton { objectName:"nextDay"; width:44; height:34; label:"›"; dim:root.dim; enabled:root.dayIndex>=0 && root.dayIndex<root.model.days.length-1; onClicked:root.navigate(root.dayOffset+1) }
            }
            Text {
                anchors.right:parent.right; anchors.verticalCenter:parent.verticalCenter
                text:root.day && root.day.slots.length!==96?root.day.slots.length+" quarters (DST)":""
                color:root.muted; font.pixelSize:11; font.bold:false
            }
        }
        Row {
            width:parent.width; height:72; spacing:6
            Repeater {
                model:root.viewMode==="prices" ? ["Import rate","Export rate","Net cost"] : ["Imported","Exported","Net cost"]
                Rectangle {
                    width:(daily.width-12)/3; height:72; radius:0; color:"transparent"
                    property var t:root.day?root.day.totals:null
                    Column {
                        anchors.fill:parent; anchors.margins:6; spacing:0
                        Text { text:modelData; font.pixelSize:12; font.bold:false; color:root.muted }
                        Text {
                            text:root.viewMode==="prices" && index<2 ? Model.price(root.slot ? (index===0?root.slot.importPrice:root.slot.exportPrice):null) : index===0?root.energyTotal(t?t.importWh:null):index===1?root.energyTotal(t?t.exportWh:null):Model.money(t?t.net:null)
                            color:index===0?root.importColor:index===1?root.exportColor:root.ink; font.pixelSize:30; font.bold:true
                        }
                        Text {
                            width:parent.width; elide:Text.ElideRight
                            text:root.viewMode==="prices" && index<2 ? "€/kWh · "+(root.slot?root.slot.label:"--") : index===0?root.metricDetail(t?t.importCost:null,Model.money):index===1?root.metricDetail(t?t.exportRevenue:null,Model.money):t && t.net!==null?"Import less export":"Incomplete / no settlement"
                            color:root.muted; font.pixelSize:12; font.bold:false
                        }
                    }
                }
            }
        }
        Row {
            width:parent.width; height:30; spacing:5
            Text {
                width:parent.width-177; height:30; verticalAlignment:Text.AlignVCenter
                text:root.viewMode==="energy"?"Grid energy per quarter (kWh)":root.viewMode==="costs"?"Variable cost per quarter (€)":"Electricity price (€/kWh)"
                color:root.ink; font.pixelSize:15; font.bold:true
            }
            TibberButton { objectName:"importSeries"; width:86; height:30; label:root.viewMode==="costs"?"Cost":"Import"; dim:root.dim; active:!root.exportRate; onClicked:root.exportRate=false }
            TibberButton { objectName:"exportSeries"; width:86; height:30; label:root.viewMode==="costs"?"Revenue":"Export"; dim:root.dim; active:root.exportRate; onClicked:root.exportRate=true }
        }
        TibberPriceGraph {
            id:chart; objectName:"priceGraph"
            width:parent.width
            height:Math.max(65,parent.height-32-34-72-30-18-(root.detailsOpen?88:30)-6*parent.spacing)
            day:root.day; mode:root.viewMode; exportRate:root.exportRate; dim:root.dim; selected:root.slotIndex
            onSlotSelected:{ root.selected=slotIndex; root.detailsOpen=true }
        }
        Text {
            width:parent.width; height:18; verticalAlignment:Text.AlignVCenter
            property var range:chart.range
            text:range.low?"Low "+Model.seriesLabel(root.viewMode,range.low[chart.field])+" at "+range.low.label+"    ·    High "+Model.seriesLabel(root.viewMode,range.high[chart.field])+" at "+range.high.label+"     |     Grey: no data / open":"No values available"
            color:root.muted; font.pixelSize:12; font.bold:false; elide:Text.ElideRight
        }
        Rectangle {
            width:parent.width; height:root.detailsOpen?88:30; radius:4; color:root.detailsOpen?root.panel:"transparent"
            TibberButton { objectName:"quarterDetails"; visible:!root.detailsOpen; anchors.centerIn:parent; width:160; height:30; label:"Quarter details"; dim:root.dim; enabled:!!root.slot; onClicked:root.detailsOpen=true }
            Column {
                visible:root.detailsOpen
                anchors.fill:parent; anchors.margins:4; spacing:0
                Row {
                    width:parent.width; height:26; spacing:5
                    TibberButton { objectName:"previousQuarter"; width:38; height:26; label:"‹"; dim:root.dim; enabled:root.slotIndex>0; onClicked:root.selected=root.slotIndex-1 }
                    Text {
                        width:parent.width-146; height:26; verticalAlignment:Text.AlignVCenter
                        text:root.slot?Model.quarterLabel(root.day,root.slotIndex)+"    ·    "+(root.slot.completed?"Completed":"Open / future"):"Select a quarter"
                        color:root.ink; font.bold:true; font.pixelSize:14; elide:Text.ElideRight
                    }
                    TibberButton { objectName:"nextQuarter"; width:38; height:26; label:"›"; dim:root.dim; enabled:!!root.day && root.slotIndex<root.day.slots.length-1; onClicked:root.selected=root.slotIndex+1 }
                    TibberButton { width:55; height:26; label:"Close"; dim:root.dim; onClicked:root.detailsOpen=false }
                }
                Repeater {
                    model:[["","Rate / kWh","Energy","Amount"],
                           ["Import",Model.price(root.slot?root.slot.importPrice:null),Model.energy(root.slot?root.slot.importWh:null),Model.money(root.slot?root.slot.importCost:null)],
                           ["Export",Model.price(root.slot?root.slot.exportPrice:null),Model.energy(root.slot?root.slot.exportWh:null),Model.money(root.slot?root.slot.exportRevenue:null)]]
                    Row {
                        width:parent.width; height:index===0?16:19
                        property var cells:modelData
                        property bool heading:index===0
                        Repeater {
                            model:4
                            Text {
                                width:parent.width/4; height:parent.height
                                text:parent.cells[index]; color:parent.heading?root.muted:root.ink
                                font.pixelSize:parent.heading?11:14; font.bold:false
                                horizontalAlignment:index===0?Text.AlignLeft:Text.AlignHCenter
                                verticalAlignment:Text.AlignVCenter; elide:Text.ElideRight
                            }
                        }
                    }
                }
            }
        }
    }
    TibberSummary {
        id: summaryView; objectName:"summaryView"; visible:root.summaryMode
        anchors.fill:parent; anchors.topMargin:42
        model:root.summary; dim:root.dim
    }
    TibberButton {
        objectName:"backFromSummary"; visible:root.summaryMode
        x:10; y:6; width:110; height:30
        label:"‹ Daily view"; dim:root.dim; onClicked:root.summaryMode=false
    }
}

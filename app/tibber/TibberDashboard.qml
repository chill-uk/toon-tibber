import QtQuick 2.1
import "Model.js" as Model
Rectangle {
    id: root
    property var model: Model.empty("No data")
    property bool dim: false
    property var summary: Model.emptySummary("No summary")
    property bool summaryMode: false
    // Relative navigation survives refresh and midnight rollover.
    property int dayOffset: 0
    property int selected: -1
    property bool exportRate: false
    property int dayIndex: model.ok ? model.todayIndex+dayOffset : -1
    property var day: dayIndex>=0 && dayIndex<model.days.length ? model.days[dayIndex] : null
    property int slotIndex: !day ? -1 : selected>=0 && selected<day.slots.length ? selected :
          dayOffset===0 && model.current ? Math.floor((model.current.start-day.start)/900) : 0
    property var slot: day && slotIndex>=0 ? day.slots[slotIndex] : null
    property color ink: dim ? "#e5eef2" : "#233e50"
    property color muted: dim ? "#b5c8d0" : "#48636e"
    color: dim ? "#1d2931" : "#ffffff"
    function navigate(offset) { dayOffset=offset; selected=-1 }
    function totalText(m, formatter) {
        return formatter(m.value)+(m.count<day.totals.expected ? " (partial)" : "")
    }
    onModelChanged: {
        if (model.ok && (dayIndex<0 || dayIndex>=model.days.length)) navigate(0)
    }
    Column {
        visible: !root.summaryMode
        anchors.fill: parent
        anchors.margins: 10
        spacing: 5
        Row {
            width: parent.width; height: 31; spacing: 6
            Text {
                width: parent.width-290; height: parent.height
                text: "Tibber  •  "+root.model.status
                color: root.ink; font.pixelSize: 20; font.bold: true
                verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight
            }
            TibberButton { width: 78; height: 30; label:"Totals"; dim:root.dim; onClicked:root.summaryMode=true }
            TibberButton { width: 96; height: 30; label:"Import rate"; dim:root.dim; active:!root.exportRate; onClicked:root.exportRate=false }
            TibberButton { width: 96; height: 30; label:"Export rate"; dim:root.dim; active:root.exportRate; onClicked:root.exportRate=true }
        }
        Row {
            width: parent.width; height: 32; spacing: 6
            TibberButton { width: 64; height: 32; label:"‹ Day"; dim:root.dim; enabled:root.dayIndex>0; onClicked:root.navigate(root.dayOffset-1) }
            TibberButton { width: 72; height: 32; label:"Today"; dim:root.dim; active:root.dayOffset===0; enabled:root.model.ok; onClicked:root.navigate(0) }
            Text {
                width: parent.width-208; height: parent.height
                text: root.day ? root.day.date+(root.dayOffset===1?" • Tomorrow":"")+"  ("+root.day.slots.length+" quarters)" : "No day available"
                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                color:root.ink; font.pixelSize:16; elide:Text.ElideRight
            }
            TibberButton { width: 54; height: 32; label:"Day ›"; dim:root.dim; enabled:root.dayIndex>=0 && root.dayIndex<root.model.days.length-1; onClicked:root.navigate(root.dayOffset+1) }
        }
        Text {
            width: parent.width; height: 22
            text: root.day ? "Import "+root.totalText(root.day.totals.importWh,Model.energy)+"    |    Export "+root.totalText(root.day.totals.exportWh,Model.energy) : "Energy unavailable"
            color:root.ink; font.pixelSize:16; elide:Text.ElideRight
        }
        Text {
            width: parent.width; height: 22
            text: root.day ? "Cost "+root.totalText(root.day.totals.importCost,Model.money)+"    |    Revenue "+root.totalText(root.day.totals.exportRevenue,Model.money)+"    |    Net "+Model.money(root.day.totals.net) : "Settlement unavailable"
            color:root.ink; font.pixelSize:16; elide:Text.ElideRight
        }
        TibberPriceGraph {
            id: chart
            objectName: "priceGraph"
            width: parent.width
            height: Math.max(70,parent.height-245)
            day:root.day; exportRate:root.exportRate; dim:root.dim; selected:root.slotIndex
            onSlotSelected:root.selected=slotIndex
        }
        Text {
            width: parent.width; height: 20
            property var range: chart.range
            text: range.low ? "Low "+Model.price(range.low[root.exportRate?"exportPrice":"importPrice"])+" at "+range.low.label+" ("+range.low.offset+")     High "+Model.price(range.high[root.exportRate?"exportPrice":"importPrice"])+" at "+range.high.label+" ("+range.high.offset+")" : "Grey marks = missing rate"
            color:root.muted; font.pixelSize:13; elide:Text.ElideRight
        }
        Rectangle {
            width: parent.width; height: 84; radius:4
            color: root.dim?"#303e48":"#e7eff2"
            Column {
                anchors.fill:parent; anchors.margins:5; spacing:2
                Text {
                    width:parent.width
                    text: root.slot ? root.slot.label+" "+root.slot.offset+" • "+(root.slot.completed?"Completed quarter":"Open / future quarter")+"  (tap graph to inspect)" : "Select a quarter"
                    color:root.ink; font.bold:true; font.pixelSize:13; elide:Text.ElideRight
                }
                Text {
                    width:parent.width
                    text:root.slot?"Import "+Model.price(root.slot.importPrice)+"/kWh    "+Model.energy(root.slot.importWh)+"    Cost "+Model.money(root.slot.importCost):"Import --"
                    color:root.ink; font.pixelSize:15; elide:Text.ElideRight
                }
                Text {
                    width:parent.width
                    text:root.slot?"Export "+Model.price(root.slot.exportPrice)+"/kWh    "+Model.energy(root.slot.exportWh)+"    Revenue "+Model.money(root.slot.exportRevenue):"Export --"
                    color:root.ink; font.pixelSize:15; elide:Text.ElideRight
                }
            }
        }
    }
    TibberSummary {
        id: summaryView
        objectName:"summaryView"
        visible:root.summaryMode
        anchors.fill:parent; anchors.topMargin:42
        model:root.summary; dim:root.dim
    }
    TibberButton {
        objectName:"backFromSummary"
        visible:root.summaryMode
        x:10; y:6; width:110; height:30
        label:"‹ Daily view"; dim:root.dim
        onClicked:root.summaryMode=false
    }
}

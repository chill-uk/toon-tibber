import QtQuick 2.1
import "Model.js" as Model
Item {
    id: graph
    property var day: null
    property bool exportRate: false
    property bool interactive: true
    property bool compact: false
    property bool dim: false
    property int selected: -1
    property var range: day ? (exportRate ? day.exportScale : day.importScale) : {min:0,max:0,span:1,low:null,high:null}
    signal slotSelected(int slotIndex)
    Rectangle {
        anchors.fill: parent
        color: graph.dim ? "#25323a" : "#f1f5f6"; radius: 4
    }
    Text {
        x: 6; y: 3
        text: graph.range.low ? Model.price(graph.range.max)+(graph.compact ? "" : "/kWh") : "No prices available"
        font.pixelSize: 12; color: graph.dim ? "#d0dce1" : "#42616e"
    }
    Item {
        id: plot
        anchors.fill: parent
        anchors.leftMargin: 8; anchors.rightMargin: 8
        anchors.topMargin: 22; anchors.bottomMargin: 24
        clip: true
        property real zero: height*graph.range.max/graph.range.span
        Rectangle { y: Math.min(plot.height-1,plot.zero); width: parent.width; height: 1; color: graph.dim?"#a4b9c3":"#7f98a3" }
        Repeater {
            model: graph.day ? graph.day.slots.length : 0
            Item {
                property var slot: graph.day && index<graph.day.slots.length ? graph.day.slots[index] : null
                property var value: slot ? (graph.exportRate ? slot.exportPrice : slot.importPrice) : null
                width: graph.day ? plot.width / graph.day.slots.length : 0
                height: plot.height
                x: index * width
                Rectangle {
                    visible: index===graph.selected
                    anchors.fill: parent
                    color: graph.dim ? "#586b7a" : "#c2d5de"
                }
                Rectangle {
                    visible: value!==null
                    width: Math.max(1,parent.width-1)
                    height: value===null ? 0 : Math.max(1,Math.abs(value)*plot.height/graph.range.span)
                    y: value!==null && value>0 ? plot.zero-height : Math.min(plot.height-height,plot.zero)
                    color: value!==null && value<0 ? "#da8a60" : "#439999"
                }
                Rectangle {
                    visible: value===null
                    width: Math.max(1,parent.width-1)
                    height: 3
                    y: Math.max(0,Math.min(plot.height-3,plot.zero))
                    color: graph.dim?"#8795a0":"#a6b0b7"
                }
            }
        }
        // One touch target, not 100 tiny MouseAreas; drag to inspect a quarter.
        MouseArea {
            anchors.fill: parent
            enabled: graph.interactive
            function choose(x) {
                if (graph.day && width>0)
                    graph.slotSelected(Math.max(0,Math.min(graph.day.slots.length-1,Math.floor(x/width*graph.day.slots.length))))
            }
            onPressed: choose(mouse.x)
            onPositionChanged: if (pressed) choose(mouse.x)
        }
    }
    Row {
        anchors.bottom: parent.bottom; anchors.bottomMargin: 3
        anchors.left: plot.left; anchors.right: plot.right
        Repeater {
            model: 4
            Text {
                width: plot.width/4
                property int quarter: graph.day ? Math.floor(index*graph.day.slots.length/4) : 0
                text: graph.day && (!graph.compact || index%2===0) ? graph.day.slots[quarter].label : ""
                color: graph.dim?"#d0dce1":"#42616e"; font.pixelSize: graph.compact ? 9 : 12
            }
        }
    }
}

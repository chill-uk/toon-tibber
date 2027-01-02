import QtQuick 2.1
import "Model.js" as Model
Item {
    id: graph
    property var day: null
    property string mode: "prices"
    property bool exportRate: false
    property bool interactive: true
    property bool compact: false
    property bool dim: false
    property int selected: -1
    property string field: Model.seriesField(mode,exportRate)
    property var range: day ? Model.scale(day.slots,field) : {min:0,max:0,span:1,low:null,high:null}
    property color ink: dim?"#d0dce1":"#526975"
    signal slotSelected(int slotIndex)
    Rectangle { anchors.fill:parent; color:graph.dim?"#25323a":"#f1f5f6"; radius:4 }
    Text {
        visible:graph.compact || !graph.range.low
        x:6; y:3
        text:graph.range.low?Model.seriesLabel(graph.mode,graph.range.max):"No values available"
        font.pixelSize:11; font.bold:false; color:graph.ink
    }
    Item {
        id:plot; objectName:"plotArea"
        anchors.fill:parent
        anchors.leftMargin:graph.compact?6:62; anchors.rightMargin:8
        anchors.topMargin:graph.compact?20:8; anchors.bottomMargin:20
        clip:true
        property real zero: height*graph.range.max/graph.range.span
        Repeater {
            model:graph.compact?0:4
            Rectangle {
                x:0; y:Math.min(plot.height-1,index*plot.height/3); width:plot.width; height:1
                color:graph.dim?"#43545f":"#dce4e7"
                visible:!!graph.range.low
            }
        }
        Rectangle { y:Math.min(plot.height-1,plot.zero); width:parent.width; height:1; color:graph.dim?"#a4b9c3":"#8ca0aa" }
        Repeater {
            model:graph.day?graph.day.slots.length:0
            Item {
                property var slot:graph.day && index<graph.day.slots.length?graph.day.slots[index]:null
                property var value:slot?slot[graph.field]:null
                width:graph.day?plot.width/graph.day.slots.length:0; height:plot.height; x:index*width
                Rectangle {
                    visible:value!==null
                    width:Math.max(0.6,parent.width-(graph.compact?0.25:0.7))
                    height:value===null?0:Math.max(1,Math.abs(value)*plot.height/graph.range.span)
                    y:value!==null && value>0?plot.zero-height:Math.min(plot.height-height,plot.zero)
                    color:value!==null && value<0?"#db9565":graph.exportRate?"#0c9291":"#308fbe"
                }
                Rectangle {
                    visible:value===null; width:Math.max(0.6,parent.width-0.7); height:2
                    y:Math.max(0,Math.min(plot.height-2,plot.zero)); color:graph.dim?"#8795a0":"#a6b0b7"
                }
                Rectangle {
                    visible:index===graph.selected
                    x:parent.width/2; width:1; height:parent.height
                    color:graph.dim?"#e5eef2":"#233e50"; opacity:0.85
                }
            }
        }
        MouseArea {
            anchors.fill:parent; enabled:graph.interactive
            function choose(x) {
                if(graph.day && width>0) graph.slotSelected(Math.max(0,Math.min(graph.day.slots.length-1,Math.floor(x/width*graph.day.slots.length))))
            }
            onPressed:choose(mouse.x)
            onPositionChanged:if(pressed) choose(mouse.x)
        }
    }
    Repeater {
        model:graph.compact || !graph.range.low?0:4
        Text {
            x:3; width:56
            y:Math.max(0,Math.min(graph.height-height,plot.y+index*plot.height/3-height/2))
            text:Model.seriesLabel(graph.mode,graph.range.max-index*(graph.range.max-graph.range.min)/3)
            visible:graph.range.max!==graph.range.min || index===0
            horizontalAlignment:Text.AlignRight; font.pixelSize:11; font.bold:false; color:graph.ink
        }
    }
    Row {
        anchors.bottom:parent.bottom; anchors.bottomMargin:3
        anchors.left:plot.left; anchors.right:plot.right
        Repeater {
            model:4
            Text {
                width:plot.width/4
                property int quarter:graph.day?Math.floor(index*graph.day.slots.length/4):0
                text:graph.day && (!graph.compact || index%2===0)?graph.day.slots[quarter].label:""
                color:graph.ink; font.pixelSize:graph.compact?9:11; font.bold:false
            }
        }
    }
}

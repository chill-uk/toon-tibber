import QtQuick 2.1
import "Model.js" as Model
Rectangle {
    id: root
    property var model: Model.emptySummary("No summary")
    property bool dim: false
    property int selected: -1
    property var period: !model.ok ? null : selected>=0 && selected<model.months.length ? model.months[selected] : model.yearTotal
    property var monthNames: ["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"]
    property color ink: dim ? "#e5eef2" : "#233e50"
    color: dim ? "#1d2931" : "#ffffff"
    onModelChanged: if(model.ok && selected>=model.months.length) selected=-1
    Column {
        anchors.fill: parent; anchors.margins:8; spacing:6
        Text {
            text:root.model.ok ? (root.selected<0?"Year to date":root.monthNames[root.selected])+" • "+root.model.year : root.model.status
            color:root.ink; font.pixelSize:20; font.bold:true
        }
        Text {
            width:parent.width
            text: root.model.ok ? "Completed quarters through "+root.model.through : "Waiting for a read-only summary"
            color:root.ink; font.pixelSize:14; elide:Text.ElideRight
        }
        Row {
            width:parent.width; height:32; spacing:4
            TibberButton { width:80; height:32; label:"Year"; dim:root.dim; active:root.selected<0; onClicked:root.selected=-1 }
            Repeater {
                model:root.model.ok?root.model.months.length:0
                TibberButton {
                    width:Math.min(50,(root.width-102)/Math.max(1,root.model.months.length)-4)
                    height:32; label:root.monthNames[index]; dim:root.dim; active:root.selected===index
                    onClicked:root.selected=index
                }
            }
        }
        Grid {
            columns:2; spacing:6; width:parent.width
            Repeater {
                model:["Grid import","Grid export","Import cost","Export revenue"]
                Rectangle {
                    width:(parent.width-6)/2; height:Math.max(65,(root.height-168)/2)
                    color:root.dim?"#303e48":"#e7eff2"; radius:4
                    property var metric:root.period ? root.period.metrics[index] : null
                    Column {
                        anchors.fill:parent; anchors.margins:5; spacing:3
                        Text { text:modelData; color:root.ink; font.pixelSize:15 }
                        Text { text:index<2?Model.energy(metric?metric.value:null):Model.money(metric?metric.value:null); color:root.ink; font.pixelSize:22; font.bold:true }
                        Text {
                            text:metric?metric.count+"/"+root.period.expected+" quarters"+(metric.count<root.period.expected?" (partial)":""):"Unavailable"
                            color:root.ink; font.pixelSize:13
                        }
                    }
                }
            }
        }
        Text {
            width:parent.width
            text:"Net variable cost: "+Model.money(root.period?root.period.net:null)
            color:root.ink; font.bold:true; font.pixelSize:19
        }
    }
}

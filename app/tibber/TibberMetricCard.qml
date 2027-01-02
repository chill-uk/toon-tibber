import QtQuick 2.1
import "Model.js" as Model

Rectangle {
    id: card
    property string metric: "price"
    property var model: Model.empty("No data")
    property bool dim: false
    property var display: Model.metric(model,metric)
    color: dim ? "#263039" : "#f4f7f8"
    border.color: dim ? "#45545c" : "#ced9dd"
    radius: 5
    Text {
        anchors.top: parent.top
        anchors.topMargin: 7
        width: parent.width-10
        anchors.horizontalCenter: parent.horizontalCenter
        text: card.display.title + (card.model.demo ? " • DEMO" : "")
        font.pixelSize: Math.min(20,Math.max(10,card.height*0.12))
        color: card.dim ? "#e4ecef" : "#344955"
        horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
    }
    Text {
        anchors.centerIn: parent
        width: parent.width-10
        text: card.display.value + card.display.unit
        font.pixelSize: Math.min(34,Math.max(12,card.width*0.105),card.height*0.27)
        font.bold: true
        color: card.dim ? "#f5f8fa" : "#172f3d"
        horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
    }
    Text {
        anchors.bottom: parent.bottom; anchors.bottomMargin: 7
        anchors.horizontalCenter: parent.horizontalCenter
        width: parent.width-8
        text: card.display.detail
        color: card.dim ? "#b8cbd2" : "#48636e"
        font.pixelSize: Math.min(15,Math.max(9,card.height*0.09))
        horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
    }
}

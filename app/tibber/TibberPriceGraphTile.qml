import QtQuick 2.1
import qb.components 1.0

Tile {
    id: root
    property var dataModel: app.tibberData
    property bool dim: screenStateController.dimmedColors
    Text {
        id: title
        anchors.top: parent.top; anchors.topMargin: 5
        width: parent.width-8; anchors.horizontalCenter: parent.horizontalCenter
        text: "Prices today"+(root.dataModel.demo ? " • DEMO" : "")
        color:root.dim?"#e5eef2":"#233e50"
        font.pixelSize:Math.min(17,Math.max(10,root.height*0.11))
        horizontalAlignment:Text.AlignHCenter; elide:Text.ElideRight
    }
    TibberPriceGraph {
        anchors.top:title.bottom; anchors.bottom:parent.bottom
        anchors.left:parent.left; anchors.right:parent.right; anchors.margins:4
        day:root.dataModel.ok ? root.dataModel.days[root.dataModel.todayIndex] : null
        dim:root.dim; compact:true; interactive:false
        selected:root.dataModel.current && day ? Math.floor((root.dataModel.current.start-day.start)/900) : -1
    }
    onClicked:stage.openFullscreen(app.overviewUrl)
}

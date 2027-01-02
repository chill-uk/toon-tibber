import QtQuick 2.1
import qb.components 1.0

Tile {
    id: root
    property string metric: "price"
    TibberMetricCard {
        anchors.fill: parent
        anchors.margins: 4
        metric: root.metric
        model: app.tibberData
        dim: screenStateController.dimmedColors
    }
    onClicked: stage.openFullscreen(app.overviewUrl)
}

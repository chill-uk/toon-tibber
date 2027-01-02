import QtQuick 2.1
import qb.components 1.0
Screen {
    onShown: app.refresh()
    TibberDashboard {
        anchors.fill: parent
        model: app.tibberData
        summary: app.tibberSummary
        dim: screenStateController.dimmedColors
    }
}

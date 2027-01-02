import QtQuick 2.1
import qb.base 1.0
import qb.components 1.0
Widget {
    anchors.fill: parent
    Text {
        anchors.fill: parent; anchors.margins: 15
        color: screenStateController.dimmedColors ? "#dddddd" : "#263b44"
        font.pixelSize: 18
        wrapMode: Text.WordWrap
        text: "Tibber • development preview\n\n"+app.tibberData.status+
              "\n\nThe application only reads a local snapshot. Configure pricing in the backend, not on this screen."
    }
}

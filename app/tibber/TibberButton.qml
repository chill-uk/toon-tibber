import QtQuick 2.1
Rectangle {
    id: button
    property string label: ""
    property bool active: false
    property bool dim: false
    signal clicked()
    radius: 4
    color: active ? "#287e83" : dim ? "#364550" : "#e4ecef"
    opacity: enabled ? 1 : 0.4
    Text {
        anchors.centerIn: parent
        text: button.label
        color: button.active || button.dim ? "#ffffff" : "#233e50"
        font.pixelSize: Math.min(15,button.height*0.48); font.bold:false
    }
    MouseArea { anchors.fill: parent; onClicked:button.clicked() }
}

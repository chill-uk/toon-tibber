import QtQuick 2.1
Rectangle {
    id:root
    property var labels:[]
    property int selected:0
    property bool dim:false
    property bool available:true
    signal chosen(int index)
    radius:height/2; color:dim?"#46545d":"#d9dadd"
    Repeater {
        model:root.labels
        Rectangle {
            x:2+index*(root.width-4)/root.labels.length; y:2
            width:(root.width-4)/root.labels.length; height:root.height-4
            radius:height/2; color:index===root.selected?(root.dim?"#29373f":"#ffffff"):"transparent"
            Text { anchors.centerIn:parent; text:modelData; color:root.dim?"#edf2f4":"#182023"; font.pixelSize:16; font.bold:index===root.selected; opacity:root.available||index===root.selected?1:0.45 }
            MouseArea { anchors.fill:parent; enabled:root.available; onClicked:root.chosen(index) }
        }
    }
}

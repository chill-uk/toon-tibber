import QtQuick 2.1
import QtQuick.Window 2.1
import "../../app/tibber" as Tibber
import "../../app/tibber/Model.js" as Model
Window {
    id: preview
    width: 800; height: 480; visible: true
    title: "Tibber offline preview"
    property var model: Model.empty("Waiting for fixture")
    function load() {
        var request=new XMLHttpRequest()
        request.open("GET",Qt.resolvedUrl("snapshot.json"))
        request.onreadystatechange=function() {
            if(request.readyState===XMLHttpRequest.DONE) {
                // Use fixture generation timestamp: this host-only preview is frozen.
                try {
                    var parsed=JSON.parse(request.responseText)
                    model=Model.decode(request.responseText,parsed.generatedAt)
                    if (!model.demo) model=Model.empty("Demo fixture required")
                } catch(e) { model=Model.empty("No fixture") }
            }
        }
        request.send()
    }
    Component.onCompleted:load()
    Tibber.TibberDashboard { anchors.fill:parent; model:preview.model }
}

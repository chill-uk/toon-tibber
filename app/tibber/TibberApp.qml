import QtQuick 2.1
import qb.base 1.0
import qb.components 1.0
import FileIO 1.0
import "Model.js" as Model

App {
    id: root
    property url overviewUrl: "TibberOverview.qml"
    property TibberOverview tibberOverview
    property var tibberSettingsFrame: null
    property var tibberData: Model.empty("Waiting for data")
    property var tibberSummary: Model.emptySummary("Waiting for summary")
    function init() {
        registry.registerWidget("screen", overviewUrl, root, "tibberOverview")
        registry.registerWidget("settingsFrame", "TibberSettingsFrame.qml", root,
                                "tibberSettingsFrame", {categoryName:"Tibber", categoryWeight:330})
        registerTile("TibberPriceTile.qml", "Price", 410)
        registerTile("TibberImportTile.qml", "Import", 420)
        registerTile("TibberExportTile.qml", "Export", 430)
        registerTile("TibberCostTile.qml", "Net cost", 440)
        registerTile("TibberPriceGraphTile.qml", "Price graph", 450)
    }
    function registerTile(path, label, weight) {
        registry.registerWidget("tile", Qt.resolvedUrl(path), root, null,
                                {thumbLabel:label, thumbIcon:Qt.resolvedUrl("thumb.png"),
                                 thumbIconVAlignment:"center", thumbCategory:"general",
                                 thumbWeight:weight, baseTileWeight:10})
    }
    FileIO { id: snapshot; source: "file:///tmp/toon-tibber-live.json" }
    FileIO { id: summary; source: "file:///tmp/toon-tibber-summary.json" }
    function refresh() {
        try {
            var next = Model.decode(snapshot.read(), Math.floor(Date.now()/1000))
            // A demo cannot masquerade as real billing information.
            tibberData = next
        } catch(e) { tibberData = Model.empty("No data") }
        try { tibberSummary=Model.summaryDecode(summary.read(), Math.floor(Date.now()/1000)) }
        catch(e) { tibberSummary=Model.emptySummary("No summary") }
    }
    Component.onCompleted: refresh()
    Timer { interval: 10000; repeat:true; running:true; onTriggered:root.refresh() }
}

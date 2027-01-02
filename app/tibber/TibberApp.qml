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
    property var pickerBridge: null
    property string pickerCategory: "general"
    property var pickerWidgets: []
    function init() {
        registry.registerWidget("screen", overviewUrl, root, "tibberOverview")
        registry.registerWidget("settingsFrame", "TibberSettingsFrame.qml", root,
                                "tibberSettingsFrame", {categoryName:"Tibber", categoryWeight:330})
        // Keep private HomeApp imports isolated from the main app.
        try {
            var component = Qt.createComponent("TibberPicker.qml")
            if (component.status === Component.Ready) {
                pickerBridge = component.createObject(root)
                if (pickerBridge) pickerCategory = pickerBridge.selectCategory()
            }
        } catch(e) { pickerCategory = "general" }
        registerTile("TibberPriceTile.qml", "Price", "price", 410)
        registerTile("TibberImportTile.qml", "Import", "import", 420)
        registerTile("TibberExportTile.qml", "Export", "export", 430)
        registerTile("TibberCostTile.qml", "Net cost", "cost", 440)
        registerTile("TibberPriceGraphTile.qml", "Graph", "graph", 450)
        refreshPicker()
    }
    function registerTile(path, label, key, weight) {
        var uid = registry.registerWidget("tile", Qt.resolvedUrl(path), root, null,
                                {thumbLabel:label, thumbIcon:"qrc:/apps/statusUsage/drawables/tile_elec_thumb.svg",
                                 thumbIconVAlignment:"center", thumbCategory:pickerCategory,
                                 thumbWeight:weight, baseTileWeight:10})
        pickerWidgets.push({uid:uid, key:key})
    }
    function refreshPicker() {
        try {
            if (pickerBridge) pickerBridge.refreshIcons(pickerCategory, pickerWidgets, root)
        } catch(e) { /* optional picker integration; stock thumbnail remains */ }
    }
    FileIO { id: snapshot; source: "file:///tmp/toon-tibber-live.json" }
    FileIO { id: summary; source: "file:///tmp/toon-tibber-summary.json" }
    function refresh() {
        refreshPicker()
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

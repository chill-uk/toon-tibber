// Adapted from the MIT-licensed toon-ecoflow EcoFlowPicker bridge.
// Optional native picker integration; no native files are changed.
import QtQuick 2.1
import "qrc:/apps/homescreen/HomeApp.js" as HomeApp

Item {
    id: bridge
    visible: false
    property string categoryKey: "tscTibber"
    function selectCategory() {
        var categories = HomeApp.tileCategories
        var general = categories && categories.general
        if (!general || !general.instance || general.instance.type !== "general" ||
            typeof general.instance.addNewThumbnail !== "function" ||
            !general.instance.thumbnailContainerChildren ||
            general.instance.thumbnailContainerChildren.length === 0)
            return "general"
        if (categories[categoryKey] !== undefined) return "general"
        categories[categoryKey] = {weight:1300, instance:undefined, name:"Tibber"}
        return categoryKey
    }
    function readyIcon(key) {
        for (var i = 0; i < icons.count; ++i) {
            var image = icons.itemAt(i)
            if (image && image.iconKey === key && image.status === Image.Ready)
                return image.source
        }
        return null
    }
    function refreshIcons(category, widgets, owner) {
        var categories = HomeApp.tileCategories
        var entry = categories && categories[category]
        if (!entry || !entry.instance) return
        var children = entry.instance.thumbnailContainerChildren
        if (!children) return
        for (var i = 0; i < children.length; ++i) {
            var tile = children[i]
            var info = tile && tile.tileWidgetInfo
            if (!info || info.context !== owner || tile.iconSource === undefined) continue
            for (var j = 0; j < widgets.length; ++j) {
                if (widgets[j].uid !== undefined && info.uid === widgets[j].uid) {
                    var icon = readyIcon(widgets[j].key)
                    if (icon && String(tile.iconSource) !== String(icon))
                        tile.iconSource = icon
                    break
                }
            }
        }
    }
    Repeater {
        id: icons
        model: ["price", "import", "export", "cost", "graph"]
        Image {
            property string iconKey: modelData
            source: Qt.resolvedUrl("picker-" + iconKey + ".png")
            asynchronous: false
            visible: false
        }
    }
}

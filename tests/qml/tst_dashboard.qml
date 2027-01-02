import QtQuick 2.1
import QtTest 1.1
import "../../app/tibber" as Tibber
import "../../app/tibber/Model.js" as Model
Item {
    width:800; height:480
    Tibber.TibberDashboard { id: dashboard; anchors.fill:parent }
    Tibber.TibberMetricCard { id: card; width:160; height:130; visible:false; model:dashboard.model }
    Tibber.TibberPriceGraph { id: mini; width:160; height:100; visible:false; compact:true; interactive:false; day:dashboard.day }
    TestCase {
        name:"Dashboard"; when:windowShown
        function fixture() {
            // Fixed Amsterdam winter day, generated synthetic data.
            var start=1798844400, now=start+36000
            var slots=[]
            for(var i=0;i<96;i++) slots.push([60,100,0,200000,100000,20000,0])
            return Model.decode(JSON.stringify({version:1,mode:"demo",generatedAt:now,
                days:[{date:Model.localDate(start,60),start:start,slots:slots}]}),now)
        }
        function test_dashboard() {
            dashboard.model=fixture()
            verify(dashboard.model.ok)
            compare(dashboard.day.slots.length,96)
            verify(dashboard.slot!==null)
            compare(card.display.value,"€0.200")
            var graph=findChild(dashboard,"priceGraph")
            verify(graph!==null)
            mouseClick(graph,graph.width/2,graph.height/2)
            verify(dashboard.selected>=47 && dashboard.selected<=48)
            compare(mini.day.slots.length,96)
            dashboard.selected=4
            compare(dashboard.slot.label,"01:00")
            dashboard.exportRate=true
            dashboard.dim=true
            wait(20)
            dashboard.model=Model.empty("Data stale")
            compare(dashboard.day,null)
            compare(card.display.value,"--")
        }
    }
}

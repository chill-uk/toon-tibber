import QtQuick 2.1
import QtTest 1.1
import "../../app/tibber" as Tibber
import "../../app/tibber/Model.js" as Model
Item {
    width:800; height:416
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
                days:[{date:Model.localDate(start-86400,60),start:start-86400,slots:slots},
                      {date:Model.localDate(start,60),start:start,slots:slots},
                      {date:Model.localDate(start+86400,60),start:start+86400,slots:slots}]}),now)
        }
        function test_visuals() {
            var start=1798844400, now=start+12*3600, slots=[]
            for(var i=0;i<96;i++) {
                var price=i<24?100000:i<44?220000:i<56?-20000:i<68?210000:i<84?350000:230000
                price+=i%5*1000
                var imported=100+(i%11)*18, exported=i>=36&&i<56?70+i%5*15:0
                var sell=price-75000
                slots.push([60,imported,exported,price,sell,Model.settled(imported,price),Model.settled(exported,sell)])
            }
            dashboard.model=Model.decode(JSON.stringify({version:1,mode:"demo",generatedAt:now,
                days:[{date:Model.localDate(start-86400,60),start:start-86400,slots:slots},
                      {date:Model.localDate(start,60),start:start,slots:slots},
                      {date:Model.localDate(start+86400,60),start:start+86400,slots:slots}]}),now)
            verify(dashboard.model.ok)
            dashboard.dim=false; dashboard.summaryMode=false; dashboard.navigate(0); dashboard.selected=28
            for(var i=0;i<3;i++) {
                var mode=["prices","energy","costs"][i]
                dashboard.selectView(mode)
                wait(100)
                var preview=grabImage(dashboard)
                if (preview.width>0 && preview.height>0) {
                    preview.save("tibber-preview-"+mode+".png")
                } else {
                    var captured=false, saved=false
                    verify(dashboard.grabToImage(function(result) {
                        saved=result.saveToFile("tibber-preview-"+mode+".png")
                        captured=true
                    }))
                    tryVerify(function() { return captured }, 3000)
                    verify(saved)
                }
            }
            dashboard.selectView("prices")
            dashboard.model=Model.empty("No data")
        }
        function test_summary() {
            var now=1798844400+36000
            dashboard.summary=Model.summaryDecode(JSON.stringify({version:1,generatedAt:now,year:2027,
                through:1798844400,offset:60,months:[{month:1,expected:96,metrics:[[96,96000],[96,0],[96,19200000],[96,0]]}]}),now)
            verify(dashboard.summary.ok)
            dashboard.summaryMode=true
            var view=findChild(dashboard,"summaryView")
            verify(view.visible)
            compare(view.period.net,19200000)
            view.selected=0
            compare(view.period.month,1)
            var back=findChild(dashboard,"backFromSummary")
            mouseClick(back,back.width/2,back.height/2)
            verify(!dashboard.summaryMode)
            dashboard.summary=Model.emptySummary("Expired")
            compare(view.period,null)
        }
        function test_dashboard() {
            dashboard.model=fixture()
            verify(dashboard.model.ok)
            compare(dashboard.day.slots.length,96)
            mouseClick(findChild(dashboard,"previousDay"),20,15)
            compare(dashboard.dayOffset,-1)
            mouseClick(findChild(dashboard,"nextDay"),20,15)
            compare(dashboard.dayOffset,0)
            verify(dashboard.slot!==null)
            compare(card.display.value,"€0.200")
            var graph=findChild(dashboard,"priceGraph")
            verify(graph!==null)
            var plot=findChild(graph,"plotArea")
            mouseClick(plot,plot.width/2,plot.height/2)
            verify(dashboard.selected>=47 && dashboard.selected<=48)
            verify(dashboard.detailsOpen)
            compare(mini.day.slots.length,96)
            dashboard.selected=4
            compare(dashboard.slot.label,"01:00")
            mouseClick(findChild(dashboard,"energyTab"),20,15)
            compare(graph.field,"importWh")
            mouseClick(findChild(dashboard,"exportSeries"),20,15)
            compare(graph.field,"exportWh")
            mouseClick(findChild(dashboard,"costsTab"),20,15)
            compare(graph.field,"importCost")
            mouseClick(findChild(dashboard,"exportSeries"),20,15)
            compare(graph.field,"exportRevenue")
            verify(!dashboard.detailsOpen)
            var details=findChild(dashboard,"quarterDetails")
            verify(details.visible)
            mouseClick(details,details.width/2,details.height/2)
            verify(dashboard.detailsOpen)
            mouseClick(findChild(dashboard,"nextQuarter"),20,15)
            compare(dashboard.selected,5)
            mouseClick(findChild(dashboard,"previousQuarter"),20,15)
            compare(dashboard.selected,4)
            mouseClick(findChild(dashboard,"pricesTab"),20,15)
            compare(graph.field,"importPrice")
            dashboard.exportRate=true
            dashboard.dim=true
            wait(20)
            dashboard.model=Model.empty("Data stale")
            compare(dashboard.day,null)
            compare(card.display.value,"--")
        }
    }
}

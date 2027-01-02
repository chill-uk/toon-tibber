import QtQuick 2.1
import QtTest 1.1
import "../../app/tibber" as Tibber
import "../../app/tibber/Model.js" as Model
import "../../app/tibber/History.js" as H
Item {
    width:800; height:416
    Tibber.TibberDashboard { id:dashboard; anchors.fill:parent }
    Tibber.TibberMetricCard { id:card; width:160;height:130;visible:false;model:dashboard.model }
    TestCase {
        name:"Dashboard"; when:windowShown
        function fixture() {
            var start=1798844400,now=start+15*3600,slots=[]
            for(var i=0;i<96;i++){
                var price=i<24?100000:i<44?220000:i<56?-20000:i<68?210000:i<84?350000:230000
                price+=i%5*1000
                var imported=100+(i%11)*18,exported=i>=36&&i<56?70+i%5*15:0
                var sell=price-75000
                slots.push([60,imported,exported,price,sell,Model.settled(imported,price),Model.settled(exported,sell)])
            }
            return Model.decode(JSON.stringify({version:1,mode:"demo",generatedAt:now,
                days:[{date:Model.localDate(start-86400,60),start:start-86400,slots:slots},
                      {date:Model.localDate(start,60),start:start,slots:slots},
                      {date:Model.localDate(start+86400,60),start:start+86400,slots:slots}]}),now)
        }
        function init(){
            dashboard.model=fixture()
            dashboard.summary=Model.summaryDecode(JSON.stringify({version:1,generatedAt:1798844400+54000,year:2027,
                through:1798844400,offset:60,months:[{month:1,expected:96,metrics:[[96,96000],[96,0],[96,19200000],[96,0]]}]}),1798844400+54000)
            dashboard.dim=false;dashboard.navigate(0);dashboard.monthOffset=0;dashboard.yearOffset=0
            dashboard.selectView(0);dashboard.selectPeriod(0)
        }
        function click(name,x,y){var item=findChild(dashboard,name);verify(item!==null);mouseClick(item,x===undefined?item.width/2:x,y===undefined?item.height/2:y)}
        function test_dashboard(){
            verify(dashboard.model.ok);compare(dashboard.bins.length,96)
            click("previousDay");compare(dashboard.dayOffset,-1)
            click("nextDay");compare(dashboard.dayOffset,0)
            compare(dashboard.field,"importWh")
            verify(dashboard.rates[48]<0)
            compare(dashboard.bars[95],null)
            click("viewDropdown");verify(dashboard.menuOpen)
            click("viewOption1");compare(dashboard.field,"exportWh");verify(!dashboard.menuOpen)
            var unit=findChild(dashboard,"unitSelector")
            mouseClick(unit,unit.width*0.75,unit.height/2);compare(dashboard.field,"exportRevenue")
            click("viewDropdown");click("viewOption2");compare(dashboard.field,"importPrice");verify(!dashboard.overlay)
            click("viewDropdown");click("viewOption3");compare(dashboard.field,"net");verify(!dashboard.overlay)
            click("plotArea");verify(dashboard.selected>=47&&dashboard.selected<=48)
            dashboard.model=Model.empty("Data stale");compare(dashboard.day,null);compare(card.display.value,"--")
        }
        function test_summary(){
            verify(dashboard.summary.ok)
            var p=findChild(dashboard,"periodSelector")
            mouseClick(p,p.width/2,p.height/2);compare(dashboard.period,1);compare(dashboard.bins.length,31)
            compare(dashboard.metric("importWh"),96000)
            compare(dashboard.bars[10],null)
            mouseClick(p,p.width*0.85,p.height/2);compare(dashboard.period,2);compare(dashboard.bins.length,12)
            compare(dashboard.bars[0],96);compare(dashboard.bars[1],null)
            dashboard.summary=Model.emptySummary("Expired");compare(dashboard.bars[0],null)
        }
        function capture(name){
            wait(150)
            var image=grabImage(dashboard)
            if(image.width>0&&image.height>0)image.save("tibber-preview-"+name+".png")
            else {
                var captured=false,saved=false
                verify(dashboard.grabToImage(function(result){saved=result.saveToFile("tibber-preview-"+name+".png");captured=true}))
                tryVerify(function(){return captured},3000);verify(saved)
            }
        }
        function test_visuals(){
            var keys=["importWh","exportWh","importCost","exportRevenue"], metrics=[], expected=0
            for(var k=0;k<4;k++) metrics.push([0,0])
            for(var d=0;d<=dashboard.model.todayIndex;d++){
                var t=dashboard.model.days[d].totals; expected+=t.expected
                for(var j=0;j<4;j++){metrics[j][0]+=t[keys[j]].count;metrics[j][1]+=t[keys[j]].value}
            }
            dashboard.summary=Model.summaryDecode(JSON.stringify({version:1,generatedAt:1798844400+54000,year:2027,
                through:1798844400+53100,offset:60,months:[{month:1,expected:expected,metrics:metrics}]}),1798844400+54000)
            for(var i=0;i<4;i++){dashboard.selectView(i);capture(["import","export","prices","net"][i])}
            dashboard.selectView(0);dashboard.selectPeriod(1);capture("month")
            dashboard.selectPeriod(2);capture("year")
            dashboard.selectPeriod(0);dashboard.menuOpen=true;capture("dropdown")
            dashboard.menuOpen=false;dashboard.selected=28;capture("quarter")
            dashboard.selected=-1;dashboard.dim=true;capture("dim")
        }
    }
}

import QtQuick 2.1
import "History.js" as H
Item {
    id: root
    property var bins: []
    property var bars: []
    property var rates: []
    property string unit: "kWh"
    property bool overlay: true
    property bool dim: false
    property int period: 0
    property int selected: -1
    property color ink: dim ? "#e5ebee" : "#182023"
    property color muted: dim ? "#a4b0b7" : "#656b6d"
    property color grid: dim ? "#45545c" : "#d1d4d7"
    property color barColor: dim ? "#5bb7ca" : "#075a73"
    property var axis: H.niceScale(bars)
    property var rateAxis: H.niceScale(rates)
    signal binSelected(int i)
    onBarsChanged: plot.requestPaint()
    onRatesChanged: plot.requestPaint()
    onAxisChanged: plot.requestPaint()
    onRateAxisChanged: plot.requestPaint()
    onSelectedChanged: plot.requestPaint()
    onDimChanged: plot.requestPaint()
    onOverlayChanged: plot.requestPaint()
    function axisText(v) { return String(Math.round(v*100)/100); }
    Text { x:0; y:0; text:root.unit; font.pixelSize:12; color:root.muted }
    Text { anchors.right:parent.right; y:0; visible:root.overlay; text:"ct/kWh"; font.pixelSize:12; color:root.muted }
    Canvas {
        id:plot; objectName:"plotArea"
        x:31; y:23; width:parent.width-62; height:Math.max(1,parent.height-46)
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        function yy(v,a){return height-(v-a.min)/(a.max-a.min)*height;}
        onPaint: {
            var c=getContext("2d"); c.clearRect(0,0,width,height);
            var a=root.axis, r=root.rateAxis, n=root.bars.length, w=width/Math.max(1,n);
            c.lineWidth=1; c.strokeStyle=root.grid;
            for(var k=0;k<=Math.round((a.max-a.min)/a.step);k++){
                var y=yy(a.min+k*a.step,a); c.beginPath();c.moveTo(0,y);c.lineTo(width,y);c.stroke();
            }
            if(root.selected>=0){c.fillStyle=root.dim?"#42575f":"#dce4e7";c.fillRect(root.selected*w,0,w,height);}
            for(var i=0;i<n;i++){
                var v=root.bars[i]; if(!H.valid(v))continue;
                var y0=yy(0,a), y1=yy(v,a);
                c.fillStyle=v<0?"#d47d52":root.barColor;
                c.fillRect(i*w+w*0.12,Math.min(y0,y1),Math.max(1,w*0.76),Math.max(1,Math.abs(y1-y0)));
            }
            if(root.overlay){
                c.strokeStyle=root.ink;c.lineWidth=2;c.beginPath();var open=false;
                for(var j=0;j<root.rates.length;j++){
                    var rate=root.rates[j];
                    if(!H.valid(rate)){open=false;continue;}
                    var py=yy(rate,r), px=j*w;
                    if(!open)c.moveTo(px,py);else c.lineTo(px,py);
                    c.lineTo(px+w,py);open=true;
                }
                c.stroke();
            }
        }
        MouseArea { anchors.fill:parent; onClicked:if(root.bins.length)root.binSelected(Math.min(root.bins.length-1,Math.floor(mouse.x/width*root.bins.length))) }
    }
    Repeater {
        model:Math.round((root.axis.max-root.axis.min)/root.axis.step)+1
        Text { x:0; width:27; horizontalAlignment:Text.AlignRight; y:plot.y+plot.height-index*root.axis.step/(root.axis.max-root.axis.min)*plot.height-height/2
            color:root.muted; font.pixelSize:11; text:root.axisText(root.axis.min+index*root.axis.step) }
    }
    Repeater {
        model:root.overlay?Math.round((root.rateAxis.max-root.rateAxis.min)/root.rateAxis.step)+1:0
        Text { anchors.right:root.right; y:plot.y+plot.height-index*root.rateAxis.step/(root.rateAxis.max-root.rateAxis.min)*plot.height-height/2
            color:root.muted; font.pixelSize:11; text:root.axisText(root.rateAxis.min+index*root.rateAxis.step) }
    }
    Repeater {
        model:root.period===0?5:root.period===1?5:4
        Text {
            property int count:root.period===2?3:4
            property int pos:Math.round(index*root.bins.length/count)
            x:Math.max(0,Math.min(root.width-width,plot.x+plot.width*index/count-width/2))
            y:plot.y+plot.height+8; color:root.muted; font.pixelSize:11
            text:root.period===0?(index===4?"24:00":root.bins[pos]?root.bins[pos].label:["00:00","06:00","12:00","18:00"][index]):
                 root.period===1?String(Math.min(root.bins.length,pos+1)):["Jan","May","Sep","Dec"][index]
        }
    }
}

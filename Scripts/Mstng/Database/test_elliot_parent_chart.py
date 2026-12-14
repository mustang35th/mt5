"""Exercise combined parent labels through production formatting and point drawing."""
import re
import unittest

from test_elliot_panel import API, live_fixture, panel_data_fixture, table_fixture
from test_m5_observation_history_reader import ROOT, method, run_csharp
from test_wave_draw_timing import label_fixture


def adapt(body):
    body = body.replace("::", ".").replace("NULL", "null")
    body = re.sub(r"\b(Wave|ZigZagPoint)\s*\*", r"\1 ", body)
    body = body.replace("ElliotTableRowData row;", "ElliotTableRowData row=new ElliotTableRowData();")
    return body


class ElliotParentChartTests(unittest.TestCase):
    def test_combined_label_scope_endpoints_and_single_object_updates(self):
        build = adapt(method((ROOT / "Include/Mstng/Draw/ElliotChartParentLabel.mqh").read_text(encoding="utf-8-sig"), "build"))
        draw = adapt(method((ROOT / "Include/Mstng/Draw/DrawElliot.mqh").read_text(encoding="utf-8-sig"), "setWave"))
        draw = draw.replace("CArrayObj *zigZagPointList = &(wave.zigZagPointList);", "PointList zigZagPointList=wave.zigZagPointList;")
        draw = draw.replace("(string)isUpper", "isUpper.ToString()").replace("color fontColor", "int fontColor").replace("datetime drawDatetime", "long drawDatetime")
        source = (ROOT / "Include/Mstng/Draw/ElliotWaveLabelBuilder.mqh").read_text(encoding="utf-8-sig")
        builder = adapt(method(source, "build")).replace("GetPointer(fromWave)", "fromWave")
        builder = builder.replace("parentSuffix, parentTooltip)", "ref parentSuffix, ref parentTooltip)")
        point_info = adapt(method(source, "getPointInfoText"))
        draw = draw.replace("ElliotWaveLabel label;", "ElliotWaveLabel label=new ElliotWaveLabel();")
        draw = draw.replace("pointX, pointY)", "out pointX, out pointY)")
        live = live_fixture().replace("public class Wave {", """public class Wave {
 public int index;public string toString(){return "";}public string getConfirmedLabel(){return "【未】";}
""")
        live = live.replace("public class ZigZagPoint {", """public class ZigZagPoint {
 public MarketContext marketContext=new MarketContext();public bool isPeak;
 public string getTextFibonacci(){return "";}public string getTextPipsDiff(){return "";}public string getTextRate(){return "";}
 public string getTextSimple(){Fixture.formatted++;return "DETAIL ▲"+elliotLabel+(String.IsNullOrEmpty(subElliotLabel) ? "" : "."+subElliotLabel);}
""")
        live = live.replace("public class StringUtil {", "public class StringUtil {public static bool isEmpty(string value){return String.IsNullOrEmpty(value);}public static string zeroPadding(int value,int length){return value.ToString().PadLeft(length,'0');}")
        program = ("using System.Collections.Generic;using System.Linq;\n"
                   + API + table_fixture() + panel_data_fixture() + live + r'''
public class ElliotChartParentLabel : MqlApi {
 public const int ELLIOT_PARENT_LATEST_POINT=0,ELLIOT_PARENT_LATEST_WAVE=1,ELLIOT_PARENT_VISIBLE_RANGE=2;
 public static bool isElliotParentDisplayRangeValid(int range){return range>=0 && range<=2;}
 public static bool build(Wave fromWave,int fromPosition,int fromRange,ref string fromText,ref string fromTooltip){
''' + build + r'''
 }
}
public class ElliotWaveLabel {public string text,tooltip;public int fontColor;public double level;}
public class ElliotWaveLabelBuilder : MqlApi {
 const int White=99;
 static string getPointInfoText(ZigZagPoint fromPoint){
''' + point_info + r'''
 }
 public static void build(Wave fromWave,ZigZagPoint fromPoint,int fromIndex,bool fromLast,bool fromUpper,
    bool fromShowParent,int fromRange,Properties fromProperties,double fromUpLevel,double fromDownLevel,
    WaveDrawTiming fromTiming,ElliotWaveLabel fromLabel){
''' + builder + r'''
 }
}
public class ElliotWaveLabelPosition {
 public static double getDrawPrice(long time,double price,double level,int size,int lane,DrawChartTextContext context,
     Properties properties,bool clamp,int higher){Fixture.vertical++;return price;}
}
public class DrawChartTextContext {
 public int chartWidth=1000,measuredRightWidth;public bool loadChartWidth(){return true;}
 public bool loadPoint(long time,double price,out int x,out int y){
  return Fixture.ChartTimePriceToXY(0,0,time,price,out x,out y);
 }
}
public class DrawChartTextBounds {
 public static bool fitTime(long time,double price,string text,string font,int size,int width,bool center,DrawChartTextContext context,bool outside,bool adjust,WaveDrawTiming timing){Fixture.fits++;context.measuredRightWidth=52;return true;}
}
public class Constant {public const string PREFIX="Legacy-";}
public class DrawUtil {public static void setText(string name,string font,int color,int size,string text,long time,double price){}}
public class Item {public int color;public string text,tooltip;public double price;public long time;}
public class DrawWaveObjectCache {
 public Dictionary<string,Item> items=new Dictionary<string,Item>();
 public bool reuseLeftText(string name,string font,int color,int size,string text,long time,string tooltip,int pointX){
  if(pointX>=-52)return false;
  addText(name,font,color,size,text,time,10,tooltip,52);return true;
 }
 public void addText(string name,string font,int color,int size,string text,long time,double price,string tooltip,int rightWidth){
  if(rightWidth!=52)throw new Exception("measured right width not forwarded");
  items[name]=new Item{color=color,text=text,tooltip=tooltip,price=price,time=time};
 }
}
public class Properties {
 public int elliotUpColor=1,elliotDownColor=2,elliotMikakuteiUpColor=3,elliotMikakuteiDownColor=4;
 public string elliotFontFace="MS Gothic";
}
public class Logger {
 public bool isDebugOutputEnabled(){return false;}public void debug(string method,string text){}
}
public class LogUtil {
 public static void printMethodStart(Logger logger,string method){}public static void printMethodEnd(Logger logger,string method,bool value){}
}
public class Fixture : MqlApi {
 public Logger logger=new Logger();public Properties drawProperties=new Properties();
 public DrawWaveObjectCache waveObjectCache=new DrawWaveObjectCache();
 public bool parentInfoVisible=true,adjustRightBoundary=true;public int parentDisplayRange=2,reservedRightWidth=100;
 public const string __FUNCTION__="setWave";
 public static long firstVisible=0,lastVisible=long.MaxValue;
 public static bool ChartTimePriceToXY(int chart,int window,long time,double rate,out int xpos,out int ypos){
  xpos=time<firstVisible ? leftX : time>lastVisible ? 1000 : 500;ypos=100;return true;
 }
 public static int Period(){return 1;}
 public static string StringFormat(string format,string value){return value;}
 public static int formatted,leftX=-1,vertical,fits;
 public bool clampVertical;public int layoutHigherTimeFrameDisplayCount=3;
 public void setWave(Wave wave,string name,int fontSize,double upLevel,double downLevel,int fromEdgeLane,DrawChartTextContext fromContext,WaveDrawTiming fromTiming=null){
''' + draw + r'''
 }
 static void Check(bool value,string reason){if(!value)throw new Exception(reason);}
 static string Build(Wave wave,int pos,int range){
  string text="",tooltip="";return ElliotChartParentLabel.build(wave,pos,range,ref text,ref tooltip) ? text : "";
 }
 static void Render(Fixture fixture,Wave wave){
  fixture.waveObjectCache.items.Clear();
  fixture.setWave(wave,"Elliot0",12,0,1.5,3,new DrawChartTextContext());
 }
 public static string Run(){
  var wave=new Wave();int[] indices={0,1,2,3,3,3};double[] rates={100,101,100.5,101,100.8,102};
  wave.zigZagPointList.values=new ZigZagPoint[6];
  for(int i=0;i<6;i++)wave.zigZagPointList.values[i]=new ZigZagPoint{
   orgElliotLabel="",elliotIndex=indices[i],elliotLabel=indices[i].ToString(),subElliotLabel="",barTime=1000+i*3600,rate=rates[i]};
  wave.zigZagPointList.values[3].subElliotLabel="i";
  wave.zigZagPointList.values[4].subElliotLabel="ii";
  wave.zigZagPointList.values[5].subElliotLabel="iii";
  var fixture=new Fixture();fixture.parentInfoVisible=false;Render(fixture,wave);
  var original=fixture.waveObjectCache.items.ToDictionary(pair=>pair.Key,pair=>pair.Value.text);
  lastVisible=11800;formatted=0;Render(fixture,wave);
  Check(formatted==3 && fixture.waveObjectCache.items.Count==3,"skip formatting right outside anchors");
  fixture.reservedRightWidth=0;Render(fixture,wave);
  Check(fixture.waveObjectCache.items.Count==5,"no clipping without a reserved region");
  fixture.reservedRightWidth=100;lastVisible=long.MaxValue;
  firstVisible=11800;leftX=-53;vertical=fits=0;Render(fixture,wave);
  Check(vertical==3 && fits==3 && fixture.waveObjectCache.items.Count==5,"skip only fully hidden cached labels");
  leftX=-52;vertical=fits=0;Render(fixture,wave);
  Check(vertical==5 && fits==5,"scroll back to boundary recomputes positions");
  firstVisible=0;leftX=-1;
  fixture.parentInfoVisible=true;Render(fixture,wave);
  foreach(var pair in fixture.waveObjectCache.items){
   string expected=original[pair.Key];
   if(pair.Key=="Elliot0_w00_i05")expected+=" ［親 FE150.0% / 150.0p］";
   Check(pair.Value.text==expected,"ON retains all original information and only appends at last subwave");
  }
  Check(fixture.waveObjectCache.items.Count==5 && !fixture.waveObjectCache.items.Keys.Any(key=>key.Contains("Parent")),"one existing object per point, no separate parent");
  Check(fixture.waveObjectCache.items["Elliot0_w00_i03"].text=="DETAIL ▲3.i","intermediate point preserves original full information");
  var last=fixture.waveObjectCache.items["Elliot0_w00_i05"];
  Check(last.text=="DETAIL ▲3.iii ［親 FE150.0% / 150.0p］" && last.price==102 && last.time==19000,"combined text at original point anchor");
  Check(last.tooltip.Contains("DETAIL") && last.tooltip.Contains("起点 SRV") && last.tooltip.Contains("終点 SRV"),"point details and parent boundaries retained");
  string[] savedSubLabels=wave.zigZagPointList.values.Select(point=>point.subElliotLabel).ToArray();
  // Native unassigned string fields must be treated as absent, just like "".
  foreach(var point in wave.zigZagPointList.values)point.subElliotLabel=null;
  fixture.setWave(wave,"Elliot0",12,0,1.5,3,new DrawChartTextContext());
  Check(fixture.waveObjectCache.items.Values.All(item=>!item.text.Contains("［親") && item.tooltip==""),
    "NULL subwave label must not add parent to main-only labels such as 1 or A");
  foreach(var point in wave.zigZagPointList.values)point.subElliotLabel="";
  // Reuse the same object names without clearing the previously combined labels.
  fixture.setWave(wave,"Elliot0",12,0,1.5,3,new DrawChartTextContext());
  Check(fixture.waveObjectCache.items.Count==5
   && fixture.waveObjectCache.items.Values.All(item=>!item.text.Contains("［親") && item.tooltip==""),
   "subwaves disappearing removes parent suffix and tooltip from existing objects");
  for(int i=0;i<savedSubLabels.Length;i++)wave.zigZagPointList.values[i].subElliotLabel=savedSubLabels[i];
  Render(fixture,wave);
  Check(fixture.waveObjectCache.items["Elliot0_w00_i05"].text.Contains("［親 FE150.0%"),
   "parent suffix returns only after subwaves return");
  wave.isConfirmed=false;Render(fixture,wave);
  Check(fixture.waveObjectCache.items["Elliot0_w00_i05"].text.StartsWith("【未】"),"unconfirmed prefix retained");
  Check(fixture.waveObjectCache.items["Elliot0_w00_i05"].color==4 && fixture.waveObjectCache.items["Elliot0_w00_i04"].color==2,"only last trough uses unconfirmed color");
  var endpoint=wave.zigZagPointList.values[5];endpoint.isPeak=true;endpoint.orgElliotLabel="1";Render(fixture,wave);
  last=fixture.waveObjectCache.items["Elliot0_w00_i05"];
  Check(last.color==3 && last.text.StartsWith("【未】DETAIL ▲3.iii[1]") && last.tooltip.StartsWith("DETAIL ▲3.iii[1]"),"unconfirmed peak and original label");
  wave.isConfirmed=true;Render(fixture,wave);
  Check(fixture.waveObjectCache.items["Elliot0_w00_i05"].color==1,"confirmed peak");
  endpoint.isPeak=false;endpoint.orgElliotLabel="";
  Array.Resize(ref wave.zigZagPointList.values,7);
  wave.zigZagPointList.values[6]=new ZigZagPoint{elliotIndex=3,elliotLabel="3",subElliotLabel="iv",rate=102.2,barTime=22600};
  Render(fixture,wave);
  Check(fixture.waveObjectCache.items["Elliot0_w00_i05"].text=="DETAIL ▲3.iii"
   && fixture.waveObjectCache.items["Elliot0_w00_i06"].text.Contains("FE170.0% / 170.0p"),"parent follows new last subwave point");
  wave.zigZagPointList.values[6].subElliotLabel="";
  Check(Build(wave,5,2).Contains("FE150.0%") && Build(wave,6,2)=="","last subwave point chosen even if trailing main point has no sublabel");
  wave.zigZagPointList.values[6].subElliotLabel=null;
  Check(Build(wave,5,2).Contains("FE150.0%") && Build(wave,6,2)=="",
    "NULL trailing main label neither hides valid parent nor gets its own parent suffix");
  wave.zigZagPointList.values[6].subElliotLabel="";
  Check(Build(wave,5,0)=="","latest point scope excludes earlier subwave");
  wave.index=1;
  Check(Build(wave,5,1)=="" && Build(wave,5,2).Contains("FE150.0%"),"historical Wave scope");
  wave.index=0;
  wave.zigZagPointList.values[1].subElliotLabel="i";wave.zigZagPointList.values[2].subElliotLabel="ii";
  Check(Build(wave,1,2).Contains("FE— / 100.0p") && Build(wave,2,2).Contains("FE— / 50.0p"),"first and retracement parents do not mislabel F as FE");
  wave.zigZagPointList.values[1].rate=100;
  Check(Build(wave,5,2).Contains("FE? / 150.0p"),"zero reference retains pips but unknown FE");
  wave.zigZagPointList.values[2]=null;
  Check(Build(wave,5,2)=="","missing parent interval adds no parent label");
  wave.zigZagPointList.values[2]=new ZigZagPoint{elliotIndex=2,elliotLabel="2",subElliotLabel="",rate=100.5,barTime=8200};
  wave.zigZagPointList.values[1].rate=101;
  fixture.parentInfoVisible=false;Render(fixture,wave);
  Check(fixture.waveObjectCache.items.Values.All(item=>item.text.StartsWith("DETAIL")),"OFF restores prior point display");
  fixture.parentInfoVisible=true;firstVisible=20000;Render(fixture,wave);
  Check(fixture.waveObjectCache.items["Elliot0_w00_i05"].text.StartsWith("DETAIL"),"offscreen point is not decorated");
  firstVisible=0;
  wave.zigZagPointList.values[1].subElliotLabel="";
  wave.zigZagPointList.values[2].subElliotLabel="";
  wave.zigZagPointList.values[5].rate=103;
  foreach(int frame in new int[]{5,15,60}){
   wave.marketContext.timeFrame=frame;
   foreach(var point in wave.zigZagPointList.values)point.marketContext.timeFrameLabel="TF"+frame;
   fixture.parentInfoVisible=false;Render(fixture,wave);
   var higherOriginal=fixture.waveObjectCache.items.ToDictionary(pair=>pair.Key,pair=>pair.Value);
   fixture.parentInfoVisible=true;Render(fixture,wave);
   foreach(var pair in fixture.waveObjectCache.items){
    var before=higherOriginal[pair.Key];
    string expected=before.text;
    if(pair.Key=="Elliot0_w00_i05")expected+=" ［親 FE250.0% / 250.0p］";
    Check(pair.Value.text==expected && pair.Value.text.StartsWith("TF"+frame+" ")
     && pair.Value.time==before.time && pair.Value.price==before.price,
     "higher timeframe keeps full original label and anchor, appending its own parent only at last subwave");
   }
   Check(fixture.waveObjectCache.items.Count==higherOriginal.Count,"higher labels are not suppressed for overlap");
   Check(fixture.waveObjectCache.items["Elliot0_w00_i05"].tooltip.Contains("起点 SRV"),"higher parent tooltip includes interval");
  }
  fixture.parentDisplayRange=0;Render(fixture,wave);
  Check(fixture.waveObjectCache.items.Values.All(item=>!item.text.Contains("［親")),"higher latest-point scope excludes earlier subwave");
  fixture.parentDisplayRange=1;Render(fixture,wave);
  Check(fixture.waveObjectCache.items["Elliot0_w00_i05"].text.Contains("FE250.0%"),"higher latest-Wave scope includes last subwave");
  wave.index=1;Render(fixture,wave);
  Check(fixture.waveObjectCache.items.Values.All(item=>item.color==99),"historical points stay white");
  Check(fixture.waveObjectCache.items.Values.All(item=>!item.text.Contains("［親")),"higher latest-Wave scope excludes old Wave");
  fixture.parentDisplayRange=2;Render(fixture,wave);
  Check(fixture.waveObjectCache.items["Elliot0_w01_i05"].text.Contains("FE250.0%"),"higher visible scope includes old Wave");
  foreach(var point in wave.zigZagPointList.values)point.subElliotLabel=null;
  fixture.setWave(wave,"Elliot0",12,0,1.5,3,new DrawChartTextContext());
  Check(fixture.waveObjectCache.items.Values.All(item=>!item.text.Contains("［親") && item.tooltip==""),"higher subwaves disappearing clears parent suffix and tooltip");
  string text="stale",tooltip="stale";
  Check(!ElliotChartParentLabel.build(null,1,2,ref text,ref tooltip) && text=="" && tooltip=="","missing Wave clears outputs");
  Check(Build(wave,-1,2)=="" && Build(wave,99,2)=="" && Build(wave,5,99)=="","invalid range and indices rejected");
  return "OK";
 }
}
''')
        self.assertIn("OK", run_csharp(label_fixture(program), "[Fixture]::Run()"))


if __name__ == "__main__":
    unittest.main()

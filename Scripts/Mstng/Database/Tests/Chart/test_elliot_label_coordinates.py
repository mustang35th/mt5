"""Exercise the coordinate cache shared by Elliott wave labels."""
import re
import unittest
import sys
from pathlib import Path

TESTS_DIR = str(Path(__file__).resolve().parents[1])
if TESTS_DIR not in sys.path:
    sys.path.insert(0, TESTS_DIR)

from Common.test_chart_view_cache import direct_view_reads
from Common.test_m5_observation_history_reader import DRAWER, extracted_methods, method, run_csharp


def position_cache_fixture():
    source = (DRAWER.parents[1] / "Wave/Label/ElliotLabelCoordinateCache.mqh").read_text(encoding="utf-8-sig")
    view = (DRAWER.parents[1] / "Wave/Label/ElliotLabelViewKeyCache.mqh").read_text(encoding="utf-8-sig")
    source = source.replace("this.view.", "this.") + "\n" + view.replace(") const {", ") {")
    methods = extracted_methods(source, ("invalidateView", "getShape", "horizontalKey", "retainedX",
                                        "clear", "prepare", "preparePoints", "get", "store", "getViewKey", "readPrices", "getPriceRange", "matchesView", "stillInvalid"))
    methods = direct_view_reads(methods).replace("DrawChartViewCache.getProjectionRevision(fromChartId)", "revisionId")
    methods = methods.replace("DrawWorkload.recordLabelViewReuse();", "viewHits++;")
    methods = methods.replace("DrawWorkload.recordInvalidRange", "recordInvalidRange")
    methods = methods.replace("DrawWorkload.isActive()", "diagnostics")
    methods = methods.replace("DrawChartViewCache.beginPriceRetry(fromChartId)", "beginPriceRetry()")
    methods = methods.replace("this.readPrices(fromChartId, minimum, maximum)", "this.readPrices(fromChartId, ref minimum, ref maximum)")
    methods = re.sub(r'DrawWorkload\.(recordViewError|recordCheck)\((view\w+)', r'\1("\2"', methods)
    for name in ("minimumPrice", "maximumPrice"):
        methods += "public double " + name + "(){" + re.search(r"double " + name + r"\(\) \{([^}]+)\}", source)[1] + "}"
    methods += "public long firstBar(){" + method(source, "firstBar") + "}"
    methods += 'public long getFirstVisibleBar(){' + method(source, "getFirstVisibleBar") + '}'
    methods += 'public string getProjectionKey(){' + method(source, "getProjectionKey") + '}'
    methods += 'public long getBarTime(int fromIndex){' + method(source, "getBarTime") + '}'
    methods = methods.replace("double fromMinimum, double fromMaximum", "ref double fromMinimum, ref double fromMaximum")
    methods = methods.replace("ArrayFree(this.points)", "this.points=new ElliotLabelProjection[0]")
    methods = methods.replace("ArrayResize(this.points,", "ArrayResize(ref this.points,")
    methods = methods.replace("ArraySize(this.points)", "this.points.Length")
    methods = methods.replace("int fromX, int fromY) {", "ref int fromX, ref int fromY) {", 1)
    methods = re.sub(r"(ChartGet(?:Integer|Double)\(.*?, 0, )(\w+)\)", r"\1out \2)", methods)
    return r'''
 ElliotLabelCoordinateCache markerPositionCache=new ElliotLabelCoordinateCache();
 public class ElliotLabelCoordinateCache {
  public struct ElliotLabelProjection {public long barTime;public double low;public int positionX,positionY;}
  string previousHorizontal="",readHorizontal="";bool retainHorizontal;long[] xTimes=new long[512];int[] xValues=new int[512];
  void ArrayInitialize(long[] a,int value){Array.Clear(a,0,a.Length);}
  public string readShape="",readKey="",invalidRangeKey="";
  bool invalidRange;
  public string invalidPriceRange(){return invalidRangeKey;}
  public int ranges;
  void recordInvalidRange(params object[] args){ranges++;}
  public long revisionId,readRevision,readChart;
  public int viewHits,readWidth,readHeight,skips;
  public bool direct,refreshed;
  ElliotLabelProjection[] points=new ElliotLabelProjection[0];string viewKey="",pendingLabelKey="";long firstVisibleBar;double priceMinimum,priceMaximum;
  const int CHART_FIRST_VISIBLE_BAR=0,CHART_VISIBLE_BARS=1,CHART_SCALE=2,CHART_SHIFT=3,
   CHART_SCALEFIX_11=4,CHART_SCALE_PT_PER_BAR=5,CHART_SHIFT_SIZE=6,CHART_PRICE_MIN=7,CHART_PRICE_MAX=8;
  public long[] settings={400,390,2,1,0,0};public double[] prices={10,1,2};
  public bool failRead,failResize,diagnostics=true;
  public int failedField=-1,lastError,lastCode,viewReads,issues;
  public string lastField="";
  public int retries;
  public bool fixRange;
  bool beginPriceRetry(){retries++;if(fixRange){prices[1]=1;prices[2]=2;}return true;}
  void ResetLastError(){lastError=0;}
  int GetLastError(){return lastError;}
  void recordViewError(string field,int error){lastCode=error;recordCheck(field);}
  public int resumed;
  void recordCheck(string field){lastField=field;issues++;if(field=="markerViewResumed")resumed++;}
  bool MathIsValidNumber(double value){return !double.IsNaN(value) && !double.IsInfinity(value);}
  bool read(int field){
   viewReads++;
   if(failRead || field==failedField){lastError=4200+field;return false;}
   return true;
  }
  bool ChartGetInteger(long chart,int field,int window,out long value){value=settings[field];return read(field);}
  bool ChartGetDouble(long chart,int field,int window,out double value){value=prices[field-6];return read(field);}
  int ArrayResize(ref ElliotLabelProjection[] data,int size){if(failResize)return -1;Array.Resize(ref data,size);return size;}
  string StringFormat(string format,params object[] values){return string.Join("/",values);}
''' + methods + "}\n"


class ProjectionRevisionTests(unittest.TestCase):
    def test_view_issue_identifies_the_first_failed_property(self):
        code = 'using System; public class Fixture {' + position_cache_fixture() + r'''
 public static void Run(){
  string[] keys={"FirstBar","VisibleBars","Scale","Shift","ScaleFix11","ScalePoints","ShiftSize","PriceMin","PriceMax"};
  for(int i=0;i<keys.Length;i++){
   var cache=new ElliotLabelCoordinateCache{failedField=i};
   cache.prepare(0,500,300,391,false);
   if(cache.getProjectionKey()!="" || cache.issues!=1 || cache.lastCode!=4200+i ||
      cache.lastField!="viewApi"+keys[i] || cache.viewReads!=i+1)throw new Exception(keys[i]);
  }
  var view=new ElliotLabelCoordinateCache{failedField=6};
  view.settings[3]=0;view.prepare(0,500,300,391,false);
  if(view.issues!=0 || view.viewReads!=8 || view.getProjectionKey()=="")throw new Exception("shift disabled");
  view.settings[0]=-1;view.prepare(0,500,300,391,false);
  if(view.lastField!="viewInvalidFirst")throw new Exception("first");
  view.settings[0]=0;view.settings[1]=0;view.prepare(0,500,300,391,false);
  if(view.lastField!="viewInvalidVisible" || view.lastCode!=0)throw new Exception("visible");
 }
}'''
        run_csharp(code, "[Fixture]::Run()")

    def test_invalid_price_pair_has_only_one_retry(self):
        code = 'using System; public class Fixture {' + position_cache_fixture() + r'''
 public static void Run(){
  foreach(double high in new double[]{1,0,double.NaN,double.PositiveInfinity}){
   var cache=new ElliotLabelCoordinateCache();
   cache.prices[2]=high;cache.prepare(0,500,300,391,false);
   if(cache.viewReads!=11 || cache.retries!=1 || cache.getProjectionKey()!="" ||
      cache.lastField!="viewRangeRetry" || cache.ranges!=1 || cache.invalidRangeKey=="")throw new Exception("bounded retry");
   cache.fixRange=true;cache.prices[1]=4;cache.prices[2]=3;
   cache.prepare(0,500,300,391,false);
   if(cache.viewReads!=22 || cache.retries!=2 || cache.getProjectionKey()=="" || cache.lastField!="viewRangeRecovered" || cache.ranges!=1 || cache.invalidRangeKey!=""
      || cache.minimumPrice()!=1 || cache.maximumPrice()!=2)throw new Exception("both limits refreshed");
  }
 }
}'''
        run_csharp(code, "[Fixture]::Run()")

    def test_same_scope_only_and_failed_read_retry(self):
        code = 'using System; public class Fixture {' + position_cache_fixture() + r'''
 public static void Run(){
  var cache=new ElliotLabelCoordinateCache();
  cache.revisionId=1;cache.prepare(0,500,300,4,false);
  cache.failRead=true;
  if(!cache.matchesView(0,500,300)||cache.viewHits!=1)throw new Exception("reuse");
  if(cache.matchesView(0,501,300)||cache.matchesView(0,500,300))throw new Exception("invalid dimensions");
  cache.failRead=false;
  if(!cache.matchesView(0,500,300))throw new Exception("retry");
  cache.prices[2]=3;cache.revisionId++;
  if(cache.matchesView(0,500,300))throw new Exception("FIT changed");
  cache.prepare(0,500,300,4,false);
  if(cache.viewHits!=2)throw new Exception("compare then prepare");
  cache.revisionId=0;cache.failRead=true;
  if(cache.matchesView(0,500,300))throw new Exception("outside scope");
 }
}'''
        run_csharp(code,"[Fixture]::Run()")

if __name__ == "__main__":
    unittest.main()

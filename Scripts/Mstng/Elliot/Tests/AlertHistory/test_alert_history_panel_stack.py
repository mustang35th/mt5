"""Exercise production panel ordering with an in-memory MT5 object API.

Creation order and properties are simulated. Native rendering/focus still needs
MT5 verification; the production class is compiled separately with MetaEditor.
"""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Analysis.test_elliot_history_readiness import ROOT, class_fixture, run_csharp


def fixture():
    source = (ROOT / 'Include/Mstng/Draw/Alert/DrawHistoryPanelStack.mqh').read_text(encoding='utf-8-sig')
    constants = sorted(set(re.findall(r'\bOBJ(?:PROP)?_\w+', source)))
    declarations = ','.join(f'{name}={index + 1}' for index, name in enumerate(constants))
    source = re.sub(r'\bENUM_OBJECT(?:_PROPERTY_INTEGER)?\b', 'int', source)
    source = re.sub(r'const string &([a-zA-Z]+)\[\]', r'string[] \1', source)
    source = re.sub(r'string &([a-zA-Z]+)\[\]', r'ref string[] \1', source)
    source = re.sub(r'string ([a-zA-Z]+)\[\];', r'string[] \1 = new string[0];', source)
    source = re.sub(r'ArrayFree\(([^)]+)\)', r'ArrayFree(ref \1)', source)
    source = source.replace('this.collect(names)', 'this.collect(ref names)')
    return API.replace('CONSTANTS', declarations) + class_fixture(source, 'DrawHistoryPanelStack')


API = r'''
using System;
using System.Collections.Generic;
using System.Linq;
public class MqlApi {
 public const int CONSTANTS;
 public class Item {
  public int type,sequence;
  public Dictionary<int,long> numbers=new Dictionary<int,long>();
  public Dictionary<int,string> texts=new Dictionary<int,string>();
  public Dictionary<int,double> decimals=new Dictionary<int,double>();
 }
 public static Dictionary<string,Item> objects=new Dictionary<string,Item>();
 public static int created;
 public static string failName="";
 public static int ArraySize<T>(T[] values){return values.Length;}
 public static void ArrayFree<T>(ref T[] values){values=new T[0];}
 public static int ArrayResize<T>(ref T[] values,int count,int reserve=0){Array.Resize(ref values,count);return count;}
 public static void ArrayCopy<T>(ref T[] target,T[] values){target=(T[])values.Clone();}
 public static int StringFind(string value,string token){return value.IndexOf(token,StringComparison.Ordinal);}
 public static int StringLen(string value){return value.Length;}
 public static string StringSubstr(string value,int index){return value.Substring(index);}
 public static string IntegerToString(int value){return value.ToString();}
 public static int MathMin(int left,int right){return Math.Min(left,right);}
 public static int MathMax(int left,int right){return Math.Max(left,right);}
 public static int ObjectsTotal(long chart,int window,int type){return objects.Count;}
 public static string ObjectName(long chart,int index,int window,int type){return objects.Keys.OrderBy(name=>objects[name].sequence).ElementAt(index);}
 public static int ObjectFind(long chart,string name){return objects.ContainsKey(name)?0:-1;}
 public static bool ObjectCreate(long chart,string name,int type,int window,long time,double price){
  if(name==failName)return false;
  if(!objects.ContainsKey(name)){
   objects[name]=new Item{type=type,sequence=++created};
   objects[name].numbers[OBJPROP_TIMEFRAMES]=-1;
  }
  return true;
 }
 public static bool ObjectDelete(long chart,string name){return objects.Remove(name);}
 public static void ObjectsDeleteAll(long chart,string prefix){foreach(string name in objects.Keys.Where(name=>name.StartsWith(prefix,StringComparison.Ordinal)).ToArray())objects.Remove(name);}
 public static long ObjectGetInteger(long chart,string name,int prop){
  if(prop==OBJPROP_TYPE)return objects[name].type;
  long value;return objects[name].numbers.TryGetValue(prop,out value)?value:0;
 }
 public static bool ObjectSetInteger(long chart,string name,int prop,long value){objects[name].numbers[prop]=value;return true;}
 public static string ObjectGetString(long chart,string name,int prop){string value;return objects[name].texts.TryGetValue(prop,out value)?value:"";}
 public static bool ObjectSetString(long chart,string name,int prop,string value){
  if(prop==OBJPROP_NAME){objects[value]=objects[name];objects.Remove(name);}
  else objects[name].texts[prop]=value;
  return true;
 }
 public static double ObjectGetDouble(long chart,string name,int prop){double value;return objects[name].decimals.TryGetValue(prop,out value)?value:0;}
 public static bool ObjectSetDouble(long chart,string name,int prop,double value){objects[name].decimals[prop]=value;return true;}
}
public class Check : MqlApi {
 public static void That(bool value,string message){if(!value)throw new Exception(message);}
 public static void Add(string name,int type){ObjectCreate(0,name,type,0,0,0);}
 public static int Sequence(string name){return objects[name].sequence;}
 public static void Ahead(string front,string back){
  That(Sequence(front)>Sequence(back),"paint order: "+front+" / "+back);
  That(ObjectGetInteger(0,front,OBJPROP_ZORDER)>ObjectGetInteger(0,back,OBJPROP_ZORDER),"click priority: "+front+" / "+back);
 }
 public static DrawHistoryPanelStack Setup(){
  objects.Clear();created=0;failName="";
  var stack=new DrawHistoryPanelStack();stack.initialize(0,"H-");
  Add("H-Panel-Background",OBJ_RECTANGLE_LABEL);Add("H-Panel-Text",OBJ_LABEL);
  Add("H-Ui-Background",OBJ_RECTANGLE_LABEL);Add("H-Ui-Button",OBJ_BUTTON);
  Add("H-Ui-Conditions-Background",OBJ_RECTANGLE_LABEL);Add("H-Ui-Conditions-Note",OBJ_EDIT);
  Add("Other-Panel",OBJ_LABEL);
  That(stack.apply(),"initial order");
  return stack;
 }
 RUN_BODY
}
'''


class PanelStackTests(unittest.TestCase):
    def execute(self, body):
        source = fixture().replace('RUN_BODY', 'public static string Run(){' + body + 'return "OK";}')
        self.assertIn('OK', run_csharp(source, '[Check]::Run()'))

    def test_click_sequence_multiple_activations_and_unchanged_refresh(self):
        self.execute(r'''
        var stack=Setup();int unrelated=Sequence("Other-Panel");
        Ahead("H-Ui-Conditions-Background","H-Ui-Button");
        stack.onClick("H-Panel-Text");That(stack.apply(),"table front");
        Ahead("H-Panel-Background","H-Ui-Conditions-Note");
        Ahead("H-Panel-Text","H-Panel-Background");
        int count=created;stack.onClick("H-Panel-Text");stack.apply();stack.apply();
        That(created==count,"already front and unchanged update reuse all objects");
        stack.activate(1);stack.activate(3);stack.apply();
        Ahead("H-Ui-Conditions-Background","H-Ui-Button");
        Ahead("H-Ui-Background","H-Panel-Text");
        That(Sequence("Other-Panel")==unrelated,"other indicator untouched");
        ''')

    def test_edit_preserves_identity_and_text_until_confirm_then_copies_properties(self):
        self.execute(r'''
        var stack=Setup();stack.activate(0);stack.apply();
        string name="H-Ui-Conditions-Note";
        ObjectSetString(0,name,OBJPROP_TEXT,"memo 日本語");ObjectSetString(0,name,OBJPROP_TOOLTIP,"help");
        ObjectSetString(0,name,OBJPROP_FONT,"MS Gothic");ObjectSetInteger(0,name,OBJPROP_BGCOLOR,456);
        ObjectSetInteger(0,name,OBJPROP_XDISTANCE,123);ObjectSetInteger(0,name,OBJPROP_READONLY,0);
        int original=Sequence(name);stack.onClick(name);Add("H-Ui-New",OBJ_LABEL);stack.apply();
        That(Sequence(name)==original,"edit identity/caret retained during redraw");
        stack.endEdit();stack.apply();
        Ahead("H-Ui-Conditions-Background","H-Panel-Text");
        That(ObjectGetString(0,name,OBJPROP_TEXT)=="memo 日本語","draft preserved");
        That(ObjectGetString(0,name,OBJPROP_TOOLTIP)=="help"&&ObjectGetString(0,name,OBJPROP_FONT)=="MS Gothic","text properties copied");
        That(ObjectGetInteger(0,name,OBJPROP_XDISTANCE)==123&&ObjectGetInteger(0,name,OBJPROP_BGCOLOR)==456,"geometry and color copied");
        That(ObjectGetInteger(0,name,OBJPROP_READONLY)==0&&ObjectGetInteger(0,name,OBJPROP_TIMEFRAMES)==-1,"input editable and visible");
        ''')

    def test_new_rows_recreated_names_and_menu_keep_front_order(self):
        self.execute(r'''
        var stack=Setup();stack.activate(0);stack.apply();
        Add("H-List-Background",OBJ_BUTTON);Add("H-List-Row-0-Background",OBJ_BUTTON);Add("H-List-Row-0-Text",OBJ_LABEL);
        stack.apply();Ahead("H-Panel-Background","H-List-Row-0-Text");
        stack.activate(5);stack.apply();Ahead("H-List-Row-0-Text","H-List-Row-0-Background");
        ObjectDelete(0,"H-Panel-Text");Add("H-Panel-Text",OBJ_LABEL);stack.invalidate();stack.apply();
        Ahead("H-List-Background","H-Panel-Text");
        Add("H-Ui-Option-0",OBJ_BUTTON);stack.activate(0);stack.apply();
        Ahead("H-Ui-Option-0","H-Panel-Text");
        Add("H-Wave-Line",999);ObjectSetInteger(0,"H-Wave-Line",OBJPROP_BACK,1);
        int count=created;stack.apply();That(created==count,"background chart drawings do not rebuild panels");
        That(stack.groupOf("H-Ui-ScopeRunInput")==2&&stack.groupOf("H-Ui-RunList-Row-0")==4,"panel membership");
        ''')

    def test_failed_copy_retains_original_group_and_can_retry(self):
        self.execute(r'''
        var stack=Setup();int original=Sequence("H-Panel-Text");stack.activate(0);
        failName="H-Front-1";That(!stack.apply(),"copy failure surfaced");
        That(Sequence("H-Panel-Text")==original,"original survives incomplete copy");
        That(!objects.Keys.Any(name=>name.StartsWith("H-Front-")),"temporary objects removed");
        failName="";That(stack.apply(),"retry succeeds");Ahead("H-Panel-Background","H-Ui-Conditions-Note");
        ''')


if __name__ == '__main__':
    unittest.main()

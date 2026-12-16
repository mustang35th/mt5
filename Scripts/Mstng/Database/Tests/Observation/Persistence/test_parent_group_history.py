"""Verify saved parent columns reach the MT5 panel without current-price backfill."""

import unittest
import sys
from pathlib import Path

TESTS_DIR = str(Path(__file__).resolve().parents[2])
if TESTS_DIR not in sys.path:
    sys.path.insert(0, TESTS_DIR)

from Common import test_m5_observation_history_reader as history
from Observation.Persistence.test_m5_observation_parent_wave_storage import definitions as parent_columns


class ParentGroupHistoryTests(unittest.TestCase):
    def test_query_reads_parent_snapshot_and_preserves_legacy_nulls(self):
        fixture = history.M5ObservationHistorySqlTests()
        fixture.setUp()
        self.addCleanup(fixture.doCleanups)
        history.add_observation(fixture.database)
        self.assertTrue(all(tuple(row[44:56]) == (None,) * 12 for row in fixture.rows()))
        for name, kind in parent_columns():
            fixture.database.execute(f"ALTER TABLE {history.FRAMES} ADD COLUMN {name} {kind}")
        self.assertTrue(all(tuple(row[44:56]) == (None,) * 12 for row in fixture.rows()))
        expected = ("AVAILABLE", 3, "3", 0, 0.0, "AVAILABLE", "FE", 0.0,
                    history.BASE_TIME - 3600, history.BASE_TIME - 300, 150.0, 150.0)
        columns = [name for name, _ in parent_columns()]
        fixture.database.execute(
            f"UPDATE {history.FRAMES} SET " + ",".join(name + "=?" for name in columns)
            + " WHERE time_frame=16385", expected)
        rows = fixture.rows()
        self.assertEqual(tuple(rows[4][44:56]), expected)
        self.assertTrue(all(tuple(row[44:56]) == (None,) * 12 for row in rows if row[7] != 16385))

    def test_reader_and_adapter_keep_parent_states_zero_and_direction(self):
        source = "using System;using System.Globalization;\n" + history.frame_fixture() + history.table_fixture()
        source += "public class SavedAdapter {\n" + history.saved_adapter_methods(("fillTableRow",)) + "}\n"
        source += r'''
public class ReaderFixture {
    const int DATABASE_FIELD_TYPE_NULL=0,DATABASE_FIELD_TYPE_INTEGER=1,DATABASE_FIELD_TYPE_FLOAT=2,DATABASE_FIELD_TYPE_TEXT=3;
    const int INT_MAX=int.MaxValue,INT_MIN=int.MinValue;
    object[] columns=new object[56];
    int checks;
    int DatabaseColumnType(int request,int column) {
        object value=columns[column];
        if(value==null) return DATABASE_FIELD_TYPE_NULL;
        if(value is long || value is int) return DATABASE_FIELD_TYPE_INTEGER;
        if(value is double) return DATABASE_FIELD_TYPE_FLOAT;
        return DATABASE_FIELD_TYPE_TEXT;
    }
    bool DatabaseColumnLong(int request,int column,ref long value) { value=Convert.ToInt64(columns[column]);return true; }
    bool DatabaseColumnDouble(int request,int column,ref double value) { value=Convert.ToDouble(columns[column]);return true; }
    bool DatabaseColumnText(int request,int column,ref string value) { value=(string)columns[column];return true; }
    bool MathIsValidNumber(double value) { return !Double.IsNaN(value) && !Double.IsInfinity(value); }
    void Check(bool value,string message) { checks++;if(!value) throw new Exception(message); }
    void Available() {
        columns=new object[56];
        object[] values={"AVAILABLE",3L,"3",0L,0.0,"AVAILABLE","FE",0.0,1000L,4600L,150.0,150.0};
        Array.Copy(values,0,columns,44,12);
    }
    public string Run() {
        M5ObservationHistoryFrame frame=new M5ObservationHistoryFrame();
        frame.hasData=true;frame.subWave="iii";frame.isBuy=1;
        ElliotTableRowData row=new ElliotTableRowData();
        Check(readParentWave(0,frame) && !frame.hasParentWave && frame.parentInfoStatus=="","old DB remains unrecorded");
        SavedAdapter.fillTableRow(frame,"H1",row);
        Check(ElliotTableFormatter.parentGroupText(row,0)=="未記録","legacy row displayed as unrecorded");
        Available();
        Check(readParentWave(0,frame) && frame.hasParentWave && frame.hasParentRatio,"saved parent available");
        SavedAdapter.fillTableRow(frame,"H1",row);
        Check(ElliotTableFormatter.parentGroupText(row,0)=="▼3","direction is saved parent, not BUY");
        Check(ElliotTableFormatter.parentGroupText(row,1)=="FE0.0%" && ElliotTableFormatter.parentGroupText(row,2)=="0.0p","valid zero survives reader and adapter");
        Check(row.parentStartTime==1000 && row.parentEndTime==4600 && row.parentStartRate==150,"saved boundaries reach panel");
        frame.clearParentWave();
        Check(frame.hasData && frame.subWave=="iii" && frame.isBuy==1,"parent reset preserves wave");
        Check(!frame.hasParentWave && !frame.hasParentRatio && frame.parentInfoStatus=="" && frame.parentWaveIndex==-1
            && frame.parentWaveLabel=="" && frame.parentIsUptrend==-1 && frame.parentPipsDiff==0 && frame.parentRatio==0
            && frame.parentStartTime==0 && frame.parentEndTime==0 && frame.parentStartRate==0 && frame.parentEndRate==0,
            "parent reset clears all saved fields");
        columns[49]="UNAVAILABLE";columns[51]=null;
        Check(readParentWave(0,frame) && frame.hasParentWave && !frame.hasParentRatio,"ratio missing retains parent span");
        columns[45]=1L;columns[46]="1";columns[49]="NOT_APPLICABLE";columns[50]=null;
        Check(readParentWave(0,frame),"parent one permits no ratio");
        SavedAdapter.fillTableRow(frame,"H1",row);
        Check(ElliotTableFormatter.parentGroupText(row,1)=="—","parent one ratio not applicable");
        columns[44]="UNAVAILABLE";
        Check(readParentWave(0,frame) && !frame.hasParentWave,"unavailable clears previous span");
        SavedAdapter.fillTableRow(frame,"H1",row);
        Check(ElliotTableFormatter.parentGroupText(row,0)=="取得不可","missing boundary distinct from old record");
        columns[44]="NOT_APPLICABLE";frame.subWave="";
        Check(readParentWave(0,frame),"no subwave accepted");
        SavedAdapter.fillTableRow(frame,"H1",row);
        Check(ElliotTableFormatter.parentGroupText(row,0)=="—","no subwave has no parent label");
        columns[44]=null;
        Check(readParentWave(0,frame) && !frame.hasParentWave && !frame.hasParentRatio && frame.parentStartTime==0,"later NULL cannot leak previous values");
        int[] invalidColumns={44,45,46,47,48,49,50,51,52,53,54,55};
        object[] invalidValues={"BAD",0L,"",2L,-1.0,"BAD","F",Double.NaN,0L,999L,0.0,"150"};
        for(int i=0;i<invalidColumns.Length;i++) {
            Available();columns[invalidColumns[i]]=invalidValues[i];
            Check(!readParentWave(0,frame),"invalid saved parent rejected: "+invalidColumns[i]);
        }
        string error="";
        Available();
        columns[9]="3";columns[10]=1L;columns[11]="iii";columns[13]=1L;columns[14]=1L;columns[15]=1L;columns[17]=4600L;
        object[] details=columns;
        Array.Resize(ref columns,25);
        frame.clear();
        Check(restoreFrame(0,frame,ref error,true) && frame.hasData && frame.subWave=="iii" && !frame.hasParentWave,
              "marker rows never read detail columns");
        columns=details;
        frame.clear();
        Check(restoreFrame(0,frame,ref error,false) && frame.hasData && frame.hasParentWave && frame.parentWaveIndex==3,
              "full rows restore parent wave");
        columns[44]="BAD";frame.clear();
        Check(!restoreFrame(0,frame,ref error,false) && !frame.hasData,"invalid parent does not commit frame");
        return "PASS "+checks+" saved parent assertions";
    }
'''
        source += history.reader_value_methods(("restoreFrame", "readParentWave", "readTextValue")) + "\n}"
        self.assertRegex(history.run_csharp(source, "(New-Object ReaderFixture).Run()\n"),
                         r"PASS \d+ saved parent assertions")


if __name__ == "__main__":
    unittest.main()

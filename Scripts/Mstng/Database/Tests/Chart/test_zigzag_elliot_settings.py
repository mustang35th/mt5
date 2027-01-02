"""Exercise normal-chart settings with production MQL method bodies."""
import re
import unittest
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Common.test_m5_observation_history_reader import ROOT, method, run_csharp


DIRECTORY = ROOT / 'Include/Mstng/Indicator/ZigZagElliot'


class SettingsTests(unittest.TestCase):
    def test_input_application_and_controller_release_order(self):
        indicator = (ROOT / 'Indicators/ZigZagElliot.mq5').read_text(encoding='utf-8-sig')
        init = method(indicator, 'OnInit')
        order = [init.index(token) for token in (
            'validateInputs(', 'applyInputSettings(config);', 'new ZigZagElliotController()',
            'gController.initialize(', 'if (initializeResult != INIT_SUCCEEDED)', 'releaseZigZagElliotController();')]
        self.assertEqual(order, sorted(order))
        settings = method(indicator, 'applyInputSettings')
        self.assertEqual(re.findall(r'apply(\w+)Settings\(fromConfig\);', settings),
                         ['Alert', 'Database', 'Observation', 'Entry', 'Strength', 'Display'])
        self.assertIn('releaseZigZagElliotController();', method(indicator, 'OnDeinit'))
        self.assertRegex(method(indicator, 'releaseZigZagElliotController'),
                         r'if \(gController != NULL\)\s*\{\s*delete gController;\s*gController = NULL;\s*\}')
        self.assertEqual(indicator.count('delete gController;'), 1)

    def test_default_groups_initialize_each_field_once(self):
        config = (DIRECTORY / 'ZigZagElliotConfig.mqh').read_text(encoding='utf-8-sig')
        groups = re.findall(r'this\.(initialize\w+Defaults)\(\);', method(config, 'ZigZagElliotConfig'))
        self.assertEqual(groups, ['initialize' + group + 'Defaults' for group in
                                  ('Alert', 'Database', 'Observation', 'Entry', 'Strength', 'Display')])
        defaults = ''.join(method(config, name) for name in groups)
        self.assertEqual(defaults.count('this.applyH1EntryPolicy();'), 1)
        self.assertEqual(defaults.count('ElliotStrengthDatabaseSettings::applyIndicator(this, CURRENCY_STRENGTH_RANK_DATABASE_PROFILE_LIVE_THEN_TESTER);'), 1)
        shared = (DIRECTORY / 'Strength/ElliotStrengthDatabaseSettings.mqh').read_text(encoding='utf-8-sig')
        defaults += method(shared, 'apply').replace('fromTarget.', 'this.')
        fields = re.findall(r'^    \w+ (\w+);', config, re.M)
        assignments = re.findall(r'this\.(\w+)\s*=', defaults + method(config, 'applyH1EntryPolicy'))
        self.assertCountEqual(fields, assignments)
        for assignment in ('h1RangeWarningEnabled = false', 'm5CurrencyStrengthMinimumRankDifference = 4',
                           'm15H4MaxFibonacciExpansionPercent = 161.8', 'm15D1ToM15EntryPolicyEnabled = false',
                           'entryVerticalLineEnabled = false'):
            self.assertIn('this.' + assignment + ';', defaults)

    def test_chart_input_groups_and_argument_order(self):
        indicator = (ROOT / 'Indicators/ZigZagElliot.mq5').read_text(encoding='utf-8-sig')
        groups = re.split(r'^input group "([^"]+)"', indicator, flags=re.M)[1:]
        self.assertEqual(groups[::2], ['01. 保存波動・表示位置', '02. 保存アラートの表示', '03. DB保存・参照', '04. バックテスト'])
        keys = [re.findall(r'input\(name="[^"]+"\)\s*\w+\s+(\w+)', group) for group in groups[1::2]]
        self.assertEqual(keys, [
            ['savedWaveMode', 'm5ObservationDisplayRunId', 'currencyStrengthRankPanelXDistance'],
            ['savedAlertMode', 'databaseAlertDisplayRunId', 'databaseAlertDisplayStartDate',
             'databaseAlertDisplayEndDate'],
            ['mtf3In3AlertDatabaseEnabled', 'testerDatabaseTarget', 'currencyStrengthDatabaseProfile'],
            ['mtf3In3AlertTesterSaveStartTime', 'correctionHistoryEnabled'],
        ])
        self.assertNotIn('infoWidth', indicator)
        self.assertRegex(indicator, r'CurrencyStrengthRankDatabaseProfile currencyStrengthDatabaseProfile\s*='
                                    r'\s*CURRENCY_STRENGTH_RANK_DATABASE_PROFILE_LIVE_THEN_TESTER;')

    def test_writers_and_strength_readers_do_not_accept_arbitrary_db_names(self):
        programs = [ROOT / f'Indicators/{name}.mq5' for name in (
            'CurrencyStrengthElliot', 'CurrencyStrengthRankHistory', 'CurrencyStrengthAllRankHistory',
            'CurrencyStrengthRankDeltaHistory', 'ZigZagElliot', 'ZigZagElliotList', 'ZigZagElliotMonitor',
            'ZigZagElliotH1ObservationAll', 'ZigZagElliotM5ObservationAll', 'ZigZagElliotCorrectionHistory')]
        programs += [ROOT / f'Experts/{name}.mq5' for name in ('ZigZagElliotEa', 'MstngEa', 'MstngM5Ea')]
        for path in programs:
            with self.subTest(program=path.stem):
                source = path.read_text(encoding='utf-8-sig')
                self.assertNotRegex(source, r'(?im)^input(?:\(name="[^"]+"\))?\s+string\s+\w*databasefilename\b')
                if path.parent.name == 'Experts':
                    self.assertIn('DatabaseFileName = CURRENCY_STRENGTH_DATABASE_FILE;', source)
                if path.stem == 'CurrencyStrengthElliot':
                    self.assertIn('strengthTesterTarget = STRENGTH_DB_VERIFICATION;', source)
                if path.stem in ('ZigZagElliot', 'ZigZagElliotList', 'ZigZagElliotH1ObservationAll',
                                  'ZigZagElliotM5ObservationAll'):
                    self.assertIn('testerDatabaseTarget = TESTER_DB_VERIFICATION;', source)
                    self.assertIn('DatabaseDestination::prepareWriter(testerDatabaseTarget,', source)

    def test_alert_history_legacy_override_only_applies_to_standard_reads(self):
        source = (ROOT / 'Indicators/ZigZagElliotAlertHistory.mq5').read_text(encoding='utf-8-sig')
        init = method(source, 'OnInit')
        self.assertIn('legacy = alertDatabaseTarget == TESTER_DB_STANDARD', init)
        self.assertIn('alertDatabaseFileName != "" && alertDatabaseFileName != ZZE_DATABASE_ALERT', init)
        self.assertIn('if (legacy) {', init)
        self.assertIn('alertDatabaseTarget == TESTER_DB_STANDARD && !legacy', init)
        self.assertNotIn('prepareWriter', init)

    def test_smoke_scripts_only_use_dedicated_files(self):
        scripts = ROOT / 'Scripts/Mstng'
        for relative in ('Database/DatabaseSmokeTest', 'Database/Alert/ZigZagElliotAlertDatabaseSmokeTest',
                         'Database/Observation/ZigZagElliotH1ObservationDatabaseSmokeTest',
                         'Database/Strength/CurrencyStrengthDatabaseSmokeTest',
                         'Database/Strength/CurrencyStrengthYearlyDatabaseSmokeTest',
                         'Strength/CurrencyStrengthCalculationSmokeTest'):
            path = scripts / (relative + '.mq5')
            source = path.read_text(encoding='utf-8-sig')
            self.assertRegex(source, r'const string databaseFileName =\s*MSTNG_SMOKE_FOLDER "mstng-[\w-]+-smoke-test\.sqlite";')
            if path.stem == 'CurrencyStrengthYearlyDatabaseSmokeTest':
                init = method(source, 'OnStart')
                check = init[:init.index('deleteTestDatabase(')]
                for year in (2025, 2026, 2027):
                    self.assertIn(f'year{year}FileName !=', check)
                self.assertNotIn('databaseFileName ==', check)

    def test_normal_databases_use_common_folder(self):
        indicator = (ROOT / 'Indicators/ZigZagElliot.mq5').read_text(encoding='utf-8-sig')
        inputs = re.findall(r'input\s*\([^)]*\)\s*\w+\s+(\w+)', indicator)
        self.assertIn('const bool databaseUseCommonFolder = true;', indicator.splitlines())
        for name in ('mtf3In3AlertDatabaseUseCommonFolder', 'currencyStrengthDatabaseUseCommonFolder',
                     'm5ObservationDisplayUseCommonFolder'):
            self.assertNotIn(name, inputs)
        self.assertIn('fromConfig.mtf3In3AlertDatabaseUseCommonFolder = databaseUseCommonFolder;',
                      method(indicator, 'applyDatabaseSettings'))
        self.assertIn('fromConfig.m5ObservationDisplayUseCommonFolder = databaseUseCommonFolder;',
                      method(indicator, 'applyObservationSettings'))
        self.assertIn('ElliotStrengthDatabaseSettings::applyIndicator(fromConfig, currencyStrengthDatabaseProfile);',
                      method(indicator, 'applyStrengthSettings'))

    def test_live_database_year_settings_are_shared(self):
        indicator = (ROOT / 'Indicators/ZigZagElliot.mq5').read_text(encoding='utf-8-sig')
        inputs = dict(re.findall(r'input\(name="[^"]+"\)\s*\w+\s+(\w+)\s*=\s*([^;]+);', indicator))
        self.assertNotIn('liveDatabaseYearly', inputs)
        self.assertNotIn('liveDatabaseFirstYear', inputs)
        defaults = (ROOT / 'Include/Mstng/Database/ZigZagElliotDatabaseDefaults.mqh').read_text(encoding='utf-8-sig')
        self.assertIn('#define ZZE_DATABASE_YEARLY true', defaults.splitlines())
        self.assertIn('#define ZZE_DATABASE_FIRST_YEAR MSTNG_DATABASE_FIRST_FOLDER_YEAR', defaults.splitlines())
        self.assertIn('const bool liveDatabaseYearly = ZZE_DATABASE_YEARLY;', indicator)
        self.assertIn('const int liveDatabaseFirstYear = ZZE_DATABASE_FIRST_YEAR;', indicator)
        self.assertNotIn('mtf3In3AlertDatabaseFileName', inputs)
        self.assertEqual(inputs['testerDatabaseTarget'], 'TESTER_DB_VERIFICATION')
        self.assertIn('ZZE_DATABASE_ALERT, testerDatabaseTarget, Util::isStrategyTester()',
                      method(indicator, 'applyDatabaseSettings'))
        self.assertNotIn('correctionHistoryDatabaseFileName', inputs)
        self.assertIn('const string correctionHistoryDatabaseFileName = ZZE_DATABASE_CORRECTION_TEST;', indicator)
        self.assertIn('correctionHistoryDatabaseFileName, testerDatabaseTarget, testerData',
                      method(indicator, 'applyObservationSettings'))
        for key in ('alertYearly', 'alertFirstYear', 'm5ObservationYearly', 'm5ObservationFirstYear',
                    'm5ObservationReadLegacy', 'm5ObservationDisplayFileName', 'm5ObservationCorrectionLiveFileName',
                    'currencyStrengthDatabaseFileName', 'currencyStrengthDatabaseSplitByYear'):
            self.assertNotIn(key, inputs)
        init = method(indicator, 'OnInit')
        self.assertIn('useAlertYears = liveDatabaseYearly && !Util::isStrategyTester()', init)
        self.assertIn('DatabaseYear::configure(useAlertYears, liveDatabaseFirstYear, config.alertFirstYear)', init)
        observation = method(indicator, 'applyObservationSettings')
        self.assertIn('fromConfig.m5ObservationYearly = liveDatabaseYearly;', observation)
        self.assertIn('fromConfig.m5ObservationFirstYear = liveDatabaseFirstYear;', observation)
        self.assertIn('const bool m5ObservationReadLegacy = true;', indicator)
        self.assertIn('fromConfig.m5ObservationReadLegacy = m5ObservationReadLegacy;', observation)

    def test_fixed_database_paths_match_writers(self):
        indicator = (ROOT / 'Indicators/ZigZagElliot.mq5').read_text(encoding='utf-8-sig')
        writer = (ROOT / 'Indicators/ZigZagElliotM5ObservationAll.mq5').read_text(encoding='utf-8-sig')
        observation = method(indicator, 'applyObservationSettings')
        self.assertIn('ZZE_DATABASE_M5_OBSERVATION, testerDatabaseTarget, testerData', observation)
        self.assertIn('ZZE_DATABASE_M5_OBSERVATION, testerDatabaseTarget, tester', writer)
        self.assertIn('fromConfig.m5ObservationCorrectionLiveFileName = ZZE_DATABASE_CORRECTION_LIVE;', observation)
        self.assertIn('const string observationCorrectionLiveDatabaseFileName = ZZE_DATABASE_CORRECTION_LIVE;', writer)
        defaults = (ROOT / 'Include/Mstng/Database/CurrencyStrengthDatabaseDefaults.mqh').read_text(encoding='utf-8-sig')
        self.assertIn('#define CURRENCY_STRENGTH_DATABASE_FILE "mstng-currency-strength.sqlite"', defaults)
        self.assertIn('#define CURRENCY_STRENGTH_DATABASE_SPLIT_BY_YEAR true', defaults)
        shared = (DIRECTORY / 'Strength/ElliotStrengthDatabaseSettings.mqh').read_text(encoding='utf-8-sig')
        self.assertIn('apply(fromTarget, CURRENCY_STRENGTH_DATABASE_FILE, CURRENCY_STRENGTH_DATABASE_SPLIT_BY_YEAR, '
                      'ZZE_STRENGTH_USE_COMMON, fromProfile, ZZE_STRENGTH_VOTE_MODE);',
                      ' '.join(method(shared, 'applyIndicator').split()))
        for program in ('CurrencyStrengthElliot', 'CurrencyStrengthRankHistory', 'CurrencyStrengthRankDeltaHistory',
                        'CurrencyStrengthAllRankHistory'):
            with self.subTest(program=program):
                source = (ROOT / f'Indicators/{program}.mq5').read_text(encoding='utf-8-sig')
                if program == 'CurrencyStrengthElliot':
                    self.assertIn('DatabaseDestination::strength(strengthTesterTarget, Util::isStrategyTester())', source)
                else:
                    self.assertIn('= CURRENCY_STRENGTH_DATABASE_FILE;', source)
                flag = 'databaseSplitByYear'
                self.assertIn(f'const bool {flag} = CURRENCY_STRENGTH_DATABASE_SPLIT_BY_YEAR;', source)
                self.assertNotRegex(source, r'(?m)^input.*SplitByYear\b')
                self.assertIn(flag, method(source, 'OnInit'))
        self.assertIn('ElliotStrengthDatabaseSettings::applyIndicator(fromConfig, currencyStrengthDatabaseProfile);',
                      method(indicator, 'applyStrengthSettings'))

    def test_normal_strength_filters_vote_mail_and_refresh_are_fixed(self):
        indicator = (ROOT / 'Indicators/ZigZagElliot.mq5').read_text(encoding='utf-8-sig')
        inputs = re.findall(r'input\s*\([^)]*\)\s*\w+\s+(\w+)', indicator)
        self.assertNotIn('currencyStrengthEntryFilterEnabled', inputs)
        self.assertNotIn('currencyStrengthRefreshSeconds', inputs)
        entry = method(indicator, 'applyEntrySettings')
        self.assertIn('ZigZagElliotTimeFramePolicy::applyIndicator(fromConfig, _Period);', entry)
        self.assertIn('const bool currencyStrengthGapMailEnabled = true;', indicator)
        self.assertIn('fromConfig.currencyStrengthGapMailEnabled = currencyStrengthGapMailEnabled;', entry)
        policy = (DIRECTORY / 'Alert/Policy/ZigZagElliotTimeFramePolicy.mqh').read_text(encoding='utf-8-sig')
        common = ' '.join(method(policy, 'applyIndicator').split())
        self.assertIn('applyEntryInputs(fromConfig, fromTimeFrame, true, true, fromTimeFrame == PERIOD_H1);', common)
        self.assertIn('apply(fromConfig, fromTimeFrame, ZZE_DEFAULT_M1_STRENGTH_FILTER, '
                      'ZZE_DEFAULT_M5_STRENGTH_FILTER, true, ZZE_DEFAULT_M5_MIN_RANK_DIFFERENCE);', common)
        for key in ('currencyStrengthEnabled', 'currencyStrengthGapMailEnabled',
                    'h1CurrencyStrengthEntryFilterEnabled', 'm15CurrencyStrengthEntryFilterEnabled',
                    'm5CurrencyStrengthEntryFilterEnabled', 'm1CurrencyStrengthEntryFilterEnabled'):
            self.assertNotIn(key, inputs)
        strength = method(indicator, 'applyStrengthSettings')
        shared = (DIRECTORY / 'Strength/ElliotStrengthDatabaseSettings.mqh').read_text(encoding='utf-8-sig')
        self.assertIn('const bool ZZE_STRENGTH_USE_COMMON = true;', shared)
        self.assertIn('ZZE_STRENGTH_VOTE_MODE = CURRENCY_STRENGTH_VOTE_WEIGHT_WEIGHTED;', shared)
        monitor = (ROOT / 'Indicators/ZigZagElliotMonitor.mq5').read_text(encoding='utf-8-sig')
        for program in (indicator, monitor):
            self.assertNotRegex(program, r'input\s*\([^)]*\)\s*\w+\s+currencyStrength(?:VoteWeightMode|DatabaseUseCommonFolder)')
            self.assertNotRegex(program, r'(?m)^input.*SplitByYear\b')
        self.assertIn('ElliotStrengthDatabaseSettings::applyIndicator(config.entryConfig, currencyStrengthDatabaseProfile);',
                      method(monitor, 'OnInit'))
        config = (DIRECTORY / 'ZigZagElliotConfig.mqh').read_text(encoding='utf-8-sig')
        self.assertIn('const int ZZE_STRENGTH_REFRESH_SECONDS = 15;', shared)
        self.assertIn('this.currencyStrengthRefreshSeconds = ZZE_STRENGTH_REFRESH_SECONDS;',
                      method(config, 'initializeStrengthDefaults'))
        loader = (ROOT / 'Include/MstngEaCommon/Strategy/EaCurrencyStrengthLoader.mqh').read_text(encoding='utf-8-sig')
        self.assertIn('settings.initializeWithInterval(fromConfig, ZZE_STRENGTH_REFRESH_SECONDS);', loader)
        self.assertIn('currencyStrengthDatabaseProfile', inputs)
        self.assertNotIn('currencyStrengthRankVisible', inputs)
        self.assertIn('const bool currencyStrengthRankVisible = true;', indicator)
        self.assertIn('fromConfig.currencyStrengthRankVisible = currencyStrengthRankVisible;', strength)

    def test_normal_validation_outputs_are_fixed_off(self):
        indicator = (ROOT / 'Indicators/ZigZagElliot.mq5').read_text(encoding='utf-8-sig')
        settings = method(indicator, 'applyAlertSettings')
        for key in ('mailValidationFileEnabled', 'decisionLogEnabled'):
            self.assertIn(f'const bool {key} = false;', indicator.splitlines())
            self.assertIn(f'fromConfig.{key} = {key};', settings)

    def test_csv_output_is_fixed_off_and_disabled_tester_never_opens_file(self):
        indicator = (ROOT / 'Indicators/ZigZagElliot.mq5').read_text(encoding='utf-8-sig')
        config = (DIRECTORY / 'ZigZagElliotConfig.mqh').read_text(encoding='utf-8-sig')
        analysis = (DIRECTORY / 'Analysis/ElliotAnalysisController.mqh').read_text(encoding='utf-8-sig')
        for key in ('mtf3In3AlertCsvEnabled', 'testerAnalysisCsvEnabled'):
            self.assertIn(f'const bool {key} = false;', indicator.splitlines())
            self.assertIn(f'this.{key} = false;', config)
            self.assertIn(f'fromConfig.{key} = {key};', method(indicator, 'applyAlertSettings'))
        self.assertIn('this.testerAnalysisCsvEnabled = fromConfig.testerAnalysisCsvEnabled;',
                      method(analysis, 'initialize'))
        output = (DIRECTORY / 'Analysis/ElliotAnalysisCsvOutput.mqh').read_text(encoding='utf-8-sig')
        self.assertIn('this.csvOutput.initializeOutput(this.marketContext, this.timerMode, this.testerAnalysisCsvEnabled,',
                      method(analysis, 'initializeOutput'))
        self.assertIn('this.csvOutput.writeCsv(this.results.getElliotAll(),', method(analysis, 'writeCsv'))
        fixture = r'''
using System;
public class Fixture {
 const int PERIOD_D1=16408,PERIOD_W1=32769,PERIOD_MN1=49153,CSV_FILE_WRITE_MODE_OVERWRITE=1;
 bool fileInitialized,failOpen,failWrite;
 int timeFrame,logStartTimeFrame,opens,closes,writes,errors;
 Fixture elliotAllFile {get{return this;}}
 bool isAnalysisSucceeded;
 void error(string name,string message){errors++;}
 void setupMultiTimeFrameSameFolder(string path,Fixture context,int start,bool common,string separator,bool header,bool shared,int mode){
  if(path!="Logs\\ElliotAllStochasticMainOrderTrade" || !common || separator!="," || !header || !shared || mode!=1)
   throw new Exception("CSV settings");
 }
 bool initializeMultiTimeFrame(int start,int frame){opens++;return !failOpen;}
 string getCsv(bool full,int start){return full && start==logStartTimeFrame?"row":"";}
 bool writeCsvTextValue(string row,int start,int frame){
  if(row!="row" || start!=logStartTimeFrame || frame!=timeFrame)throw new Exception("CSV row");
  writes++;return !failWrite;
 }
 void closeFile(){closes++;}
'''
        for name, signature in (
            ('initializeOutput', 'bool initializeOutput(Fixture fromMarketContext,bool fromTimerMode,bool fromEnabled,Fixture fromLogger)'),
            ('openFile', 'bool openFile(Fixture fromMarketContext,Fixture fromLogger)'),
            ('writeCsv', 'bool writeCsv(Fixture fromAnalysis,int fromTimeFrame,Fixture fromLogger)'),
            ('close', 'void close()'),
        ):
            body = method(output, name).replace('NULL', 'null').replace('__FUNCTION__', '"' + name + '"')
            body = body.replace('this.elliotAllFile.close()', 'this.elliotAllFile.closeFile()')
            fixture += signature + '{' + body + '}\n'
        fixture += r'''
 static void Check(bool ok,string why){if(!ok)throw new Exception(why);}
 public static string Run(){
  foreach(bool live in new[]{false,true}){
   foreach(bool enabled in new[]{false,true}){
    var test=new Fixture();
    Check(test.initializeOutput(test,live,enabled,test) && test.initializeOutput(test,live,enabled,test),"initialize");
    Check(test.opens==(!live && enabled ? 1 : 0),"open count");
    if(test.opens==0)Check(test.writeCsv(null,1,test) && test.writes==0,"disabled output");
   }
  }
  var csv=new Fixture();
  foreach(int frame in new[]{PERIOD_W1,PERIOD_MN1,5}){
   csv.timeFrame=frame;
   Check(csv.initializeOutput(csv,false,true,csv) && csv.logStartTimeFrame==(frame==5?PERIOD_D1:PERIOD_MN1),"timeframe");
   csv.isAnalysisSucceeded=false;
   Check(!csv.writeCsv(null,frame,csv) && !csv.writeCsv(csv,frame,csv),"incomplete analysis");
   csv.isAnalysisSucceeded=true;
   Check(csv.writeCsv(csv,frame,csv),"write");
   csv.close();csv.close();
  }
  Check(csv.writes==3 && csv.closes==3,"one row and close per run");
  csv.failOpen=true;
  Check(!csv.initializeOutput(csv,false,true,csv) && csv.closes==4 && csv.errors==1,"open failure");
  csv.failOpen=false;csv.failWrite=true;
  Check(csv.initializeOutput(csv,false,true,csv) && !csv.writeCsv(csv,5,csv),"write failure");
  Check(csv.writeCsv(csv,5,csv) && csv.writes==4 && csv.closes==5 && csv.errors==2,"failed output stays closed");
  return "PASS";
 }
}'''
        self.assertIn('PASS', run_csharp(fixture, '[Fixture]::Run()'))

    def test_combined_display_modes_preserve_defaults_and_sources(self):
        indicator = (ROOT / 'Indicators/ZigZagElliot.mq5').read_text(encoding='utf-8-sig')
        source = (DIRECTORY / 'Chart/ZigZagElliotDisplaySource.mqh').read_text(encoding='utf-8-sig')
        inputs = dict(re.findall(r'input\([^)]*\)\s*\w+\s+(\w+)\s*=\s*(\w+);', indicator))
        for key in ('parentInfoMode', 'entryVerticalLineEnabled', 'elliotHigherTimeFrameDisplayCount'):
            self.assertNotIn(key, inputs)
        self.assertIn('const bool entryVerticalLineEnabled = true;', indicator)
        self.assertRegex(indicator, r'const ElliotHigherTimeFrameDisplayCount elliotHigherTimeFrameDisplayCount\s*='
                                    r'\s*ELLIOT_HIGHER_TIME_FRAME_DISPLAY_THREE;')
        display = method(indicator, 'applyDisplaySettings')
        self.assertIn('fromConfig.elliotHigherTimeFrameDisplayCount = elliotHigherTimeFrameDisplayCount;', display)
        self.assertIn('fromConfig.entryVerticalLineEnabled = entryVerticalLineEnabled;', display)
        self.assertEqual(inputs['savedAlertMode'], 'ZZE_SAVED_ALERT_HIDDEN')
        self.assertEqual(inputs['savedWaveMode'], 'ZZE_SAVED_WAVE_AUTO')
        for old in ('elliotParentInfoVisible', 'elliotParentDisplayRange', 'databaseAlertDisplayEnabled',
                    'databaseAlertDisplayRunScope', 'm5ObservationDisplayEnabled', 'm5ObservationDisplayTesterData'):
            self.assertNotIn(old, inputs)

        modes = re.findall(r'\b(ZZE_(?:SAVED_ALERT|SAVED_WAVE)_\w+)\s*=\s*(\d+)', indicator)
        constants = ''.join('const int ' + name + '=' + value + ';\n' for name, value in modes)
        # Only exercise the mapping from each combined input to the existing configuration fields.
        def mapping(name, start, end):
            body = method(indicator, name)
            return body[body.index('fromConfig.' + start):body.index(end)]

        fixture = r'''
using System;
public class Fixture {
 const int DATABASE_ALERT_RUN_SELECTED=0,DATABASE_ALERT_RUN_ALL=1;
 const int ELLIOT_PARENT_VISIBLE_RANGE=2;
''' + constants + r'''
 public bool elliotParentInfoVisible,databaseAlertDisplayEnabled,m5ObservationDisplayEnabled,m5ObservationDisplayTesterData;
 public int elliotParentDisplayRange,databaseAlertDisplayRunScope;
 static string Mode(bool fromUseTesterData,bool tester){
''' + method(source, 'resolveMode').replace('Util::isStrategyTester()', 'tester') + r'''
 }
 public static string Run(){
  var fromConfig=new Fixture();
  for(int savedAlertMode=0;savedAlertMode<3;savedAlertMode++)
  for(int savedWaveMode=0;savedWaveMode<3;savedWaveMode++){
''' + mapping('applyDisplaySettings', 'elliotParentInfoVisible', 'fromConfig.elliotHigherTimeFrameDisplayCount') + r'''
''' + mapping('applyDatabaseSettings', 'databaseAlertDisplayEnabled', 'fromConfig.databaseAlertDisplayRunId') + r'''
''' + mapping('applyObservationSettings', 'm5ObservationDisplayEnabled', 'bool testerData') + r'''
   if(!fromConfig.elliotParentInfoVisible ||
      fromConfig.elliotParentDisplayRange!=ELLIOT_PARENT_VISIBLE_RANGE)throw new Exception("parent");
   if(fromConfig.databaseAlertDisplayEnabled!=(savedAlertMode!=0) ||
      fromConfig.databaseAlertDisplayRunScope!=(savedAlertMode==2?1:0))throw new Exception("alert");
   if(fromConfig.m5ObservationDisplayEnabled!=(savedWaveMode!=0) ||
      Mode(fromConfig.m5ObservationDisplayTesterData,false)!=(savedWaveMode==2?"TESTER":"LIVE") ||
      Mode(fromConfig.m5ObservationDisplayTesterData,true)!="TESTER")throw new Exception("observation");
  }
  return "PASS";
 }
}'''
        self.assertIn('PASS', run_csharp(fixture, '[Fixture]::Run()'))

    def test_saved_display_time_frames(self):
        observations = (DIRECTORY / 'Observation/Display/M5ObservationDisplayController.mqh').read_text(encoding='utf-8-sig')
        validate = method(observations, 'validateSettings').replace('ZigZagElliotConfig::supportsM5ObservationDisplay', 'observations')
        config = (DIRECTORY / 'ZigZagElliotConfig.mqh').read_text(encoding='utf-8-sig')
        fixture = r'''
public class Fixture {
 const int PERIOD_M1=1,PERIOD_M5=5,PERIOD_M15=15,PERIOD_H1=16385,PERIOD_H4=16388,PERIOD_D1=16408;
 static bool alerts(int fromTimeFrame){
''' + method(config, 'supportsDatabaseAlertDisplay') + r'''
 }
 static bool observations(int fromTimeFrame){
''' + method(config, 'supportsM5ObservationDisplay') + r'''
 }
 class Settings {public string m5ObservationDisplayFileName;public long m5ObservationDisplayRunId;
 public bool m5ObservationYearly=true,m5ObservationDisplayTesterData=false;public int m5ObservationFirstYear=2027;}
 class Util { public static bool isStrategyTester(){return false;} }
 class DatabaseYear { public static bool validStart(int year){return year>=1970 && year<=3000;} }
 static bool valid(int fromTimeFrame,Settings fromConfig){
''' + validate.replace('::', '.') + r'''
 }
 public static string Run(){
  foreach(int frame in new[]{0,1,2,5,15,30,16385,16388,16408,32769,49153}){
   bool common = frame==1 || frame==5 || frame==15 || frame==16385;
   bool saved = common || frame==16388 || frame==16408;
   foreach(string file in new[]{"","db"})foreach(long id in new long[]{-1,0,1}){
    var input=new Settings{m5ObservationDisplayFileName=file,m5ObservationDisplayRunId=id};
    if(valid(frame,input)!=(saved && file!="" && id>=0))throw new System.Exception("invalid observation gate");
   }
   if(alerts(frame)!=common || observations(frame)!=saved)
    throw new System.Exception("frame " + frame);
  }
  return "PASS";
 }
}'''
        self.assertIn('PASS', run_csharp(fixture, '[Fixture]::Run()'))

    def test_alert_search_keeps_run_and_entry_overrides_local(self):
        source = (DIRECTORY / 'AlertHistory/DatabaseAlertDisplayController.mqh').read_text(encoding='utf-8-sig')
        initialize = method(source, 'initialize')
        self.assertIn('this.search.configureSearch(this.marketContext.timeFrame, fromConfig, error)', initialize)
        loader = (DIRECTORY / 'AlertHistory/DatabaseAlertMarkerLoader.mqh').read_text(encoding='utf-8-sig')
        configure = method(loader, 'configureSearch').replace('::', '.').replace('this.startTime, this.endTime, fromError',
                                                                               'ref this.startTime, ref this.endTime, ref fromError')
        fixture = r'''
public class Fixture {
 const int PERIOD_M1=1,DATABASE_ALERT_RUN_ALL=1,DATABASE_ALERT_RUN_SELECTED=0;
 class Config {
  public string mtf3In3AlertDatabaseFileName="db";
  public bool mtf3In3AlertDatabaseUseCommonFolder,databaseAlertDisplayEntryOnly;
  public long databaseAlertDisplayRunId=42,databaseAlertDisplayStartDate=100,databaseAlertDisplayEndDate=200;
  public int databaseAlertDisplayRunScope;
 }
 class Search {
  public string databaseFileName;
  public bool useCommonFolder,entryOnly;
  public long startDate,endDate,runId;
  public bool getPeriod(ref long start,ref long end,ref string error){
   if(startDate>endDate){error="period";return false;}
   start=startDate;end=endDate+1;return true;
  }
 }
 class ZigZagElliotConfig {public static bool supportsDatabaseAlertDisplay(int frame){return frame!=0;}}
 class ZigZagElliotDisplaySource {public static string resolveMode(bool requested){return requested?"TESTER":"LIVE";}}
 class Filters {
  public Search config=new Search();
  public bool allRuns;
  public long startTime,endTime;
  public string sourceMode;
  public bool configureSearch(int fromTimeFrame,Config fromConfig,ref string fromError){
''' + configure + r'''
  }
 }
 public string Run(){
  var input=new Config();
  var search=new Filters();
  string error="";
  foreach(int frame in new[]{1,5,15,16385}){
   for(int mask=0;mask<8;mask++){
    input.databaseAlertDisplayRunScope=mask&1;
    input.databaseAlertDisplayEntryOnly=(mask&2)!=0;
    input.mtf3In3AlertDatabaseUseCommonFolder=(mask&4)!=0;
    if(!search.configureSearch(frame,input,ref error) || search.startTime!=100 || search.endTime!=201
       || search.sourceMode!="LIVE")throw new System.Exception("filters");
    var config=search.config;
    bool allRuns=search.allRuns;
    if(allRuns!=((mask&1)!=0) || (allRuns && config.runId!=0) || (!allRuns && config.runId!=42)
       || config.entryOnly!=(frame==1 || (mask&2)!=0) || input.databaseAlertDisplayEntryOnly!=((mask&2)!=0)
       || input.databaseAlertDisplayRunId!=42 || config.startDate!=100 || config.endDate!=200
       || config.databaseFileName!="db" || config.useCommonFolder!=((mask&4)!=0))
     throw new System.Exception("search "+frame+" "+mask);
   }
  }
  if(search.configureSearch(0,input,ref error) || error=="")throw new System.Exception("frame");
  input.databaseAlertDisplayRunScope=2;
  if(search.configureSearch(5,input,ref error))throw new System.Exception("scope");
  input.databaseAlertDisplayRunScope=0;
  input.databaseAlertDisplayStartDate=300;
  if(search.configureSearch(5,input,ref error) || error!="period")throw new System.Exception("period");
  return "PASS";
 }
}'''
        self.assertIn('PASS', run_csharp(fixture, '(New-Object Fixture).Run()'))

    def test_input_modes_and_database_gates(self):
        source = (DIRECTORY / 'ZigZagElliotConfigValidator.mqh').read_text(encoding='utf-8-sig')
        fixture = r'''
using System;
public class Config {
 public int savedPanelAutoReturnSeconds,h1W1ConfirmationMode,h1DirectionAlignmentMode,h1Ema200ConfirmationMode;
 public int elliotParentDisplayRange,elliotHigherTimeFrameDisplayCount,currencyStrengthVoteWeightMode;
 public bool currencyStrengthEnabled,mtf3In3AlertDatabaseEnabled,mtf3In3AlertDatabaseUseCommonFolder;
 public string mtf3In3AlertDatabaseFileName="db";public long mtf3In3AlertTesterSaveStartTime;
}
public class Fixture {
 const int PERIOD_M1=1,PERIOD_M15=15,H1_RANGE_WARNING_FIXED_JPY=0,H1_RANGE_WARNING_P90=3;
 const int M1_CURRENCY_STRENGTH_GAP_OFF=0,M1_CURRENCY_STRENGTH_GAP_BOTH=2;
 const double EMPTY_VALUE=double.MaxValue;
 static bool MathIsValidNumber(double value){return !double.IsNaN(value) && !double.IsInfinity(value);}
 static double NormalizeDouble(double value,int digits){return Math.Round(value,digits);}
 static bool isH1W1ConfirmationModeValid(int mode){return mode==0;}
 static bool isH1DirectionAlignmentModeValid(int mode){return mode==0;}
 static bool isH1Ema200ConfirmationModeValid(int mode){return mode==0;}
 static bool isElliotParentDisplayRangeValid(int mode){return mode==0;}
 static bool isElliotHigherTimeFrameDisplayCountValid(int mode){return mode==0;}
 static class CurrencyStrengthCalculationProfile {public static bool isVoteWeightModeValid(int mode){return mode==0;}}
 static string Input(int fromTimeFrame,int fromWarningMode,double fromJpyPips,int fromGapMode,double fromH1MaxFe){
''' + method(source, 'validateInputs') + r'''
 }
 static string validatePanelSettings(Config fromConfig){
''' + method(source, 'validatePanelSettings').replace('::', '.') + r'''
 }
 static string validateH1Settings(Config fromConfig){
''' + method(source, 'validateH1Settings').replace('::', '.') + r'''
 }
 static string validateWaveDisplaySettings(Config fromConfig){
''' + method(source, 'validateWaveDisplaySettings').replace('::', '.') + r'''
 }
 static string validateStrengthSettings(Config fromConfig){
''' + method(source, 'validateStrengthSettings').replace('::', '.') + r'''
 }
 static string validateDatabaseSettings(Config fromConfig,bool fromTester,bool fromOptimization){
''' + method(source, 'validateDatabaseSettings').replace('::', '.') + r'''
 }
 static string Settings(Config fromConfig,bool fromTester,bool fromOptimization){
''' + method(source, 'validateSettings').replace('::', '.') + r'''
 }
 static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
 public static string Run(){
  foreach(double bad in new[]{-1.0,double.NaN,double.PositiveInfinity,EMPTY_VALUE}){
   Check(Input(1,0,bad,0,0)!="" && Input(1,1,bad,0,bad)=="","fixed mode only");
   Check(Input(15,0,1,0,bad)!="","invalid FE");
  }
  Check(Input(1,0,0,0,0)!="" && Input(1,4,1,0,0)!="","warning limits");
  Check(Input(1,0,1,3,0)!="" && Input(5,0,1,3,0)=="","M1 gap mode");
  Check(Input(15,0,1,0,0)=="" && Input(15,0,1,0,0.01)!="" && Input(15,0,1,0,0.1)=="","FE precision");
  var c=new Config();c.mtf3In3AlertTesterSaveStartTime=-1;
  Check(Settings(c,true,false)=="","disabled database");
  c.mtf3In3AlertDatabaseEnabled=true;
  Check(Settings(c,false,false)=="" && Settings(c,true,true)!="","tester start");
  c.mtf3In3AlertTesterSaveStartTime=0;
  Check(Settings(c,true,false)!="" && Settings(c,true,true)=="","optimization exception");
  c.mtf3In3AlertDatabaseUseCommonFolder=true;Check(Settings(c,true,false)=="","common folder");
  c.savedPanelAutoReturnSeconds=-1;c.h1W1ConfirmationMode=1;c.h1DirectionAlignmentMode=1;c.h1Ema200ConfirmationMode=1;
  c.elliotParentDisplayRange=1;c.elliotHigherTimeFrameDisplayCount=1;c.currencyStrengthEnabled=true;
  c.currencyStrengthVoteWeightMode=1;c.mtf3In3AlertDatabaseFileName="";
  Check(Settings(c,false,false)=="保存表示の自動復帰秒数は0以上で指定してください。","panel first");
  c.savedPanelAutoReturnSeconds=0;Check(Settings(c,false,false)=="H1 W1 confirmation mode is invalid.","W1");
  c.h1W1ConfirmationMode=0;Check(Settings(c,false,false)=="H1 direction alignment mode is invalid.","alignment");
  c.h1DirectionAlignmentMode=0;Check(Settings(c,false,false)=="H1 EMA200 confirmation mode is invalid.","EMA");
  c.h1Ema200ConfirmationMode=0;Check(Settings(c,false,false)=="Elliott parent display range is invalid.","parent");
  c.elliotParentDisplayRange=0;Check(Settings(c,false,false)=="Elliott higher timeframe display count is invalid.","count");
  c.elliotHigherTimeFrameDisplayCount=0;Check(Settings(c,false,false)=="currency strength vote weight mode is invalid.","vote");
  c.currencyStrengthEnabled=false;Check(Settings(c,false,false)=="ZigZagElliot database file name is empty.","database last");
  return "PASS";
 }
}
'''
        self.assertIn('PASS', run_csharp(fixture, '[Fixture]::Run()'))

    def test_time_frame_overrides_preserve_common_settings(self):
        source = (DIRECTORY / 'Alert/Policy/ZigZagElliotTimeFramePolicy.mqh').read_text(encoding='utf-8-sig')
        fixture = r'''
using System;
public class Config {
 public bool h1D1ToH1EntryPolicyEnabled,h1Mn1AndW1Ema200Required,h1H4WaveRestrictionEnabled,m5Mn1AndW1Ema200Required=true;
 public bool m15D1ToM15EntryPolicyEnabled,m5D1ToM5EntryPolicyEnabled,m15CurrencyEma200DistanceEnabled,m15LongMediumCurrencyStrengthEnabled;
 public bool currencyStrengthEntryFilterEnabled,policyApplied;
 public int h1W1ConfirmationMode=-1,h1DirectionAlignmentMode=-1,h1Ema200ConfirmationMode=-1;
 public int m5CurrencyStrengthMinimumRankDifference=4;
 public void applyH1EntryPolicy(){policyApplied=true;}
}
public class Fixture {
 const int PERIOD_M1=1,PERIOD_M5=5,PERIOD_M15=15,PERIOD_H1=16385;
 const int H1_W1_CONFIRMATION_OFF=0,H1_DIRECTION_ALIGNMENT_D1_TO_H1=0,H1_EMA200_CONFIRMATION_H1_AND_H4_REQUIRED=1;
 static void applyWaveSettings(Config fromConfig,int fromTimeFrame){
''' + method(source, 'applyWaveSettings') + r'''
 }
 static void applyStrengthFilter(Config fromConfig,int fromTimeFrame,bool fromM1Filter,bool fromM5Filter,
                                 bool fromM15Filter,int fromM5MinimumRankDifference){
''' + method(source, 'applyStrengthFilter') + r'''
 }
 static void Apply(Config fromConfig,int fromTimeFrame,bool fromM1Filter,bool fromM5Filter,
                   bool fromM15Filter,int fromM5MinimumRankDifference){
''' + method(source, 'apply') + r'''
 }
 public static string Run(){
  foreach(int frame in new[]{1,5,15,16385,16388,16408}){
   for(int mask=0;mask<16;mask++){
    var c=new Config();c.currencyStrengthEntryFilterEnabled=(mask&1)!=0;
    Apply(c,frame,(mask&2)!=0,(mask&4)!=0,(mask&8)!=0,1);
    int bit=1;
    if(frame==1){bit=2;}else if(frame==5){bit=4;}else if(frame==15){bit=8;}
    bool high=frame==16385;
    int minimum=4;if(frame==5){minimum=1;}
    if(c.currencyStrengthEntryFilterEnabled!=((mask&bit)!=0) || c.m5CurrencyStrengthMinimumRankDifference!=minimum
       || c.h1D1ToH1EntryPolicyEnabled!=high || c.h1Mn1AndW1Ema200Required || c.h1H4WaveRestrictionEnabled==(high||frame==15) || !c.policyApplied
       || c.m5Mn1AndW1Ema200Required || c.m5D1ToM5EntryPolicyEnabled!=(frame==5)
       || c.m15CurrencyEma200DistanceEnabled || c.m15LongMediumCurrencyStrengthEnabled
       || c.m15D1ToM15EntryPolicyEnabled!=(frame==15)
       || ((high||frame==15) && (c.h1W1ConfirmationMode!=H1_W1_CONFIRMATION_OFF || c.h1DirectionAlignmentMode!=H1_DIRECTION_ALIGNMENT_D1_TO_H1
           || c.h1Ema200ConfirmationMode!=H1_EMA200_CONFIRMATION_H1_AND_H4_REQUIRED)))
     throw new Exception("frame="+frame+" mask="+mask);
   }
  }
  return "PASS";
 }
}
'''
        self.assertIn('PASS', run_csharp(fixture, '[Fixture]::Run()'))

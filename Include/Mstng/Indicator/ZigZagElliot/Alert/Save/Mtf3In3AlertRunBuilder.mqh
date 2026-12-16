//+------------------------------------------------------------------+
//|                                       Mtf3In3AlertRunBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_MTF3_IN3_ALERT_RUN_BUILDER_MQH
#define MSTNG_INDICATOR_MTF3_IN3_ALERT_RUN_BUILDER_MQH

#include <Mstng\Database\Entity\Alert\ZigZagElliotAlertRunEntity.mqh>
#include <Mstng\Elliot\Profile\ZigZagElliotAnalysisProfile.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Policy\Mtf3In3StrategyVersion.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Save\Mtf3In3AlertRunInputBuilder.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Util\TextHashUtil.mqh>
#include <Mstng\Util\TimeUtil.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 通常版アラートのRun情報を、適用済み設定と実行環境から組み立てる。
 * DB接続・保存は行わず、既存の識別子・版番号・設定書式を維持する。
 */
class Mtf3In3AlertRunBuilder {
public:
    /**
     * 出力先を初期化し、実行情報と入力設定のハッシュを設定する。
     *
     * @param fromConfig 呼出元で適用済みの設定。
     * @param fromTimeFrame 判定対象のチャート時間足。
     * @param fromEffectiveSaveStartTime 実行モードへ適用済みの保存開始日時。
     * @param fromRun 保存前のRun情報。以前のID・進捗等は初期化する。
     */
    static void build(const ZigZagElliotConfig &fromConfig, const ENUM_TIMEFRAMES fromTimeFrame,
            const datetime fromEffectiveSaveStartTime, ZigZagElliotAlertRunEntity &fromRun) {
        ZeroMemory(fromRun);
        datetime localTime = TimeLocal();
        datetime marketTime = TimeCurrent();
        string inputText = Mtf3In3AlertRunInputBuilder::createInputText(fromConfig, fromTimeFrame, fromEffectiveSaveStartTime);

        fromRun.runUid = StringFormat(
            "%s_%I64u_%I64d",
            TimeUtil::formatYyyymmddhhmiss(localTime),
            GetTickCount64(),
            ChartID()
        );
        fromRun.schemaVersion = 10;
        fromRun.sourceMode = "LIVE";

        if (Util::isStrategyTester()) {
            fromRun.sourceMode = "TESTER";
        }

        fromRun.source = "ZIGZAG_ELLIOT";
        fromRun.programName = MQLInfoString(MQL_PROGRAM_NAME);
        fromRun.programVersion = "1.62";
        if (fromRun.programName == "ZigZagElliot") {
            fromRun.programVersion = "3.02";
        }

        fromRun.strategy = "MTF_3in3";
        fromRun.strategyVersion = Mtf3In3StrategyVersion::resolve(fromConfig, fromTimeFrame);

        fromRun.analysisVersion =
            ZigZagElliotAnalysisProfile::getAnalysisVersion();
        fromRun.analysisInputText =
            ZigZagElliotAnalysisProfile::createCanonicalText();
        fromRun.analysisInputHash =
            ZigZagElliotAnalysisProfile::createHash();
        fromRun.sourceServer = AccountInfoString(ACCOUNT_SERVER);
        fromRun.sourceLogin = (long)AccountInfoInteger(ACCOUNT_LOGIN);
        fromRun.sourceChartId = ChartID();
        fromRun.terminalBuild =
            (int)TerminalInfoInteger(TERMINAL_BUILD);
        fromRun.testerFrom = 0;
        fromRun.testerTo = 0;
        fromRun.testerModel = "";
        fromRun.inputText = inputText;
        fromRun.inputHash = TextHashUtil::createFnv1a64(inputText);
        fromRun.startedAt = localTime;
        fromRun.startedAtText =
            TimeUtil::formatYyyymmddhhmiss(localTime);
        fromRun.marketStartedAt = marketTime;
        fromRun.marketStartedAtText =
            TimeUtil::formatYyyymmddhhmiss(marketTime);
        fromRun.createdAt = localTime;
        fromRun.createdAtText =
            TimeUtil::formatYyyymmddhhmiss(localTime);
    }
};

#endif

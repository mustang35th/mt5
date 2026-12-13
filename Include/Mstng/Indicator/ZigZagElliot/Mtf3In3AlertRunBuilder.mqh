//+------------------------------------------------------------------+
//|                                       Mtf3In3AlertRunBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_MTF3_IN3_ALERT_RUN_BUILDER_MQH
#define MSTNG_INDICATOR_MTF3_IN3_ALERT_RUN_BUILDER_MQH

#include <Mstng\Database\Entity\ZigZagElliotAlertRunEntity.mqh>
#include <Mstng\Elliot\ZigZagElliotAnalysisProfile.mqh>
#include <Mstng\Indicator\ZigZagElliot\Mtf3In3AlertRunInputBuilder.mqh>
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
        fromRun.strategyVersion = "MTF3IN3_V6";
        if (fromTimeFrame == PERIOD_M1) {
            fromRun.strategyVersion = "MTF3IN3_M1_D1_WAVE_H1_EMA_GMMA_M1_ONLY_H4_EMA_SIGNAL_H1_RANGE_V46";
            if (fromConfig.m1DirectionCorrectionEnabled) {
                fromRun.strategyVersion += "_CORRECTED";
            }
        }

        if (fromTimeFrame == PERIOD_H1
                && fromConfig.h1DirectionCorrectionEnabled) {
            fromRun.strategyVersion = "MTF3IN3_H1_CORRECTED_WAVES_V14";
        }
        if (fromTimeFrame == PERIOD_H1
                && !fromConfig.h1H4WaveRestrictionEnabled) {
            fromRun.strategyVersion = "MTF3IN3_H1_H4_WAVE_UNRESTRICTED_V19";
        }
        if (fromTimeFrame == PERIOD_M5) {
            fromRun.strategyVersion = "MTF3IN3_M5_SPREAD5_V13";
            if (fromConfig.m5Mn1AndW1Ema200Required) {
                fromRun.strategyVersion = "MTF3IN3_M5_MN1_W1_AND_V21";
            }
            if (fromConfig.m5D1ToM5EntryPolicyEnabled) {
                fromRun.strategyVersion = "MTF3IN3_M5_D1_WAVE_EMA_H1_H4_H1_RANGE_NO_FE_WAVES135_V47";
            }
        }
        if (fromTimeFrame == PERIOD_M15) {
            fromRun.strategyVersion = "MTF3IN3_M15_HIGHER_FE_V18";
            if (!fromConfig.h1H4WaveRestrictionEnabled) {
                fromRun.strategyVersion = "MTF3IN3_M15_H4_WAVE_UNRESTRICTED_V20";
            }
            if (fromConfig.m15CurrencyEma200DistanceEnabled) {
                fromRun.strategyVersion = "MTF3IN3_M15_CURRENCY_EMA_DISTANCE_V25";
            }
            if (fromConfig.m15LongMediumCurrencyStrengthEnabled) {
                fromRun.strategyVersion = "MTF3IN3_M15_LONG_MEDIUM_EXTREME_OR_V30";
            }
        }
        if (fromTimeFrame == PERIOD_M1
                && fromConfig.isMediumShortGapDirectionEnabled(fromTimeFrame)) {
            if (fromConfig.isLongMediumGapDirectionEnabled(fromTimeFrame)) {
                fromRun.strategyVersion += "_BOTH_GAP_LM_PULLBACK";
            } else {
                fromRun.strategyVersion += "_MS_GAP_CARRY";
            }
        } else if (fromConfig.isLongMediumGapDirectionEnabled(fromTimeFrame)) {
            fromRun.strategyVersion += "_LM_GAP_CARRY_V31";
        }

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

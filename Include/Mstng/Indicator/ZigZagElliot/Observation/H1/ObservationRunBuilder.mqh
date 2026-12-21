//+------------------------------------------------------------------+
//|                                        ObservationRunBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_OBSERVATION_RUN_BUILDER_MQH
#define MSTNG_ZZE_OBSERVATION_RUN_BUILDER_MQH

#include <Mstng\Analysis\PriceMovementAnalyzer.mqh>
#include <Mstng\Database\Entity\Alert\ZigZagElliotAlertRunEntity.mqh>
#include <Mstng\Elliot\Profile\ZigZagElliotAnalysisProfile.mqh>
#include <Mstng\Elliot\Profile\ZigZagElliotObservationProfile.mqh>
#include <Mstng\Indicator\ZigZagElliot\Correction\M5ObservationCorrectionCapture.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationRunSettings.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationSymbolState.mqh>
#include <Mstng\Util\TimeUtil.mqh>

/**
 * 起動時の設定と実行元からH1・M5のRun情報および比較用入力文字列を生成する。
 */
class ObservationRunBuilder {
public:
    /**
     * 起動単位のDB Run情報を構築する。
     */
    static void setDatabaseRun(
        ZigZagElliotAlertRunEntity &fromRun,
        const ObservationRunSettings &fromSettings,
        const ZigZagElliotObservationProfile &fromProfile,
        const ObservationSymbolState &fromSymbols,
        M5ObservationCorrectionCapture &fromCorrection,
        const bool fromTester,
        const datetime fromStartTime
    ) {
        ZeroMemory(fromRun);
        datetime localTime = TimeLocal();
        datetime marketTime = TimeCurrent();
        string inputText = createInputText(
            fromSettings, fromProfile, fromSymbols, fromCorrection, fromStartTime
        );

        fromRun.runUid = StringFormat(
            "%s_%I64u_%I64d",
            TimeUtil::formatYyyymmddhhmiss(localTime),
            GetTickCount64(),
            ChartID()
        );
        fromRun.schemaVersion = fromProfile.getSchemaVersion();
        fromRun.sourceMode = "LIVE";

        if (fromTester) {
            fromRun.sourceMode = "TESTER";
        }

        fromRun.source = "ZIGZAG_ELLIOT";
        fromRun.programName = MQLInfoString(MQL_PROGRAM_NAME);
        fromRun.programVersion = "1.06";
        if (fromProfile.isM5()) {
            fromRun.programVersion = "1.15";
        }
        fromRun.strategy = fromProfile.getStrategy();
        fromRun.strategyVersion = fromProfile.getStrategyVersion();
        fromRun.analysisVersion =
            ZigZagElliotAnalysisProfile::getAnalysisVersion();
        fromRun.analysisInputText =
            fromProfile.createCanonicalText();
        fromRun.analysisInputHash =
            fromProfile.createHash();
        fromRun.sourceServer = AccountInfoString(ACCOUNT_SERVER);
        fromRun.sourceLogin =
            (long)AccountInfoInteger(ACCOUNT_LOGIN);
        fromRun.sourceChartId = ChartID();
        fromRun.terminalBuild =
            (int)TerminalInfoInteger(TERMINAL_BUILD);
        fromRun.testerFrom = 0;
        fromRun.testerTo = 0;
        fromRun.testerModel = "";
        fromRun.inputText = inputText;
        fromRun.inputHash = createTextHash(inputText);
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

private:
    /**
     * Run比較用の入力設定文字列を生成する。
     *
     * @return 入力設定文字列
     */
    static string createInputText(
        const ObservationRunSettings &fromSettings,
        const ZigZagElliotObservationProfile &fromProfile,
        const ObservationSymbolState &fromSymbols,
        M5ObservationCorrectionCapture &fromCorrection,
        const datetime fromStartTime
    ) {
        string inputText = "databaseFileName=" + fromSettings.databaseFileName;
        inputText += "|databaseUseCommonFolder="
            + (string)fromSettings.databaseUseCommonFolder;
        inputText += "|timerSeconds=" + IntegerToString(fromSettings.timerSeconds);
        inputText += "|databaseRetrySeconds="
            + IntegerToString(fromSettings.databaseRetrySeconds);
        inputText += "|observationTesterSaveStartTime="
            + StringFormat(
                "%I64d",
                (long)fromStartTime
            );
        inputText += "|queueCapacity="
            + IntegerToString(fromSettings.queueCapacity);
        if (fromCorrection.isEnabled()) {
            inputText += "|correction=M5_SHARED_V1|correctionDatabase=" + fromCorrection.getFileName();
        }

        for (int i = 0; i < ArraySize(fromSymbols.symbolNames); i++) {
            inputText += "|symbol" + IntegerToString(i) + "="
                + fromSymbols.symbolNames[i];
        }

        if (fromProfile.isM5()) {
            inputText += "|" + PriceMovementAnalyzer::getCalculationProfileText();
            inputText += "|parentWaveSnapshot=V1";
        }

        return inputText;
    }

    /**
     * 文字列から比較用FNV-1aハッシュを生成する。
     *
     * @param fromText 対象文字列
     * @return 符号なし64bit整数の10進文字列
     */
    static string createTextHash(const string fromText) {
        ulong hashValue = 14695981039346656037;

        for (int i = 0; i < StringLen(fromText); i++) {
            hashValue ^= (ulong)StringGetCharacter(fromText, i);
            hashValue *= 1099511628211;
        }

        return StringFormat("%I64u", hashValue);
    }
};

#endif // MSTNG_ZZE_OBSERVATION_RUN_BUILDER_MQH

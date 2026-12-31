//+------------------------------------------------------------------+
//|                                        ObservationRunBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_OBSERVATION_RUN_BUILDER_MQH
#define MSTNG_ZZE_OBSERVATION_RUN_BUILDER_MQH

#include <Mstng\Analysis\PriceMovementAnalyzer.mqh>
#include <Mstng\Database\Entity\Alert\ZigZagElliotAlertRunEntity.mqh>
#include <Mstng\Elliot\Profile\ZigZagElliotObservationProfile.mqh>
#include <Mstng\Elliot\Profile\ZigZagElliotVersion.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Save\ZigZagElliotRunBuilder.mqh>
#include <Mstng\Indicator\ZigZagElliot\Correction\M5ObservationCorrectionCapture.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationRunSettings.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationSymbolState.mqh>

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
        datetime localTime = TimeLocal();
        datetime marketTime = TimeCurrent();
        string inputText = createInputText(
            fromSettings, fromProfile, fromSymbols, fromCorrection, fromStartTime
        );

        ZigZagElliotRunBuilder::initialize(fromRun, localTime, marketTime, fromTester, inputText);
        fromRun.schemaVersion = fromProfile.getSchemaVersion();
        fromRun.programVersion = ZIGZAG_ELLIOT_H1_OBSERVATION_VERSION;
        if (fromProfile.isM5()) {
            fromRun.programVersion = ZIGZAG_ELLIOT_M5_OBSERVATION_VERSION;
        }

        fromRun.strategy = fromProfile.getStrategy();
        fromRun.strategyVersion = fromProfile.getStrategyVersion();
        fromRun.analysisInputText =
            fromProfile.createCanonicalText();
        fromRun.analysisInputHash =
            fromProfile.createHash();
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
};

#endif // MSTNG_ZZE_OBSERVATION_RUN_BUILDER_MQH

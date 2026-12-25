//+------------------------------------------------------------------+
//|                                                  M15EaConfig.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM15EA_CONFIG_CONFIG_MQH
#define MSTNGM15EA_CONFIG_CONFIG_MQH

#include <Mstng\ExpertAdvisor\Entry\Mtf3In3H1Policy.mqh>
#include <MstngEaCommon\Config\EaConfigInitializer.mqh>
#include <MstngEaCommon\Config\EaIndicatorSettings.mqh>

/** 単一・全通貨で共通のM15初期SL余白（pips）。 */
const double m15EaInitialStopLossBufferPips = 10.0;

/**
 * M15単一通貨EAの設定と、H1から分離した保存・管理識別子を保持する。
 */
class M15EaConfig : public EaConfigInitializer {
public:
    /** 統合EAで通常版判定を選択する場合の設定。 */
    EaIndicatorSettings indicator;

    /** D1・H4・H1の片足方向補正を使用する場合true。 */
    bool directionCorrectionEnabled;

    /** H4のFE上限。0は無効。 */
    double h4MaxFibonacciExpansionPercent;

    /** H1のFE上限。0は無効。 */
    double h1MaxFibonacciExpansionPercent;

    /**
     * 通常版ZigZagElliotと同じM15判定設定を初期値にする。
     */
    M15EaConfig() {
        this.resetRuntime("mstng-m15-ea.sqlite");
        this.lotSize = 0.01;
        this.maxInitialStopLossPips = 100.0;
        this.directionCorrectionEnabled = true;
        this.h4MaxFibonacciExpansionPercent = 161.8;
        this.h1MaxFibonacciExpansionPercent = 161.8;
    }

    /**
     * 設定・口座・価格単位を検証し、M15専用の保存識別子を生成する。
     */
    bool initialize(const string fromSymbol, const double fromLotSize,
            const double fromMaxInitialStopLossPips, const datetime fromTesterTradeStartTime = 0,
            const bool fromDirectionCorrectionEnabled = true,
            const double fromH4MaxFibonacciExpansionPercent = 161.8,
            const double fromH1MaxFibonacciExpansionPercent = 161.8) {
        this.lastError = "";
        this.symbolName = fromSymbol;
        this.lotSize = NormalizeDouble(fromLotSize, 8);
        this.maxInitialStopLossPips = fromMaxInitialStopLossPips;
        this.directionCorrectionEnabled = fromDirectionCorrectionEnabled;
        this.h4MaxFibonacciExpansionPercent = fromH4MaxFibonacciExpansionPercent;
        this.h1MaxFibonacciExpansionPercent = fromH1MaxFibonacciExpansionPercent;

        if (!this.initializeRuntime(PERIOD_M15, "mstng-m15-ea", fromTesterTradeStartTime)) {
            return false;
        }

        if (!M15EaConfig::isFibonacciExpansionLimitValid(this.h4MaxFibonacciExpansionPercent)
                || !M15EaConfig::isFibonacciExpansionLimitValid(this.h1MaxFibonacciExpansionPercent)) {
            return this.fail("INVALID_HIGHER_FE_LIMIT");
        }

        if (!this.indicator.isValid()) {
            return this.fail("INVALID_CURRENCY_STRENGTH_SOURCE");
        }

        return this.initializeMarket(PERIOD_M15, 13);
    }

    /**
     * 保存設定を、実際のM15判定と同じ固定値・丸めで文字列化する。
     */
    string createCanonicalText() const {
        if (this.indicator.enabled) {
            return "M15_EA_CONFIG_V1|LOT_SIZE=" + DoubleToString(this.lotSize, 8)
                + "|MAX_INITIAL_SL_PIPS=" + DoubleToString(this.maxInitialStopLossPips, 1)
                + "|ZIGZAG_SL_BUFFER_PIPS=" + DoubleToString(m15EaInitialStopLossBufferPips, 1)
                + "|MAX_SPREAD_PIPS=5.0|ANALYSIS_START_TIME_FRAME=MN1"
                + this.indicator.entryText(PERIOD_M15)
                + "|H4_MAX_FE_PERCENT=0.0|H1_MAX_FE_PERCENT=0.0"
                + "|ENTRY_COUNT=1"
                + "|LIVE_FIRST_EVALUATION_SECONDS=1|LIVE_EVALUATION_INTERVAL_SECONDS=30"
                + "|TESTER_EVALUATION_TRIGGER=TICK|TESTER_TRADE_START_TIME=" + IntegerToString(this.testerTradeStartTime);
        }

        return "M15_EA_CONFIG_V1|LOT_SIZE=" + DoubleToString(this.lotSize, 8)
            + "|MAX_INITIAL_SL_PIPS=" + DoubleToString(this.maxInitialStopLossPips, 1)
            + "|ZIGZAG_SL_BUFFER_PIPS=" + DoubleToString(m15EaInitialStopLossBufferPips, 1)
            + "|MAX_SPREAD_PIPS=5.0|ANALYSIS_START_TIME_FRAME=MN1"
            + "|DIRECTION_ALIGNMENT_MODE="
            + getH1DirectionAlignmentModeText(Mtf3In3H1Policy::getDirectionAlignmentMode())
            + "|W1_CONFIRMATION_MODE=" + getH1W1ConfirmationModeText(Mtf3In3H1Policy::getW1ConfirmationMode())
            + "|EMA200_CONFIRMATION_MODE=D1_H4_H1_M15_REQUIRED|GMMA_TIME_FRAME=M15|ZIGZAG_CONFIRMED_REQUIRED=1"
            + "|DIRECTION_CORRECTION_ENABLED=" + IntegerToString((int)this.directionCorrectionEnabled)
            + "|H4_MAX_FE_PERCENT=" + DoubleToString(this.h4MaxFibonacciExpansionPercent, 1)
            + "|H1_MAX_FE_PERCENT=" + DoubleToString(this.h1MaxFibonacciExpansionPercent, 1)
            + "|CURRENCY_STRENGTH_ENTRY_FILTER_ENABLED=0|ENTRY_COUNT=1"
            + "|LIVE_FIRST_EVALUATION_SECONDS=1|LIVE_EVALUATION_INTERVAL_SECONDS=30"
            + "|TESTER_EVALUATION_TRIGGER=TICK|TESTER_TRADE_START_TIME=" + IntegerToString(this.testerTradeStartTime);
    }

    /**
     * 0による無効化または小数1桁で正となる有限のFE上限を許可する。
     */
    static bool isFibonacciExpansionLimitValid(const double fromLimit) {
        return MathIsValidNumber(fromLimit) && fromLimit != EMPTY_VALUE && fromLimit >= 0.0
            && (fromLimit == 0.0 || NormalizeDouble(fromLimit, 1) > 0.0);
    }

    /**
     * M15単一通貨EAのプログラム世代を返す。
     */
    static string getProgramVersion() { return "1.00"; }

    /**
     * 補正・FE・確定ZigZagを含むM15戦略世代を返す。
     */
    static string getStrategyVersion() { return "M15_MTF3IN3_EMA4_FE_ZIGZAG10_V1"; }
};

#endif

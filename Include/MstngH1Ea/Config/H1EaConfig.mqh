//+------------------------------------------------------------------+
//|                                                   H1EaConfig.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGH1EA_CONFIG_CONFIG_MQH
#define MSTNGH1EA_CONFIG_CONFIG_MQH

#include <Mstng\Database\Dao\H1Ea\H1EaSql.mqh>
#include <Mstng\ExpertAdvisor\Entry\Mtf3In3H1Policy.mqh>
#include <Mstng\ExpertAdvisor\H1\H1DirectionAlignmentMode.mqh>
#include <Mstng\ExpertAdvisor\H1\H1Ema200ConfirmationMode.mqh>
#include <Mstng\ExpertAdvisor\H1\H1W1ConfirmationMode.mqh>
#include <MstngEaCommon\Config\EaConfigInitializer.mqh>
#include <MstngEaCommon\Config\EaIndicatorSettings.mqh>

/**
 * H1専用EAの固定仕様・取引input・Testerの売買開始日時を管理する。
 */
class H1EaConfig : public EaConfigInitializer {
public:
    /** 統合EAで通常版の判定を使用する場合の設定。 */
    EaIndicatorSettings indicator;

    /** 複数通貨の共通起動ID。単一通貨では空文字。 */
    string sessionUid;

    /**
     * 安全設定と市場の価格単位を検証し、固定設定を組み立てる。
     */
    bool initialize(const string fromSymbol, const double fromLotSize,
            const double fromMaxInitialStopLossPips, const datetime fromTesterTradeStartTime = 0,
            const string fromSessionUid = "") {
        this.lastError = "";
        this.sessionUid = fromSessionUid;
        if (this.sessionUid != "" && !H1EaSql::isHash(this.sessionUid)) {
            return this.fail("INVALID_SESSION_UID");
        }

        this.symbolName = fromSymbol;
        this.lotSize = NormalizeDouble(fromLotSize, 8);
        this.maxInitialStopLossPips = fromMaxInitialStopLossPips;

        if (!this.initializeRuntime(PERIOD_H1, "mstng-h1-ea", fromTesterTradeStartTime)) {
            return false;
        }

        if (!this.indicator.isValid()) {
            return this.fail("INVALID_CURRENCY_STRENGTH_SOURCE");
        }

        return this.initializeMarket(PERIOD_H1, 12, this.sessionUid);
    }

    /**
     * DBへ保存する実行設定を固定順序・固定桁数で返す。
     */
    string createCanonicalText() const {
        string analysisStartTimeFrame = EnumToString(Mtf3In3H1Policy::getAnalysisStartTimeFrame());
        StringReplace(analysisStartTimeFrame, "PERIOD_", "");

        string operatingText = "";
        string testerEvaluationTrigger = "TICK";
        if (this.sessionUid != "") {
            testerEvaluationTrigger = "TIMER";
            operatingText = "|OPERATING_MODE=MULTI_SYMBOL_ENTRY"
                + "|SYMBOL_LIST=M5_FIXED_28_V1|SCHEDULE=TIMER_1S_TRAIL2_ENTRY1_HOUR_ROTATE_V1|ENTRY_ENABLED=1|PROTECTION_ENABLED=1|GLOBAL_POSITION_LIMIT=0|TESTER_FAST_WARMUP=ALL_IDLE_TICK_HOUR_V2";
        }

        if (this.indicator.enabled) {
            return "H1_EA_CONFIG_V1|LOT_SIZE=" + DoubleToString(this.lotSize, 8)
                + "|MAX_INITIAL_SL_PIPS=" + DoubleToString(this.maxInitialStopLossPips, 1)
                + "|ZIGZAG_SL_BUFFER_PIPS=10.0|MAX_SPREAD_PIPS=5.0|ANALYSIS_START_TIME_FRAME="
                + analysisStartTimeFrame
                + this.indicator.entryText(PERIOD_H1)
                + "|ENTRY_COUNT=1|LIVE_FIRST_EVALUATION_SECONDS=1|LIVE_EVALUATION_INTERVAL_SECONDS=30"
                + "|TESTER_EVALUATION_TRIGGER=" + testerEvaluationTrigger
                + "|TESTER_TRADE_START_TIME=" + IntegerToString(this.testerTradeStartTime) + operatingText;
        }

        return "H1_EA_CONFIG_V1|LOT_SIZE=" + DoubleToString(this.lotSize, 8)
            + "|MAX_INITIAL_SL_PIPS=" + DoubleToString(this.maxInitialStopLossPips, 1)
            + "|ZIGZAG_SL_BUFFER_PIPS=10.0|MAX_SPREAD_PIPS=5.0|ANALYSIS_START_TIME_FRAME="
            + analysisStartTimeFrame
            + "|H1_DIRECTION_ALIGNMENT_MODE=H1_DIRECTION_ALIGNMENT_"
            + getH1DirectionAlignmentModeText(Mtf3In3H1Policy::getDirectionAlignmentMode())
            + "|H1_W1_CONFIRMATION_MODE=H1_W1_CONFIRMATION_"
            + getH1W1ConfirmationModeText(Mtf3In3H1Policy::getW1ConfirmationMode())
            + "|H1_EMA200_CONFIRMATION_MODE=H1_EMA200_CONFIRMATION_"
            + getH1Ema200ConfirmationModeText(Mtf3In3H1Policy::getEma200ConfirmationMode())
            + "|H1_DISPLAY_WAVE_ENTRY_LIMIT_ENABLED=0|CURRENCY_STRENGTH_ENTRY_FILTER_ENABLED=0"
            + "|ENTRY_COUNT=1|LIVE_FIRST_EVALUATION_SECONDS=1|LIVE_EVALUATION_INTERVAL_SECONDS=30"
            + "|TESTER_EVALUATION_TRIGGER=" + testerEvaluationTrigger
            + "|TESTER_TRADE_START_TIME=" + IntegerToString(this.testerTradeStartTime) + operatingText;
    }

    /**
     * プログラム世代を返す。
     */
    static string getProgramVersion() { return "1.14"; }

    /**
     * Entry互換条件とトレイルを含む戦略世代を返す。
     */
    static string getStrategyVersion() { return "H1_MTF3IN3_EMA3_SPREAD5_ZIGZAG10_V2"; }
};

#endif

//+------------------------------------------------------------------+
//|                                    M5ObservationMarkerSymbol.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_M5_OBSERVATION_MARKER_SYMBOL_MQH
#define MSTNG_DRAW_M5_OBSERVATION_MARKER_SYMBOL_MQH

/** 保存観測の目印とホバーを表示する。非表示でも足の選択・状態欄は有効。 */
const bool showM5ObservationMarkers = false;

/**
 * 保存観測の状態に対応するマーカー記号と凡例を管理する。
 */
class M5ObservationMarkerSymbol {
public:
    /**
     * 記録の有無、補正状態、Runの順に表示記号を決定する。
     */
    static string resolve(const long fromId, const string fromCorrectionState, const bool fromPreviousRun) {
        if (fromId <= 0) {
            return MISSING;
        }

        if (fromCorrectionState == "APPLIED") {
            return APPLIED;
        }

        if (fromCorrectionState == "ANALYSIS_FAILED") {
            return FAILED;
        }

        if (fromPreviousRun) {
            return PREVIOUS;
        }

        return CURRENT;
    }

    /**
     * 状態欄に表示する記号の凡例を返す。
     */
    static string legend() {
        return APPLIED + "補正・" + FAILED + "分析失敗・" + CURRENT + "対象Run・"
            + PREVIOUS + "過去Run・" + MISSING + "記録なし";
    }

private:
    /** 補正の記号。 */
    static const string APPLIED;

    /** 分析失敗の記号。 */
    static const string FAILED;

    /** 対象Runの記号。 */
    static const string CURRENT;

    /** 過去Runの記号。 */
    static const string PREVIOUS;

    /** 記録なしの記号。 */
    static const string MISSING;
};

const string M5ObservationMarkerSymbol::APPLIED = "◆";
const string M5ObservationMarkerSymbol::FAILED = "×";
const string M5ObservationMarkerSymbol::CURRENT = "●";
const string M5ObservationMarkerSymbol::PREVIOUS = "○";
const string M5ObservationMarkerSymbol::MISSING = "?";

#endif // MSTNG_DRAW_M5_OBSERVATION_MARKER_SYMBOL_MQH

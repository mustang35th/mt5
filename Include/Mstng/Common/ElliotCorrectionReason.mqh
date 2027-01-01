//+------------------------------------------------------------------+
//|                                       ElliotCorrectionReason.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_CORRECTION_REASON_MQH
#define MSTNG_ELLIOT_CORRECTION_REASON_MQH

/**
 * 方向補正・補正記録・Monitorが共有する見送り理由。
 */
class ElliotCorrectionReason {
public:
    /** 判定の入力が不正。 */
    static const string M5_JUDGMENT_INPUT_INVALID;

    /** 方向補正の対象外。 */
    static const string M5_CORRECTION_NOT_APPLICABLE;

    /** 補正波動の再分析に失敗。 */
    static const string M5_CORRECTION_ANALYSIS_FAILED;

    /** 元分析の入力不正。 */
    static const string CORRECTION_INPUT_INVALID;

    /** 補正前の方向が不正。 */
    static const string CORRECTION_DIRECTION_INVALID;

    /** 方向補正が無効。 */
    static const string CORRECTION_DISABLED;

    /** M1とM5の方向が不一致。 */
    static const string M1_M5_DIRECTION_MISMATCH;

    /** 補正可能な足数を超過。 */
    static const string CORRECTION_LIMIT_EXCEEDED;

    /** H4のEMA200が不一致または取得不可。 */
    static const string H4_EMA200_UNMATCHED_OR_UNAVAILABLE;

    /** H1のEMA200が不一致または取得不可。 */
    static const string H1_EMA200_UNMATCHED_OR_UNAVAILABLE;

    /** 補正波動の再分析に失敗。 */
    static const string CORRECTION_ANALYSIS_FAILED;

    /**
     * EMA200による見送り理由から説明用の時間足名を取得する。
     */
    static string emaLabel(const string fromReason) {
        if (fromReason == ElliotCorrectionReason::H4_EMA200_UNMATCHED_OR_UNAVAILABLE) {
            return "H4";
        }

        if (fromReason == ElliotCorrectionReason::H1_EMA200_UNMATCHED_OR_UNAVAILABLE) {
            return "H1";
        }

        return "";
    }

    /**
     * 通常版の補正記録で対象外として保存する理由か判定する。
     */
    static bool isNotApplicable(const string fromReason) {
        return fromReason == ElliotCorrectionReason::M5_CORRECTION_NOT_APPLICABLE
            || fromReason == ElliotCorrectionReason::CORRECTION_LIMIT_EXCEEDED
            || emaLabel(fromReason) != "";
    }
};

const string ElliotCorrectionReason::M5_JUDGMENT_INPUT_INVALID = "M5_JUDGMENT_INPUT_INVALID";
const string ElliotCorrectionReason::M5_CORRECTION_NOT_APPLICABLE = "M5_CORRECTION_NOT_APPLICABLE";
const string ElliotCorrectionReason::M5_CORRECTION_ANALYSIS_FAILED = "M5_CORRECTION_ANALYSIS_FAILED";
const string ElliotCorrectionReason::CORRECTION_INPUT_INVALID = "CORRECTION_INPUT_INVALID";
const string ElliotCorrectionReason::CORRECTION_DIRECTION_INVALID = "CORRECTION_DIRECTION_INVALID";
const string ElliotCorrectionReason::CORRECTION_DISABLED = "CORRECTION_DISABLED";
const string ElliotCorrectionReason::M1_M5_DIRECTION_MISMATCH = "M1_M5_DIRECTION_MISMATCH";
const string ElliotCorrectionReason::CORRECTION_LIMIT_EXCEEDED = "CORRECTION_LIMIT_EXCEEDED";
const string ElliotCorrectionReason::H4_EMA200_UNMATCHED_OR_UNAVAILABLE = "H4_EMA200_UNMATCHED_OR_UNAVAILABLE";
const string ElliotCorrectionReason::H1_EMA200_UNMATCHED_OR_UNAVAILABLE = "H1_EMA200_UNMATCHED_OR_UNAVAILABLE";
const string ElliotCorrectionReason::CORRECTION_ANALYSIS_FAILED = "CORRECTION_ANALYSIS_FAILED";

#endif // MSTNG_ELLIOT_CORRECTION_REASON_MQH

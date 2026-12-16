//+------------------------------------------------------------------+
//|                                       ElliotCorrectionReason.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_CORRECTION_REASON_MQH
#define MSTNG_ELLIOT_CORRECTION_REASON_MQH

/**
 * M5判定と補正記録が共有する見送り理由。
 */
class ElliotCorrectionReason {
public:
    /** 判定の入力が不正。 */
    static const string M5_JUDGMENT_INPUT_INVALID;

    /** 方向補正の対象外。 */
    static const string M5_CORRECTION_NOT_APPLICABLE;

    /** 補正波動の再分析に失敗。 */
    static const string M5_CORRECTION_ANALYSIS_FAILED;
};

const string ElliotCorrectionReason::M5_JUDGMENT_INPUT_INVALID = "M5_JUDGMENT_INPUT_INVALID";
const string ElliotCorrectionReason::M5_CORRECTION_NOT_APPLICABLE = "M5_CORRECTION_NOT_APPLICABLE";
const string ElliotCorrectionReason::M5_CORRECTION_ANALYSIS_FAILED = "M5_CORRECTION_ANALYSIS_FAILED";

#endif // MSTNG_ELLIOT_CORRECTION_REASON_MQH

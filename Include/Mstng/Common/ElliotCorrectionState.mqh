//+------------------------------------------------------------------+
//|                                        ElliotCorrectionState.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_CORRECTION_STATE_MQH
#define MSTNG_ELLIOT_CORRECTION_STATE_MQH

/**
 * M5方向補正の処理状態。保存対象の値は補正DBの既存コードに合わせる。
 */
class ElliotCorrectionState {
public:
    /** 対象の上位足に方向不一致なし。 */
    static const string NONE;

    /** 補正が必要。再分析前のみ使用する。 */
    static const string REQUIRED;

    /** 補正前後の波動を取得済み。 */
    static const string APPLIED;

    /** 複数の上位足で方向が不一致。 */
    static const string NOT_APPLICABLE;

    /** 判定に必要な情報が不足。 */
    static const string INPUT_INVALID;

    /** 補正分析失敗または足境界の変更。 */
    static const string ANALYSIS_FAILED;

    /** 補正前後の表示情報を取得できない。 */
    static const string SNAPSHOT_UNAVAILABLE;
};

const string ElliotCorrectionState::NONE = "NONE";
const string ElliotCorrectionState::REQUIRED = "REQUIRED";
const string ElliotCorrectionState::APPLIED = "APPLIED";
const string ElliotCorrectionState::NOT_APPLICABLE = "NOT_APPLICABLE";
const string ElliotCorrectionState::INPUT_INVALID = "INPUT_INVALID";
const string ElliotCorrectionState::ANALYSIS_FAILED = "ANALYSIS_FAILED";
const string ElliotCorrectionState::SNAPSHOT_UNAVAILABLE = "SNAPSHOT_UNAVAILABLE";

#endif // MSTNG_ELLIOT_CORRECTION_STATE_MQH

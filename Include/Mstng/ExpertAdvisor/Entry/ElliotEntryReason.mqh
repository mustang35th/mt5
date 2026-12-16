//+------------------------------------------------------------------+
//|                                            ElliotEntryReason.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_ENTRY_REASON_MQH
#define MSTNG_ELLIOT_ENTRY_REASON_MQH

/**
 * 判定・背景・Monitorが共有するエントリー結果。保存済みの文字列と一致させる。
 */
class ElliotEntryReason {
public:
    /** 観測専用のためエントリー判定なし。 */
    static const string OBSERVATION_ONLY;

    /** 未評価。 */
    static const string NOT_EVALUATED;

    /** エントリー成立。 */
    static const string ENTRY;

    /** 波動ラベルが対象外。 */
    static const string ELLIOT_LABEL_REJECTED;

    /** 時間足固有の条件で見送り、詳細理由なし。 */
    static const string TIME_FRAME_ENTRY_REJECTED;

    /** EMA200との距離条件が未達。 */
    static const string EMA200_DISTANCE_REJECTED;

    /** H1親波の値幅が閾値以上。 */
    static const string H1_RANGE_REJECTED;

    /** H1表示波の追跡情報を取得できない。 */
    static const string H1_DISPLAY_WAVE_TRACKER_UNAVAILABLE;

    /** H1表示波を特定できない。 */
    static const string H1_DISPLAY_WAVE_INVALID;

    /** 同じH1表示波でエントリー済み。 */
    static const string H1_DISPLAY_WAVE_ENTRY_ALREADY_USED;

    /** H1表示波の登録に失敗。 */
    static const string H1_DISPLAY_WAVE_REGISTER_FAILED;
};

const string ElliotEntryReason::OBSERVATION_ONLY = "OBSERVATION_ONLY";
const string ElliotEntryReason::NOT_EVALUATED = "NOT_EVALUATED";
const string ElliotEntryReason::ENTRY = "ENTRY";
const string ElliotEntryReason::ELLIOT_LABEL_REJECTED = "ELLIOT_LABEL_REJECTED";
const string ElliotEntryReason::TIME_FRAME_ENTRY_REJECTED = "TIME_FRAME_ENTRY_REJECTED";
const string ElliotEntryReason::EMA200_DISTANCE_REJECTED = "EMA200_DISTANCE_REJECTED";
const string ElliotEntryReason::H1_RANGE_REJECTED = "H1_RANGE_REJECTED";
const string ElliotEntryReason::H1_DISPLAY_WAVE_TRACKER_UNAVAILABLE = "H1_DISPLAY_WAVE_TRACKER_UNAVAILABLE";
const string ElliotEntryReason::H1_DISPLAY_WAVE_INVALID = "H1_DISPLAY_WAVE_INVALID";
const string ElliotEntryReason::H1_DISPLAY_WAVE_ENTRY_ALREADY_USED = "H1_DISPLAY_WAVE_ENTRY_ALREADY_USED";
const string ElliotEntryReason::H1_DISPLAY_WAVE_REGISTER_FAILED = "H1_DISPLAY_WAVE_REGISTER_FAILED";

#endif // MSTNG_ELLIOT_ENTRY_REASON_MQH

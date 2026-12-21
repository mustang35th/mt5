//+------------------------------------------------------------------+
//|                                  M5ObservationCorrectionItem.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_CORRECTION_ITEM_MQH
#define MSTNG_M5_OBSERVATION_CORRECTION_ITEM_MQH

#include <Mstng\Database\ZigZagElliotCorrectionDatabase.mqh>
#include <Object.mqh>

/**
 * 分析時に固定する補正結果。通常観測の保存後は補正専用FIFOが保持する。
 */
class M5ObservationCorrectionItem : public CObject {
public:
    /** 固定した補正前後と状態。 */
    ZigZagElliotCorrectionRecord record;

    /** 分析時に逆方向がちょうど2足だった場合のみtrue。 */
    bool hasDoubleCorrection;

    /** 逆方向が2足のときだけ保存する検証結果。 */
    ZigZagElliotDoubleCorrectionRecord doubleCorrection;

    /** 通常分析の実経過ミリ秒。 */
    long analysisMs;

    /** 対象判定・補正分析・表示値固定の実経過ミリ秒。 */
    long correctionMs;
};

#endif // MSTNG_M5_OBSERVATION_CORRECTION_ITEM_MQH

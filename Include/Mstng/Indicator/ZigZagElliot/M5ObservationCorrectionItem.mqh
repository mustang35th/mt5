//+------------------------------------------------------------------+
//|                           M5ObservationCorrectionItem.mqh         |
//+------------------------------------------------------------------+
#ifndef MSTNG_M5_OBSERVATION_CORRECTION_ITEM_MQH
#define MSTNG_M5_OBSERVATION_CORRECTION_ITEM_MQH

#include <Object.mqh>
#include <Mstng\Database\ZigZagElliotCorrectionDatabase.mqh>

/**
 * 通常観測と同じFIFOへ固定する補正結果。無効時には確保しない。
 */
class M5ObservationCorrectionItem : public CObject {
public:
    /** 固定した補正前後と状態。 */
    ZigZagElliotCorrectionRecord record;

    /** 通常分析の実経過ミリ秒。 */
    long analysisMs;

    /** 対象判定・補正分析・表示値固定の実経過ミリ秒。 */
    long correctionMs;
};

#endif // MSTNG_M5_OBSERVATION_CORRECTION_ITEM_MQH

//+------------------------------------------------------------------+
//|                                     AlertCorrectionTimeFrame.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ALERT_CORRECTION_TIME_FRAME_MQH
#define MSTNG_ALERT_CORRECTION_TIME_FRAME_MQH

/**
 * アラートの保存・読込・ライブ表示で許可する一足補正の組合せ。
 * 用途固有の表示対象や補正データの整合性は呼出元で確認する。
 */
class AlertCorrectionTimeFrame {
public:
    /**
     * 現在足ごとに許可した上位の片足かを確認する。
     */
    static bool isAllowed(const int fromCurrentTimeFrame, const int fromCorrectionTimeFrame) {
        if (fromCurrentTimeFrame == PERIOD_H1 || fromCurrentTimeFrame == PERIOD_M15) {
            return fromCorrectionTimeFrame == PERIOD_D1 || fromCorrectionTimeFrame == PERIOD_H4
                || (fromCurrentTimeFrame == PERIOD_M15 && fromCorrectionTimeFrame == PERIOD_H1);
        }

        return (fromCurrentTimeFrame == PERIOD_M5 || fromCurrentTimeFrame == PERIOD_M1)
            && (fromCorrectionTimeFrame == PERIOD_D1 || fromCorrectionTimeFrame == PERIOD_H4 || fromCorrectionTimeFrame == PERIOD_H1
                || fromCorrectionTimeFrame == PERIOD_M15);
    }
};

#endif // MSTNG_ALERT_CORRECTION_TIME_FRAME_MQH

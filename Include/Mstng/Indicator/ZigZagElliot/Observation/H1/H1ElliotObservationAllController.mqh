//+------------------------------------------------------------------+
//|                             H1ElliotObservationAllController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_ZZE_H1_OBSERVATION_ALL_CONTROLLER_MQH
#define MSTNG_ZZE_H1_OBSERVATION_ALL_CONTROLLER_MQH

#include <Mstng\Indicator\ZigZagElliot\Observation\ElliotObservationAllControllerBase.mqh>

/**
 * 全28通貨のH1観測の入口。既存の基準足指定にも対応する。
 */
class H1ElliotObservationAllController : public ElliotObservationAllControllerBase {
public:
    /**
     * 省略時はH1の固定観測Profileを使用する。
     */
    H1ElliotObservationAllController(const ENUM_TIMEFRAMES fromAnchorTimeFrame = PERIOD_H1)
        : ElliotObservationAllControllerBase(fromAnchorTimeFrame) {
    }
};

#endif // MSTNG_ZZE_H1_OBSERVATION_ALL_CONTROLLER_MQH

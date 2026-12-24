//+------------------------------------------------------------------+
//|                              ZigZagElliotEaControllerFactory.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_EA_CONTROLLER_FACTORY_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_EA_CONTROLLER_FACTORY_MQH

#include <Mstng\ExpertAdvisor\ZigZagElliotEa\ZigZagElliotEaController.mqh>
#include <Mstng\ExpertAdvisor\ZigZagElliotEa\ZigZagElliotEaFrames.mqh>
#include <Mstng\ExpertAdvisor\ZigZagElliotEa\ZigZagElliotEaIntradayAll.mqh>

/**
 * 対象通貨とチャート時間足から起動する戦略を1つ選ぶ。
 * 未対応足を他の売買戦略で代用しない。
 */
class ZigZagElliotEaControllerFactory {
public:
    /**
     * チャートの基準足で新規判定をサポートするか返す。
     */
    static bool supported(const ENUM_TIMEFRAMES fromPeriod) {
        return ZigZagElliotEaPeriods::indexOf(fromPeriod) >= 0;
    }

    /**
     * 生成したControllerの終了・解放は呼び出し元が担当する。
     */
    static IZigZagElliotEaController *create(const ENUM_TIMEFRAMES fromPeriod, const ZigZagElliotEaScope fromScope) {
        int index = ZigZagElliotEaPeriods::indexOf(fromPeriod);
        if (fromScope == ZIGZAG_ELLIOT_ALL_SYMBOLS) {
            if (index == zigZagEaM5) {
                return new ZigZagElliotEaAll<ZigZagElliotEaIntradayAll<ZigZagElliotEaM5, M5EaOperationLogger> >();
            }

            if (index == zigZagEaM15) {
                return new ZigZagElliotEaAll<ZigZagElliotEaIntradayAll<ZigZagElliotEaM15, M15EaOperationLogger> >();
            }

            if (index == zigZagEaH1) {
                return new ZigZagElliotEaAll<ZigZagElliotEaH1All>();
            }
        }

        if (fromScope == ZIGZAG_ELLIOT_CHART_SYMBOL) {
            if (index == zigZagEaM5) {
                return new ZigZagElliotEaSingle<ZigZagElliotEaM5>();
            }

            if (index == zigZagEaM15) {
                return new ZigZagElliotEaSingle<ZigZagElliotEaM15>();
            }

            if (index == zigZagEaH1) {
                return new ZigZagElliotEaSingle<ZigZagElliotEaH1>();
            }
        }

        return NULL;
    }

    /**
     * 生成したControllerを初期化途中も含めて終了し、所有元の参照をクリアする。
     */
    static void release(IZigZagElliotEaController *&fromController, const int fromReason) {
        if (fromController == NULL) {
            return;
        }

        fromController.shutdown(fromReason);
        delete fromController;
        fromController = NULL;
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_EA_CONTROLLER_FACTORY_MQH

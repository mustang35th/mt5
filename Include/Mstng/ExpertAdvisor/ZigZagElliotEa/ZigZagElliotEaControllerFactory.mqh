//+------------------------------------------------------------------+
//|                              ZigZagElliotEaControllerFactory.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_EA_CONTROLLER_FACTORY_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_EA_CONTROLLER_FACTORY_MQH

#include <Mstng\ExpertAdvisor\ZigZagElliotEa\Controller\ZigZagElliotEaAll.mqh>
#include <Mstng\ExpertAdvisor\ZigZagElliotEa\Controller\ZigZagElliotEaController.mqh>
#include <Mstng\ExpertAdvisor\ZigZagElliotEa\Controller\ZigZagElliotEaH1All.mqh>
#include <Mstng\ExpertAdvisor\ZigZagElliotEa\Controller\ZigZagElliotEaSingle.mqh>
#include <Mstng\ExpertAdvisor\ZigZagElliotEa\ZigZagElliotEaFrames.mqh>
#include <Mstng\ExpertAdvisor\ZigZagElliotEa\ZigZagElliotEaIntradayAll.mqh>
#include <Mstng\ExpertAdvisor\ZigZagElliotEa\ZigZagElliotEaPeriods.mqh>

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
        if (fromScope != ZIGZAG_ELLIOT_CHART_SYMBOL && fromScope != ZIGZAG_ELLIOT_ALL_SYMBOLS) {
            return NULL;
        }

        switch (ZigZagElliotEaPeriods::indexOf(fromPeriod)) {
            case zigZagEaM5:
                return createM5(fromScope);
            case zigZagEaM15:
                return createM15(fromScope);
            case zigZagEaH1:
                return createH1(fromScope);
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

private:
    /**
     * M5の運用範囲に対応するControllerを生成する。
     */
    static IZigZagElliotEaController *createM5(const ZigZagElliotEaScope fromScope) {
        if (fromScope == ZIGZAG_ELLIOT_ALL_SYMBOLS) {
            return new ZigZagElliotEaAll<ZigZagElliotEaIntradayAll<ZigZagElliotEaM5, M5EaOperationLogger> >();
        }

        return new ZigZagElliotEaSingle<ZigZagElliotEaM5>();
    }

    /**
     * M15の運用範囲に対応するControllerを生成する。
     */
    static IZigZagElliotEaController *createM15(const ZigZagElliotEaScope fromScope) {
        if (fromScope == ZIGZAG_ELLIOT_ALL_SYMBOLS) {
            return new ZigZagElliotEaAll<ZigZagElliotEaIntradayAll<ZigZagElliotEaM15, M15EaOperationLogger> >();
        }

        return new ZigZagElliotEaSingle<ZigZagElliotEaM15>();
    }

    /**
     * H1の運用範囲に対応するControllerを生成する。
     */
    static IZigZagElliotEaController *createH1(const ZigZagElliotEaScope fromScope) {
        if (fromScope == ZIGZAG_ELLIOT_ALL_SYMBOLS) {
            return new ZigZagElliotEaAll<ZigZagElliotEaH1All>();
        }

        return new ZigZagElliotEaSingle<ZigZagElliotEaH1>();
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_EA_CONTROLLER_FACTORY_MQH

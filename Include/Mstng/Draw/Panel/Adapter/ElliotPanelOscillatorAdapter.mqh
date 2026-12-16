//+------------------------------------------------------------------+
//|                                 ElliotPanelOscillatorAdapter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PANEL_OSCILLATOR_ADAPTER_MQH
#define MSTNG_ELLIOT_PANEL_OSCILLATOR_ADAPTER_MQH

#include <Mstng\Draw\Panel\Table\ElliotTableRowData.mqh>

/**
 * 波動パネルの現在・保存アラート・保存観測の指標値と取得状態を表示行へ設定する。
 */
class ElliotPanelOscillatorAdapter {
public:
    /**
     * EMA200の売買判定を不明値も含めて転記する。
     */
    static void fillEma200(const int fromBuy, const int fromSell, ElliotTableRowData &fromRow) {
        fromRow.isEma200Buy = fromBuy;
        fromRow.isEma200Sell = fromSell;
    }

    /**
     * GMMAのトレンドと交差後の本数を、個別の取得状態とともに転記する。
     */
    static void fillGmma(const int fromTrendCount, const bool fromHasTrend,
            const int fromCrossCount, const bool fromHasCross, ElliotTableRowData &fromRow) {
        fromRow.gmmaTrendCount = fromTrendCount;
        fromRow.hasGmmaTrendCount = fromHasTrend;
        fromRow.gmmaCrossCount = fromCrossCount;
        fromRow.hasGmmaCrossCount = fromHasCross;
    }

    /**
     * 値動きの判定と活動度を転記し、ゼロと未取得を区別する。
     */
    static void fillMovement(const int fromValid, const int fromLevel, const double fromRatio,
            const bool fromHasRatio, ElliotTableRowData &fromRow) {
        fromRow.isPriceMovementValid = fromValid;
        fromRow.priceMovementLevel = fromLevel;
        fromRow.priceMovementActivityRatio = fromRatio;
        fromRow.hasPriceMovementActivityRatio = fromHasRatio;
    }
};

#endif

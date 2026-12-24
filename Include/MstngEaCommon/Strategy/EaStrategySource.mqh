//+------------------------------------------------------------------+
//|                                             EaStrategySource.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_STRATEGY_EASTRATEGYSOURCE_MQH
#define MSTNGEACOMMON_STRATEGY_EASTRATEGYSOURCE_MQH

#include <Mstng\Elliot\ElliotAll.mqh>

/**
 * 元分析の基準点と判定時の気配値を3時間足のスナップショットへ同じ形式で記録する。
 * 時間足ごとの分析成立条件と補正採用後のSL基準点は呼び出し側で扱う。
 */
class EaStrategySource {
public:
    /**
     * 分析済みの対象足から第2ポイントを取得し、価格検証後にまとめて反映する。
     */
    template<typename Snapshot>
    static bool capture(ElliotAll *fromElliotAll, Elliot *fromCurrent, Snapshot &fromSnapshot) {
        ZigZagPoint *pivot = fromCurrent.getLatestPoint2();
        if (pivot == NULL || pivot.barTime <= 0) {
            return false;
        }

        if (!MathIsValidNumber(fromElliotAll.todayRate.spread)
                || fromElliotAll.todayRate.spread < 0.0
                || !MathIsValidNumber(fromElliotAll.todayRate.bid)
                || !MathIsValidNumber(fromElliotAll.todayRate.ask)
                || fromElliotAll.todayRate.bid <= 0.0
                || fromElliotAll.todayRate.ask < fromElliotAll.todayRate.bid
                || fromElliotAll.todayRate.ask == EMPTY_VALUE) {
            fromSnapshot.reasonCode = "PRICE_UNAVAILABLE";

            return false;
        }

        fromSnapshot.isBuy = fromCurrent.isBuy;
        fromSnapshot.signalSide = direction(fromSnapshot.isBuy);
        fromSnapshot.signalReferenceTime = pivot.barTime;
        fromSnapshot.signalReferencePrice = pivot.rate;
        fromSnapshot.signalReferenceIsHigh = pivot.isPeak;
        fromSnapshot.spreadPips = fromElliotAll.todayRate.spread;
        fromSnapshot.bid = fromElliotAll.todayRate.bid;
        fromSnapshot.ask = fromElliotAll.todayRate.ask;

        return true;
    }

    /**
     * 方向を監査用文字列へ変換する。
     */
    static string direction(const bool fromIsBuy) {
        if (fromIsBuy) {
            return "BUY";
        }

        return "SELL";
    }
};

#endif // MSTNGEACOMMON_STRATEGY_EASTRATEGYSOURCE_MQH

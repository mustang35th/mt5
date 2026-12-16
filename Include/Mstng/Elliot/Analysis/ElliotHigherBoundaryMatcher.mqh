//+------------------------------------------------------------------+
//|                                  ElliotHigherBoundaryMatcher.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_ELLIOT_HIGHER_BOUNDARY_MATCHER_MQH
#define MSTNG_ELLIOT_HIGHER_BOUNDARY_MATCHER_MQH

#include <Arrays\ArrayObj.mqh>
#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Elliot\ZigZag\ZigZagPoint.mqh>

/**
 * 上位足境界に対応する下位足ポイントを判定するクラス。
 *
 * 親レートとの一致を優先し、一致候補がなければ期間内の極値を採用する。
 * ポイントの変更・所有や境界ペアの選択は行わない。
 */
class ElliotHigherBoundaryMatcher {
public:
    /**
     * 下位足ポイントが上位足境界と一致するか判定する。
     *
     * 上位足レートと一致する候補を優先する。一致候補がない場合は、
     * 上位足バー内にある同じ山谷種別の下位足候補から極値を採用する。
     *
     * @param fromMarketContext 期待するシンボルと時間足
     * @param fromPoint 下位足ポイント
     * @param fromHigherPoint 上位足境界
     * @param fromBoundaryRate 採用する境界レート
     * @return シンボル、山谷、所属時間およびレートが一致する場合true
     */
    bool isBoundaryPoint(
        MarketContext &fromMarketContext,
        ZigZagPoint *fromPoint,
        ZigZagPoint &fromHigherPoint,
        const double fromBoundaryRate
    ) {
        if (!this.isBoundaryCandidate(
                fromMarketContext,
                fromPoint,
                fromHigherPoint
            )) {
            return false;
        }

        return NormalizeDouble(
            fromPoint.rate,
            fromMarketContext.digits
        ) == fromBoundaryRate;
    }

    /**
     * 上位足境界に採用する下位足候補レートを取得する。
     *
     * 親レートと一致する候補があればそのレートを返す。一致候補が
     * なければ、山は最高値、谷は最安値となる候補レートを返す。
     *
     * @param fromMarketContext 期待するシンボルと時間足
     * @param fromRawPointList 抽出済み下位足ポイント一覧
     * @param fromHigherPoint 上位足境界
     * @param toBoundaryRate 採用する境界レート
     * @return 同じ山谷種別の期間内候補が存在する場合true
     */
    bool getBoundaryRate(
        MarketContext &fromMarketContext,
        CArrayObj &fromRawPointList,
        ZigZagPoint &fromHigherPoint,
        double &toBoundaryRate
    ) {
        double higherRate = NormalizeDouble(
            fromHigherPoint.rate,
            fromMarketContext.digits
        );
        bool hasExactRateCandidate = false;
        bool hasExtremeRate = false;
        double extremeRate = 0;

        for (int i = 0; i < fromRawPointList.Total(); i++) {
            ZigZagPoint *point = fromRawPointList.At(i);

            if (!this.isBoundaryCandidate(
                    fromMarketContext,
                    point,
                    fromHigherPoint
                )) {
                continue;
            }

            double rate = NormalizeDouble(
                point.rate,
                fromMarketContext.digits
            );

            if (rate == higherRate) {
                hasExactRateCandidate = true;
            }

            if (!hasExtremeRate
                    || (fromHigherPoint.isPeak && rate > extremeRate)
                    || (!fromHigherPoint.isPeak && rate < extremeRate)) {
                extremeRate = rate;
                hasExtremeRate = true;
            }
        }

        if (hasExactRateCandidate) {
            toBoundaryRate = higherRate;

            return true;
        }

        if (!hasExtremeRate) {
            return false;
        }

        toBoundaryRate = extremeRate;

        return true;
    }

private:
    /**
     * 下位足ポイントが上位足境界の基本候補か判定する。
     *
     * @param fromMarketContext 期待するシンボルと時間足
     * @param fromPoint 下位足ポイント
     * @param fromHigherPoint 上位足境界
     * @return シンボル、山谷および半開時間範囲が一致する場合true
     */
    bool isBoundaryCandidate(
        MarketContext &fromMarketContext,
        ZigZagPoint *fromPoint,
        ZigZagPoint &fromHigherPoint
    ) {
        if (CheckPointer(fromPoint) == POINTER_INVALID) {
            return false;
        }

        if (fromPoint.marketContext.symbolName
                    != fromMarketContext.symbolName
                || fromPoint.marketContext.symbolName
                    != fromHigherPoint.marketContext.symbolName
                || fromPoint.isPeak != fromHigherPoint.isPeak) {
            return false;
        }

        return fromHigherPoint.barTime <= fromPoint.barTime
            && fromPoint.barTime < fromHigherPoint.barTimeNext;
    }

};

#endif

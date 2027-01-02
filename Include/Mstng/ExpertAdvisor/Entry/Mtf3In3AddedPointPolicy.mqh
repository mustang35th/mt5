//+------------------------------------------------------------------+
//|                                      Mtf3In3AddedPointPolicy.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_MTF3_IN3_ADDED_POINT_POLICY_MQH
#define MSTNG_MTF3_IN3_ADDED_POINT_POLICY_MQH

#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\Elliot\ElliotTimeFrameRange.mqh>

/**
 * 判定足自身を除き、採用分析のD1から直上足までの最新ZigZag追加点を数える。
 * 方向補正の足数やパネルの表示行数には依存しない。
 */
class Mtf3In3AddedPointPolicy {
public:
    /**
     * @return 追加点のある上位足の数。必要な分析・ポイントが欠けている場合は-1。
     */
    static int countHigher(ElliotAll *fromAnalysis) {
        if (fromAnalysis == NULL) {
            return -1;
        }

        int first = ElliotTimeFrameRange::indexOf(PERIOD_D1);
        int current = ElliotTimeFrameRange::indexOf(fromAnalysis.marketContext.timeFrame);
        if (first < 0 || current <= first) {
            return -1;
        }

        int count = 0;
        for (int i = first; i < current; i++) {
            Elliot *higher = fromAnalysis.getElliot(ElliotTimeFrameRange::at(i));
            if (higher == NULL) {
                return -1;
            }

            ZigZagPoint *point = higher.getLatestPoint();
            if (point == NULL) {
                return -1;
            }

            if (point.isAddedPoint) {
                count++;
            }
        }

        return count;
    }

    /**
     * 上限を設定しない呼出元では上位足を参照しない。
     */
    static bool allows(ElliotAll *fromSelected, const int fromLimit) {
        if (fromLimit < 0) {
            return true;
        }

        int count = countHigher(fromSelected);

        return count >= 0 && count <= fromLimit;
    }
};

#endif // MSTNG_MTF3_IN3_ADDED_POINT_POLICY_MQH

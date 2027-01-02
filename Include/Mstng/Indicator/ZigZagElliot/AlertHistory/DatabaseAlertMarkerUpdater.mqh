//+------------------------------------------------------------------+
//|                                   DatabaseAlertMarkerUpdater.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_ALERT_MARKER_UPDATER_MQH
#define MSTNG_DATABASE_ALERT_MARKER_UPDATER_MQH

#include <Mstng\Indicator\ZigZagElliotAlertHistory\ZigZagElliotAlertHistoryData.mqh>

/**
 * 保存DBアラートの時刻順配列に取得分を反映し、描画用の件数を集計する。
 * 取得失敗時の表示判断・差分位置の確定は呼出側で行う。
 */
class DatabaseAlertMarkerUpdater {
public:
    /**
     * 読み直す開始時刻より前だけを保持し、同時刻以降を取得結果で置き換える。
     * 入力は時刻・ID順。M1の同一シグナル置換と直近行の削除も反映する。
     */
    static bool mergeMarkerChanges(ZigZagElliotAlertHistoryMarker &fromCurrent[],
            const ZigZagElliotAlertHistoryMarker &fromMarkers[], const datetime fromReadStart) {
        int retainedCount = 0;
        if (fromReadStart > 0) {
            while (retainedCount < ArraySize(fromCurrent)
                    && fromCurrent[retainedCount].barTime < fromReadStart) {
                retainedCount++;
            }
        }

        int count = ArraySize(fromMarkers);
        if (ArrayResize(fromCurrent, retainedCount + count) != retainedCount + count) {
            return false;
        }

        for (int i = 0; i < count; i++) {
            fromCurrent[retainedCount + i] = fromMarkers[i];
        }

        return true;
    }

    /**
     * 可視範囲内に残る行と、重ならない片端の追加行を時刻順に連結する。
     */
    static bool mergeVisible(ZigZagElliotAlertHistoryMarker &fromCurrent[],
            const ZigZagElliotAlertHistoryMarker &fromEdge[], const datetime fromStart,
            const datetime fromEnd, const bool fromPrepend) {
        int count = ArraySize(fromCurrent);
        int first = 0;
        while (first < count && fromCurrent[first].barTime < fromStart) {
            first++;
        }

        while (count > first && fromCurrent[count - 1].barTime >= fromEnd) {
            count--;
        }

        int kept = count - first;
        int added = ArraySize(fromEdge);
        if (first > 0) {
            for (int i = 0; i < kept; i++) {
                fromCurrent[i] = fromCurrent[first + i];
            }
        }

        if (ArrayResize(fromCurrent, kept + added) != kept + added) {
            return false;
        }

        int offset = kept;
        if (fromPrepend) {
            offset = 0;
            for (int i = kept - 1; i >= 0; i--) {
                fromCurrent[added + i] = fromCurrent[i];
            }
        }

        for (int i = 0; i < added; i++) {
            fromCurrent[offset + i] = fromEdge[i];
        }

        return true;
    }

    /**
     * 反映済みの配列から表示値不足の件数を求める。
     */
    static int countUnavailableMarkers(const ZigZagElliotAlertHistoryMarker &fromMarkers[]) {
        int unavailableCount = 0;
        for (int i = 0; i < ArraySize(fromMarkers); i++) {
            if (!fromMarkers[i].available) {
                unavailableCount++;
            }
        }

        return unavailableCount;
    }
};

#endif // MSTNG_DATABASE_ALERT_MARKER_UPDATER_MQH

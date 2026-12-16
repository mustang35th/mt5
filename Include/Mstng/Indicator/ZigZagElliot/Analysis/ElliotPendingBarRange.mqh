//+------------------------------------------------------------------+
//|                                        ElliotPendingBarRange.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PENDING_BAR_RANGE_MQH
#define MSTNG_ELLIOT_PENDING_BAR_RANGE_MQH

/**
 * チャート時刻配列から実在する未処理足の本数と、現在足を除く中間足の範囲を求める。
 * 未処理本数は呼び出し側のキャッシュを使い、範囲の確認時に再検索しない。
 */
class ElliotPendingBarRange {
public:
    /**
     * 最新足を0として、入力配列の向きに合わせて時刻を取得する。
     */
    static datetime timeAt(const datetime &fromTimes[], const int fromShift) {
        if (ArrayGetAsSeries(fromTimes)) {
            return fromTimes[fromShift];
        }

        return fromTimes[ArraySize(fromTimes) - 1 - fromShift];
    }

    /**
     * 休場を本数に含めないよう処理済み足の位置を検索する。履歴に無い場合は推定しない。
     */
    static int countPending(const datetime &fromTimes[], const datetime fromProcessed) {
        if (fromProcessed <= 0 || ArraySize(fromTimes) == 0) {
            return -1;
        }

        if (timeAt(fromTimes, 0) == fromProcessed) {
            return 0;
        }

        int left = 1;
        int right = ArraySize(fromTimes) - 1;
        while (left <= right) {
            int middle = left + (right - left) / 2;
            datetime bar = timeAt(fromTimes, middle);
            if (bar == fromProcessed) {
                return middle;
            }

            if (bar > fromProcessed) {
                left = middle + 1;
            } else {
                right = middle - 1;
            }
        }

        return -1;
    }

    /**
     * 処理済み足と現在足の両端が一致する場合に中間足の先頭・末尾を返す。
     * 履歴不足や時刻の不整合がある場合は出力を変更しない。
     */
    static bool resolveSkipped(const datetime &fromTimes[], const datetime fromPrevious,
            const datetime fromCurrent, const int fromPending, datetime &firstSkipped, datetime &lastSkipped) {
        if (fromPending < 2 || fromPending >= ArraySize(fromTimes)
                || timeAt(fromTimes, 0) != fromCurrent || timeAt(fromTimes, fromPending) != fromPrevious) {
            return false;
        }

        datetime first = timeAt(fromTimes, fromPending - 1);
        datetime last = timeAt(fromTimes, 1);
        if (first <= fromPrevious || first > last || last >= fromCurrent) {
            return false;
        }

        firstSkipped = first;
        lastSkipped = last;

        return true;
    }
};

#endif // MSTNG_ELLIOT_PENDING_BAR_RANGE_MQH

//+------------------------------------------------------------------+
//|                              CurrencyStrengthRankBuffersBase.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_RANK_BUFFERS_BASE_MQH
#define MSTNG_CURRENCY_STRENGTH_RANK_BUFFERS_BASE_MQH

#include <Mstng\Strength\Rank\CurrencyStrengthHistoryTime.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankValidator.mqh>

/**
 * 時系列順の順位バッファで、更新・失効する足だけを走査する。
 */
class CurrencyStrengthRankBuffersBase {
public:
    /**
     * 各画面の初期値と表示形式で全期間を描画する。
     */
    virtual void fillAllBuffers(const int fromRatesTotal, const datetime &fromTime[],
            const datetime fromDisplayStartM5BarTime, const datetime fromTargetM5BarTime) = 0;

    /**
     * 新規または再計算対象バーの表示値を設定する。
     *
     * @param fromRatesTotal チャートバー総数。
     * @param fromPreviousCalculated 前回計算済みバー数。
     * @param fromTime チャートバー時刻配列。
     * @param fromDisplayStartM5BarTime 表示開始M5時刻。
     * @param fromTargetM5BarTime 表示終端M5時刻。
     * @return 先頭から更新した件数。表示期限切れでクリアしたバーを含む。
     */
    int fillNewBars(
        const int fromRatesTotal,
        const int fromPreviousCalculated,
        const datetime &fromTime[],
        const datetime fromDisplayStartM5BarTime,
        const datetime fromTargetM5BarTime
    ) {
        int calculationCount = fromRatesTotal - fromPreviousCalculated + 1;

        if (calculationCount < 1) {
            calculationCount = 1;
        }

        if (calculationCount > fromRatesTotal) {
            calculationCount = fromRatesTotal;
        }

        datetime cachedM5BarTime = 0;
        int cachedBufferIndex = -1;
        int cachedPointIndex = -1;

        int seconds = getM5Seconds();
        for (int i = 0; i < calculationCount; i++) {
            datetime barM5Time = CurrencyStrengthHistoryTime::floorToM5(fromTime[i], seconds);

            if (barM5Time < fromDisplayStartM5BarTime) {
                clearBufferValues(i);

                continue;
            }

            setCachedBufferValues(
                i, barM5Time, fromTargetM5BarTime, cachedM5BarTime, cachedBufferIndex,
                cachedPointIndex
            );
        }

        return calculationCount;
    }

    /**
     * DB再取得で変更された範囲のうち、先頭の更新済みバーを除いて表示値を更新する。
     *
     * @param fromRatesTotal チャートバー総数。
     * @param fromTime チャートバー時刻配列。
     * @param fromChangedStartM5BarTime 変更範囲開始M5時刻。
     * @param fromDisplayStartM5BarTime 表示開始M5時刻。
     * @param fromTargetM5BarTime 表示終端M5時刻。
     * @param fromStartBufferIndex 更新開始位置。新規足の更新済み件数を指定する。
     */
    void fillChangedBuffers(
        const int fromRatesTotal,
        const datetime &fromTime[],
        const datetime fromChangedStartM5BarTime,
        const datetime fromDisplayStartM5BarTime,
        const datetime fromTargetM5BarTime,
        const int fromStartBufferIndex = 0
    ) {
        datetime cachedM5BarTime = 0;
        int cachedBufferIndex = -1;
        int cachedPointIndex = -1;

        int seconds = getM5Seconds();
        for (int i = fromStartBufferIndex; i < fromRatesTotal; i++) {
            datetime barM5Time = CurrencyStrengthHistoryTime::floorToM5(fromTime[i], seconds);

            if (barM5Time < fromChangedStartM5BarTime
                    || barM5Time < fromDisplayStartM5BarTime) {
                break;
            }

            setCachedBufferValues(
                i, barM5Time, fromTargetM5BarTime, cachedM5BarTime, cachedBufferIndex,
                cachedPointIndex
            );
        }
    }

    /**
     * 表示期間から外れたバーを空値へ戻す。
     *
     * @param fromRatesTotal チャートバー総数。
     * @param fromTime チャートバー時刻配列。
     * @param fromPreviousStartM5BarTime 前回表示開始M5時刻。
     * @param fromDisplayStartM5BarTime 現在表示開始M5時刻。
     */
    void clearExpiredBuffers(
        const int fromRatesTotal,
        const datetime &fromTime[],
        const datetime fromPreviousStartM5BarTime,
        const datetime fromDisplayStartM5BarTime
    ) {
        if (fromPreviousStartM5BarTime <= 0
                || fromDisplayStartM5BarTime <= fromPreviousStartM5BarTime) {
            return;
        }

        int boundaryIndex = iBarShift(
            _Symbol,
            _Period,
            fromDisplayStartM5BarTime,
            false
        );

        if (boundaryIndex < 0) {
            return;
        }

        int seconds = getM5Seconds();
        for (int i = boundaryIndex; i < fromRatesTotal; i++) {
            datetime barM5Time = CurrencyStrengthHistoryTime::floorToM5(fromTime[i], seconds);

            if (barM5Time < fromPreviousStartM5BarTime) {
                break;
            }

            if (barM5Time < fromDisplayStartM5BarTime) {
                clearBufferValues(i);
            }
        }
    }

protected:
    /**
     * DB順位を1位が上になる表示位置へ変換する。
     *
     * @param fromRank DB順位。
     * @return 1位を-1、8位を-8とした表示位置。無効時は空値。
     */
    double getDisplayRankValue(const int fromRank) {
        if (!CurrencyStrengthRankValidator::isValidRank(fromRank)) {
            return EMPTY_VALUE;
        }

        return (double)(0 - fromRank);
    }

    /**
     * DB順位をデータウィンドウ用の実順位へ変換する。
     *
     * @param fromRank DB順位。
     * @return 1から8の実順位。無効時は空値。
     */
    double getActualRankValue(const int fromRank) {
        if (!CurrencyStrengthRankValidator::isValidRank(fromRank)) {
            return EMPTY_VALUE;
        }

        return (double)fromRank;
    }

    /**
     * 初期化済みの集計間隔を返す。
     */
    virtual int getM5Seconds() = 0;

    /**
     * 表示種別ごとの非表示値を設定する。
     */
    virtual void clearBufferValues(const int fromBufferIndex) = 0;

    /**
     * 順位履歴を検索し、画面ごとのバッファに反映する。
     */
    virtual void setBufferValues(const int fromBufferIndex, const datetime fromBarM5Time,
            const datetime fromTargetM5BarTime, int &fromCachedPointIndex) = 0;

    /**
     * 計算済みのバッファを画面ごとの形式で複製する。
     */
    virtual void copyBufferValues(const int fromBufferIndex, const int fromCachedBufferIndex) = 0;

private:
    /**
     * 同じ更新内で連続するM5足の値だけを再利用し、検索位置は次の足へ引き継ぐ。
     */
    void setCachedBufferValues(
        const int fromBufferIndex,
        const datetime fromBarM5Time,
        const datetime fromTargetM5BarTime,
        datetime &fromCachedM5BarTime,
        int &fromCachedBufferIndex,
        int &fromCachedPointIndex
    ) {
        if (fromCachedBufferIndex < 0 || fromCachedM5BarTime != fromBarM5Time) {
            setBufferValues(
                fromBufferIndex, fromBarM5Time, fromTargetM5BarTime, fromCachedPointIndex
            );
            fromCachedM5BarTime = fromBarM5Time;
            fromCachedBufferIndex = fromBufferIndex;

            return;
        }

        copyBufferValues(fromBufferIndex, fromCachedBufferIndex);
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_RANK_BUFFERS_BASE_MQH

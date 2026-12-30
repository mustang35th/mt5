//+------------------------------------------------------------------+
//|                                           WaveDrawInputCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_WAVE_DRAW_INPUT_CACHE_MQH
#define MSTNG_WAVE_DRAW_INPUT_CACHE_MQH

#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Draw\Wave\ElliotWaveFrameLayout.mqh>
#include <Mstng\Draw\Wave\Label\ElliotWaveLabelTextCache.mqh>

/**
 * 波動ラベル・主線・上位足の元の線を照合する。分析結果への参照は保持しない。
 */
struct WaveDrawInputPoint {
    /** 価格・時刻・波番号・親情報の算出に使う表示値。 */
    ElliotWaveLabelText label;

    /** 表示対象の時間足。 */
    ENUM_TIMEFRAMES frame;

    /** 所属する波動の位置。 */
    int waveIndex;

    /** 同一波動に含まれる点数。 */
    int count;

    /** 上位足の元の線か。 */
    bool original;

    /** 確定状態。 */
    bool confirmed;

    /** 副次波の番号。 */
    int subIndex;

    /** 修正点か。 */
    bool corrected;

    /**
     * 同じ描画位置の入力が変化した場合だけ保存値を差し替える。
     */
    bool update(Wave *fromWave, ZigZagPoint *fromPoint, const int fromCount, const bool fromOriginal,
            const bool fromKnown) {
        string trend = "";
        if (fromPoint.parentWave != NULL) {
            trend = fromPoint.parentWave.trendLabel;
        }

        bool upper = fromWave.marketContext.timeFrame > _Period;
        if (fromKnown && this.frame == fromWave.marketContext.timeFrame && this.waveIndex == fromWave.index
                && this.confirmed == fromWave.isConfirmed && this.count == fromCount && this.original == fromOriginal
                && this.subIndex == fromPoint.subElliotIndex && this.corrected == fromPoint.isCorrect
                && this.label.matchesPlacement(fromPoint) && this.label.matchesText(fromPoint, upper, trend)) {
            return true;
        }

        this.frame = fromWave.marketContext.timeFrame;
        this.waveIndex = fromWave.index;
        this.confirmed = fromWave.isConfirmed;
        this.count = fromCount;
        this.original = fromOriginal;
        this.subIndex = fromPoint.subElliotIndex;
        this.corrected = fromPoint.isCorrect;
        this.label.capturePlacement(fromPoint);
        this.label.captureText(fromPoint, upper, trend);

        return false;
    }
};

/**
 * 背面チャートで通常分析が続いた場合に、表示対象の全点が一致した回だけ再利用候補にする。
 */
class WaveDrawInputCache {
public:
    /**
     * 別の表示元に切り替えた場合は次の通常分析で取り直す。
     */
    void invalidate() {
        this.count = 0;
    }

    /**
     * 前回の入力と比較しながら今回の値に更新する。未取得や上限超過時は通常描画へ戻す。
     */
    bool matchesAndCapture(ElliotAll *fromAll, const int fromHigherCount) {
        int previous = this.count;
        this.count = 0;
        Elliot *current = fromAll.elliotCurrent;
        if (current == NULL || current.currentOhlcBarTime <= 0 || fromAll.marketContext.symbolName != _Symbol
                || fromAll.marketContext.timeFrame != _Period) {
            DrawWorkload::recordCheck(waveInputContext);
            DrawWorkload::recordCheck(waveInputInvalid);

            return false;
        }

        // 1回の不一致につき主因を1つだけ計上する。照合と次回用の記録は従来どおり行う。
        bool sameBar = this.bar == current.currentOhlcBarTime;
        bool samePrice = this.high == current.currentOhlcInfo.high && this.low == current.currentOhlcInfo.low;
        bool same = previous > 0 && sameBar && samePrice;
        this.bar = current.currentOhlcBarTime;
        this.high = current.currentOhlcInfo.high;
        this.low = current.currentOhlcInfo.low;
        int position = 0;
        int higher = ElliotWaveFrameLayout::resolveHigherCount(fromAll, fromHigherCount);
        for (int i = 0; i <= higher; i++) {
            Elliot *frame = fromAll.getElliot(fromAll.marketContext.timeFrame, i);
            if (frame == NULL) {
                continue;
            }

            for (int j = 0; j < frame.waveList.Total(); j++) {
                Wave *wave = frame.waveList.At(j);
                if (wave == NULL || wave.marketContext.timeFrame != frame.marketContext.timeFrame) {
                    DrawWorkload::recordCheck(waveInputFrame);
                    DrawWorkload::recordCheck(waveInputInvalid);

                    return false;
                }

                // 描画順は配列順、オブジェクト名は波動番号。番号は各点の照合項目にも含む。
                if (wave.index != j) {
                    DrawWorkload::recordCheck(waveInputSparseIndex);
                }

                if (!this.capture(wave, wave.zigZagPointList, false, previous, position, same)) {
                    DrawWorkload::recordCheck(waveInputInvalid);

                    return false;
                }

                if (i == 1 && frame.marketContext.timeFrame != PERIOD_MN1
                        && !this.capture(wave, wave.orgZigZagPointList, true, previous, position, same)) {
                    DrawWorkload::recordCheck(waveInputInvalid);

                    return false;
                }
            }
        }

        this.count = position;
        if (previous == 0) {
            DrawWorkload::recordCheck(waveInputCold);
        } else if (!sameBar) {
            DrawWorkload::recordCheck(waveInputBar);
        } else if (!samePrice) {
            DrawWorkload::recordCheck(waveInputPrice);
        } else if (previous != position) {
            DrawWorkload::recordCheck(waveInputSize);
        } else if (!same) {
            DrawWorkload::recordCheck(waveInputPoint);
        }

        return same && previous == position;
    }

private:
    /** 表示順の入力。 */
    WaveDrawInputPoint points[];

    /** 前回の有効な点数。 */
    int count;

    /** 水平線の終端を決める現在足。 */
    datetime bar;

    /** 上位足の端点照合に影響する現在高値。 */
    double high;

    /** 上位足の端点照合に影響する現在安値。 */
    double low;

    /**
     * 波動の境界を含め、順序を変えずに点列を記録する。
     */
    bool capture(Wave *fromWave, CArrayObj &fromPoints, const bool fromOriginal, const int fromPrevious,
            int &toPosition, bool &toSame) {
        int total = fromPoints.Total();
        int required = toPosition + total;
        // 上位足に補正前の点がなければ原線は描かれない。通常点は必須で、原線の増減は
        // 次の通常点の種別または全体の点数の違いとして必ず検出する。
        if (fromOriginal && total == 0) {
            DrawWorkload::recordCheck(waveInputNoOriginal);

            return true;
        }

        if (total < 1) {
            DrawWorkload::recordCheck(waveInputEmpty);

            return false;
        }

        // 表示文字列とは別に、通常点と補正前の点を合わせた照合用の領域を必要時だけ拡張する。
        if (required > 2 * elliotLabelTextCapacity) {
            DrawWorkload::recordCheck(waveInputCapacity);

            return false;
        }

        if (required > ArraySize(this.points) && ArrayResize(this.points, required, 64) != required) {
            DrawWorkload::recordCheck(waveInputAllocation);

            return false;
        }

        for (int i = 0; i < total; i++) {
            ZigZagPoint *point = fromPoints.At(i);
            if (point == NULL) {
                DrawWorkload::recordCheck(waveInputNullPoint);

                return false;
            }

            if (!this.points[toPosition].update(fromWave, point, total, fromOriginal, toPosition < fromPrevious)) {
                toSame = false;
            }

            toPosition++;
        }

        return true;
    }
};

#endif // MSTNG_WAVE_DRAW_INPUT_CACHE_MQH

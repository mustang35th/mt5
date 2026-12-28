//+------------------------------------------------------------------+
//|                                           ElliotSegmentCache.mqh |
//|                                  Copyright 2025, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2025, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#include <Mstng\Elliot\WaveUtil.mqh>
#include <Mstng\Elliot\ZigZag\ZigZagPointUtil.mqh>

/**
 * 上位足で区切った過去区間の入力と再分析結果を所有する。
 * 保存したWaveを後続の再カウントや補正に直接渡さない。
 */
class ElliotSegmentSnapshot : public CObject {
public:
    /** 追加前の再分析結果。 */
    CArrayObj waves;

    /**
     * 複製時と同じ全項目を比較し、区間内の点の修正も検出する。
     */
    bool matches(MarketContext &fromContext, bool fromBuy, string fromLabel, bool fromMotive,
            bool fromUptrend, int fromRounds, CArrayObj &fromPoints) {
        if (this.waves.Total() == 0 || this.points.Total() != fromPoints.Total()
                || !this.sameContext(this.context, fromContext)
                || this.buy != fromBuy || this.label != fromLabel || this.motive != fromMotive
                || this.uptrend != fromUptrend || this.rounds != fromRounds) {
            return false;
        }

        for (int i = 0; i < fromPoints.Total(); i++) {
            ZigZagPoint *saved = this.points.At(i);
            ZigZagPoint *current = fromPoints.At(i);
            if (!this.samePoint(saved, current)) {
                return false;
            }
        }

        return true;
    }

    /**
     * 呼出元で追加が済んだWaveを引き取り、保存失敗時は次回再計算する。
     */
    void store(MarketContext &fromContext, bool fromBuy, string fromLabel, bool fromMotive,
            bool fromUptrend, int fromRounds, CArrayObj &fromPoints, CArrayObj &fromWaves) {
        this.waves.Clear();
        ZigZagPointUtil::copyZigZagPointList(fromPoints, this.points);
        if (this.points.Total() != fromPoints.Total() || !WaveUtil::takeWaveList(fromWaves, this.waves)) {
            this.points.Clear();

            return;
        }

        this.context = fromContext;
        this.buy = fromBuy;
        this.label = fromLabel;
        this.motive = fromMotive;
        this.uptrend = fromUptrend;
        this.rounds = fromRounds;
    }

private:
    /** 区間の入力点。 */
    CArrayObj points;

    /** 分析対象の銘柄と時間足。 */
    MarketContext context;

    /** 買い方向。 */
    bool buy;

    /** 売買ラベル。 */
    string label;

    /** 推進波かどうか。 */
    bool motive;

    /** 上昇区間かどうか。 */
    bool uptrend;

    /** 再分析の上限回数。 */
    int rounds;

    /**
     * 銘柄や時間足が切り替わった場合は再利用しない。
     */
    bool sameContext(MarketContext &fromLeft, MarketContext &fromRight) {
        return fromLeft.symbolName == fromRight.symbolName && fromLeft.timeFrame == fromRight.timeFrame
            && fromLeft.timeFrameLabel == fromRight.timeFrameLabel && fromLeft.digits == fromRight.digits;
    }

    /**
     * ZigZagPointの複製対象を比較する。親参照はWave追加時に再設定する。
     */
    bool samePoint(ZigZagPoint *fromLeft, ZigZagPoint *fromRight) {
        return fromLeft != NULL && fromRight != NULL
            && this.sameContext(fromLeft.marketContext, fromRight.marketContext)
            && fromLeft.rate == fromRight.rate
            && fromLeft.barIndex == fromRight.barIndex
            && fromLeft.barTime == fromRight.barTime
            && fromLeft.barTimeNext == fromRight.barTimeNext
            && fromLeft.waveBarsFromStart == fromRight.waveBarsFromStart
            && fromLeft.isPeak == fromRight.isPeak
            && fromLeft.isAddedPoint == fromRight.isAddedPoint
            && fromLeft.pipsDiff == fromRight.pipsDiff
            && fromLeft.fibonacciPercent == fromRight.fibonacciPercent
            && fromLeft.fiboDepthZone == fromRight.fiboDepthZone
            && fromLeft.fiboDepthZoneLabel == fromRight.fiboDepthZoneLabel
            && fromLeft.fibonacciExpansionPercent == fromRight.fibonacciExpansionPercent
            && fromLeft.elliotIndex == fromRight.elliotIndex
            && fromLeft.elliotLabel == fromRight.elliotLabel
            && fromLeft.isElliotAlphabet == fromRight.isElliotAlphabet
            && fromLeft.subElliotIndex == fromRight.subElliotIndex
            && fromLeft.subElliotLabel == fromRight.subElliotLabel
            && fromLeft.orgElliotIndex == fromRight.orgElliotIndex
            && fromLeft.orgElliotLabel == fromRight.orgElliotLabel
            && fromLeft.isCorrect == fromRight.isCorrect;
    }
};

/**
 * 時間足ごとに最大4区間を保持し、分析順で同じ位置だけを照合する。
 */
class ElliotSegmentCache {
public:
    /**
     * 新しい分析の先頭に戻す。
     */
    void begin() {
        this.cursor = 0;
    }

    /**
     * 確定足のみからなる短い区間に限定し、必要になった時だけ領域を確保する。
     */
    ElliotSegmentSnapshot *selectSegment(CArrayObj &fromPoints) {
        if (this.cursor >= 4 || fromPoints.Total() <= 2 || fromPoints.Total() > 64) {
            return NULL;
        }

        for (int i = 0; i < fromPoints.Total(); i++) {
            ZigZagPoint *point = fromPoints.At(i);
            if (point == NULL || point.barIndex <= 0) {
                return NULL;
            }
        }

        if (this.cursor == this.entries.Total()) {
            ElliotSegmentSnapshot *entry = new ElliotSegmentSnapshot();
            if (entry == NULL) {
                return NULL;
            }

            if (!this.entries.Add(entry)) {
                delete entry;

                return NULL;
            }
        }

        return this.entries.At(this.cursor++);
    }

private:
    /** この時間足が所有する区間一覧。 */
    CArrayObj entries;

    /** 次に比較する区間。 */
    int cursor;
};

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
 * 再分析の条件と複製した入力点をまとめて照合する。
 */
class ElliotSegmentKey {
public:
    /**
     * 複製時と同じ全項目を比較し、区間内の点の修正も検出する。
     */
    bool matchesInput(MarketContext &fromContext, bool fromBuy, string fromLabel, bool fromMotive,
            bool fromUptrend, int fromRounds, CArrayObj &fromPoints) {
        if (this.points.Total() != fromPoints.Total()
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
     * 比較用の独立した点列を作成し、すべての点が揃った場合だけ条件を保存する。
     */
    bool capture(MarketContext &fromContext, bool fromBuy, string fromLabel, bool fromMotive,
            bool fromUptrend, int fromRounds, CArrayObj &fromPoints) {
        ZigZagPointUtil::copyZigZagPointList(fromPoints, this.points);
        if (this.points.Total() != fromPoints.Total()) {
            return false;
        }

        this.context = fromContext;
        this.buy = fromBuy;
        this.label = fromLabel;
        this.motive = fromMotive;
        this.uptrend = fromUptrend;
        this.rounds = fromRounds;

        return true;
    }

    /**
     * 保存が完了しなかった区間の入力点を解放する。
     */
    void clear() {
        this.points.Clear();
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
 * 上位足で区切った区間の入力と再分析結果を所有する。
 * 保存したWaveを後続の再カウントや補正に直接渡さない。
 */
class ElliotSegmentSnapshot : public CObject {
public:
    /** 追加前の再分析結果。 */
    CArrayObj waves;

    /**
     * 再分析結果のある区間だけ入力を照合する。
     */
    bool matches(MarketContext &fromContext, bool fromBuy, string fromLabel, bool fromMotive,
            bool fromUptrend, int fromRounds, CArrayObj &fromPoints) {
        return this.waves.Total() > 0 && this.key.matchesInput(fromContext, fromBuy, fromLabel,
            fromMotive, fromUptrend, fromRounds, fromPoints);
    }

    /**
     * 呼出元で追加が済んだWaveを引き取り、保存失敗時は次回再計算する。
     */
    void store(MarketContext &fromContext, bool fromBuy, string fromLabel, bool fromMotive,
            bool fromUptrend, int fromRounds, CArrayObj &fromPoints, CArrayObj &fromWaves) {
        this.waves.Clear();
        if (!this.key.capture(fromContext, fromBuy, fromLabel, fromMotive, fromUptrend, fromRounds, fromPoints)
                || !WaveUtil::takeWaveList(fromWaves, this.waves)) {
            this.key.clear();
        }
    }

private:
    /** 保存したWaveに対応する入力条件。 */
    ElliotSegmentKey key;
};

/**
 * 最新1区間とは別に過去最大6区間、H1・H4では最大10区間の確定済み入力を保持する。
 */
class ElliotSegmentCache {
public:
    /**
     * 新しい分析の先頭に戻す。
     */
    void begin(const ENUM_TIMEFRAMES fromFrame = PERIOD_CURRENT) {
        this.cursor = 0;
        this.extended = fromFrame == PERIOD_H1 || fromFrame == PERIOD_H4;
    }

    /**
     * 最新区間は価格取得・一時補正後の点列を毎回照合し、過去区間と混用しない。
     * 形成中の足は先頭に限り許可する。欠損や範囲外の入力は通常分析へ戻す。
     */
    ElliotSegmentSnapshot *selectLatest(CArrayObj &fromPoints) {
        if (!this.acceptsPoints(fromPoints, true)) {
            return NULL;
        }

        return GetPointer(this.latest);
    }

    /**
     * 確定足のみからなる短い区間に限定し、必要になった時だけ領域を確保する。
     */
    ElliotSegmentSnapshot *selectSegment(CArrayObj &fromPoints) {
        const int regularSegments = 4;
        int extraSegments = 2;
        int extraPointLimit = 16;
        if (this.extended) {
            extraSegments = 6;
            extraPointLimit = 32;
        }

        if (this.cursor >= regularSegments + extraSegments
                || (this.cursor >= regularSegments && fromPoints.Total() > extraPointLimit)
                || !this.acceptsPoints(fromPoints, false)) {
            return NULL;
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

    /**
     * 同じ位置で不一致のときだけ、未使用の残り最大9区間を全項目で照合する。
     * 一致した区間を今回の位置へ移し、後続区間との重複利用を防ぐ。
     */
    ElliotSegmentSnapshot *findOtherSegment(MarketContext &fromContext, bool fromBuy, string fromLabel,
            bool fromMotive, bool fromUptrend, int fromRounds, CArrayObj &fromPoints) {
        if (this.cursor <= 0) {
            return NULL;
        }

        for (int i = this.cursor; i < this.entries.Total(); i++) {
            ElliotSegmentSnapshot *candidate = this.entries.At(i);
            if (candidate == NULL || !candidate.matches(fromContext, fromBuy, fromLabel,
                    fromMotive, fromUptrend, fromRounds, fromPoints)) {
                continue;
            }

            if (!this.entries.Shift(i, this.cursor - 1 - i)) {
                return NULL;
            }

            return candidate;
        }

        return NULL;
    }

private:
    /** この時間足が所有する区間一覧。 */
    CArrayObj entries;

    /** 最新区間専用。過去区間の位置検索には含めない。 */
    ElliotSegmentSnapshot latest;

    /** 次に比較する区間。 */
    int cursor;

    /** H1・H4でのみ短い確定区間の保持枠を増やす。 */
    bool extended;

    /**
     * 区間の点数と足位置を検査する。最新区間のみ先頭の形成中足を許し、時刻と価格も確認する。
     */
    bool acceptsPoints(CArrayObj &fromPoints, const bool fromLatest) {
        const int minPoints = 3;
        const int maxPoints = 64;
        int count = fromPoints.Total();
        if (count < minPoints || count > maxPoints) {
            return false;
        }

        for (int i = 0; i < count; i++) {
            ZigZagPoint *point = fromPoints.At(i);
            if (point == NULL || point.barIndex < 0 || (point.barIndex == 0 && (!fromLatest || i > 0))) {
                return false;
            }

            if (fromLatest && (point.barTime <= 0 || !MathIsValidNumber(point.rate))) {
                return false;
            }
        }

        return true;
    }
};

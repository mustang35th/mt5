//+------------------------------------------------------------------+
//|                                              ZigZagPriceData.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_ZIGZAG_PRICE_DATA_MQH
#define MSTNG_ELLIOT_ZIGZAG_PRICE_DATA_MQH

#include <Mstng\Common\MarketContext.mqh>

/**
 * 1回の時間足別波動分析で共有する価格系列。
 * M5観測では元波動と直後の方向補正で共有し、次の分析には持ち越さない。
 */
class ZigZagPriceData {
public:
    /**
     * 未取得状態で初期化する。
     */
    ZigZagPriceData() {
        this.clear();
    }

    /**
     * 前回の系列と取得状態を破棄する。
     */
    void clear() {
        ArrayFree(this.rates);
        this.loadedCount = 0;
        this.availableBars = 0;
        this.observation = false;
        this.requestedCount = 0;
        this.originalCount = 0;
        this.failure = "";
    }

    /**
     * 観測のOHLCを取得した時点の直近2足を、波動計算にも使う。
     */
    void beginObservation(const MqlRates &fromCurrent, const MqlRates &fromPrevious) {
        this.clear();
        this.observation = true;
        this.currentBar = fromCurrent;
        this.previousBar = fromPrevious;
    }

    /**
     * 元観測の波動計算に使用した価格が固定済みか返す。
     */
    bool isFrozen() {
        return this.observation && this.loadedCount > 0;
    }

    /**
     * 固定系列を参照できなかった理由を返す。
     */
    string getFailure() {
        return this.failure;
    }

    /**
     * 高値・安値・時刻を同時に取得する。正の部分取得は既存ZigZagと同様に許容する。
     * @return 有効な取得本数。失敗時は0。
     */
    int load(MarketContext &fromMarketContext, int fromCount) {
        if (this.isFrozen()) {
            this.failure = "";
            if (!this.matches(fromMarketContext) || !this.isCurrent()) {
                this.failure = "固定した価格系列の銘柄・時間足または履歴が変わりました。";

                return 0;
            }

            // 元分析が部分取得の場合も、同じ要求には同じ本数を返す。
            if (fromCount == this.requestedCount) {
                return this.originalCount;
            }

            if (!this.extendHistory(fromCount)) {
                return 0;
            }

            return fromCount;
        }

        if (!this.observation) {
            this.clear();
        }

        this.marketContext = fromMarketContext;
        if (fromCount <= 0 || !ArraySetAsSeries(this.rates, true)) {
            return 0;
        }

        datetime barTime = iTime(this.marketContext.symbolName, this.marketContext.timeFrame, 0);
        int copied = CopyRates(this.marketContext.symbolName, this.marketContext.timeFrame, 0, fromCount, this.rates);
        if (copied <= 0 || barTime <= 0) {
            this.clear();

            return 0;
        }

        if (this.observation) {
            if (copied < 2 || this.rates[0].time != this.currentBar.time
                    || this.rates[1].time != this.previousBar.time) {
                this.clear();

                return 0;
            }

            this.rates[0] = this.currentBar;
            this.rates[1] = this.previousBar;
            this.requestedCount = fromCount;
            this.originalCount = copied;
        }

        this.loadedCount = copied;
        this.availableBars = Bars(this.marketContext.symbolName, this.marketContext.timeFrame);
        if (this.rates[0].time != barTime || !this.isCurrent()) {
            this.clear();

            return 0;
        }

        for (int i = 0; i < copied; i++) {
            if (this.rates[i].time <= 0 || (i > 0 && this.rates[i].time >= this.rates[i - 1].time)) {
                this.clear();

                return 0;
            }
        }

        return copied;
    }

    /**
     * 共有対象の銘柄・時間足と一致するか確認する。
     */
    bool matches(MarketContext &fromMarketContext) {
        return this.loadedCount > 0 && this.marketContext.symbolName == fromMarketContext.symbolName
            && this.marketContext.timeFrame == fromMarketContext.timeFrame;
    }

    /**
     * 新足や履歴本数の変化でシフトが変わっていないか、処理の境界で確認する。
     */
    bool isCurrent() {
        return this.loadedCount > 0 && this.availableBars > 0
            && iTime(this.marketContext.symbolName, this.marketContext.timeFrame, 0) == this.rates[0].time
            && Bars(this.marketContext.symbolName, this.marketContext.timeFrame) == this.availableBars;
    }

    /**
     * 指定範囲が取得済み系列に収まるか確認する。
     */
    bool hasRange(int fromStart, int fromCount) {
        return fromStart >= 0 && fromCount > 0 && fromStart < this.loadedCount
            && fromCount <= this.loadedCount - fromStart;
    }

    /**
     * 上位足のポイント補正で不足した過去の確定足も同じ系列に連結する。
     */
    bool canCorrectRange(const int fromStart, const int fromCount) {
        if (!this.isFrozen() || this.hasRange(fromStart, fromCount)) {
            return true;
        }

        if (fromStart < 0 || fromCount <= 0 || fromStart > this.availableBars - fromCount) {
            this.failure = "上位足ポイントの補正区間が履歴の範囲外です。";

            return false;
        }

        return this.extendHistory(fromStart + fromCount);
    }

    /**
     * 最新足から指定本数分の高値・安値を一度の走査で各配列の向きに合わせて展開する。
     * @return コピー本数。範囲不足・確保失敗時は-1。
     */
    int copyHighLow(const int fromCount, double &fromHigh[], double &fromLow[]) {
        if (!this.hasRange(0, fromCount) || ArrayResize(fromHigh, fromCount) != fromCount
                || ArrayResize(fromLow, fromCount) != fromCount) {
            return -1;
        }

        bool highSeries = ArrayGetAsSeries(fromHigh);
        bool lowSeries = ArrayGetAsSeries(fromLow);
        for (int i = 0; i < fromCount; i++) {
            int highIndex = fromCount - 1 - i;
            int lowIndex = highIndex;
            if (highSeries) {
                highIndex = i;
            }
            if (lowSeries) {
                lowIndex = i;
            }

            fromHigh[highIndex] = this.rates[i].high;
            fromLow[lowIndex] = this.rates[i].low;
        }

        return fromCount;
    }

    /**
     * 共有系列から区間の最高値・最安値を直接探す。同値の場合は古い足を選ぶ。
     * @param fromRate 結果の価格。初期値を指定する場合は探索前の基準価格
     * @param fromUseInitialRate trueなら引数の基準価格、falseなら区間の先頭価格から比較する。
     * @return 極値のシフト。基準を満たす足がなければ開始シフト、範囲不足なら-1。
     */
    int findExtremum(const bool fromIsHigh, const int fromStart, const int fromCount,
            double &fromRate, const bool fromUseInitialRate = false) {
        if (!this.hasRange(fromStart, fromCount)) {
            return -1;
        }

        int position = fromStart;
        int first = fromStart;
        int end = fromStart + fromCount;
        if (!fromUseInitialRate) {
            if (fromIsHigh) {
                fromRate = this.rates[first].high;
            } else {
                fromRate = this.rates[first].low;
            }
            first++;
        }

        if (fromIsHigh) {
            for (int i = first; i < end; i++) {
                double rate = this.rates[i].high;
                if (rate >= fromRate) {
                    position = i;
                    fromRate = rate;
                }
            }
        } else {
            for (int i = first; i < end; i++) {
                double rate = this.rates[i].low;
                if (rate <= fromRate) {
                    position = i;
                    fromRate = rate;
                }
            }
        }

        return position;
    }

    /**
     * 共有系列を使用しないとき、価格を端末から取得してfindExtremumと同じ基準で探索する。
     * @param fromCopied エラー記録用の実際の取得本数
     * @return 極値のシフト。部分取得を含む取得失敗時は-1。
     */
    static int findMarketExtremum(const MarketContext &fromMarketContext, const bool fromIsHigh,
            const int fromStart, const int fromCount, double &fromRate, int &fromCopied,
            const bool fromUseInitialRate = false) {
        double prices[];
        ArraySetAsSeries(prices, true);
        if (fromIsHigh) {
            fromCopied = CopyHigh(fromMarketContext.symbolName, fromMarketContext.timeFrame, fromStart, fromCount, prices);
        } else {
            fromCopied = CopyLow(fromMarketContext.symbolName, fromMarketContext.timeFrame, fromStart, fromCount, prices);
        }

        if (fromCopied != fromCount || fromCount <= 0) {
            return -1;
        }

        int position = fromStart;
        int first = 0;
        if (!fromUseInitialRate) {
            fromRate = prices[0];
            first = 1;
        }

        for (int i = first; i < fromCount; i++) {
            double rate = prices[i];
            if ((fromIsHigh && rate >= fromRate) || (!fromIsHigh && rate <= fromRate)) {
                position = fromStart + i;
                fromRate = rate;
            }
        }

        return position;
    }

    /**
     * 高値または安値を呼出側の配列方向に合わせてコピーする。
     * @return コピー本数。範囲不足・確保失敗時は-1。
     */
    int copyPrices(bool fromIsHigh, int fromStart, int fromCount, double &fromPrices[]) {
        if (!this.hasRange(fromStart, fromCount) || ArrayResize(fromPrices, fromCount) != fromCount) {
            return -1;
        }

        bool asSeries = ArrayGetAsSeries(fromPrices);
        for (int i = 0; i < fromCount; i++) {
            int target = fromCount - 1 - i;
            if (asSeries) {
                target = i;
            }

            if (fromIsHigh) {
                fromPrices[target] = this.rates[fromStart + i].high;
            } else {
                fromPrices[target] = this.rates[fromStart + i].low;
            }
        }

        return fromCount;
    }

    /**
     * 時刻を呼出側の配列方向に合わせてコピーする。
     */
    int copyTimes(int fromCount, datetime &fromTimes[]) {
        if (!this.hasRange(0, fromCount) || ArrayResize(fromTimes, fromCount) != fromCount) {
            return -1;
        }

        bool asSeries = ArrayGetAsSeries(fromTimes);
        for (int i = 0; i < fromCount; i++) {
            int target = fromCount - 1 - i;
            if (asSeries) {
                target = i;
            }

            fromTimes[target] = this.rates[i].time;
        }

        return fromCount;
    }

    /**
     * シフト位置の足時刻を返す。取得範囲外は0。
     */
    datetime getTime(int fromShift) {
        if (!this.hasRange(fromShift, 1)) {
            return 0;
        }

        return this.rates[fromShift].time;
    }

private:
    /** この分析だけが所有する価格系列。添字0が最新足。 */
    MqlRates rates[];

    /** M5観測から直後の方向補正まで同じ系列を使う場合true。 */
    bool observation;

    /** 元分析が要求した本数。 */
    int requestedCount;

    /** 初回の実取得本数。補正用に過去へ拡張しても変えない。 */
    int originalCount;

    /** 観測時点の現在足。 */
    MqlRates currentBar;

    /** 観測時点の直前足。 */
    MqlRates previousBar;

    /** 方向補正での固定系列の参照失敗理由。 */
    string failure;

    /** 取得対象の市場。 */
    MarketContext marketContext;

    /** 有効な取得本数。 */
    int loadedCount;

    /** 取得直後の履歴本数。 */
    int availableBars;

    /**
     * 方向補正で上位波の起点が遡った場合だけ、未取得の古い確定足を追加する。
     * 取得済みの足は再照会せず、連結失敗時も元の系列を残す。
     */
    bool extendHistory(const int fromCount) {
        if (fromCount <= 0 || fromCount > this.availableBars || !this.isCurrent()) {
            this.failure = "補正に必要な履歴が不足、または足が切り替わりました。";

            return false;
        }

        if (fromCount <= this.loadedCount) {
            return true;
        }

        int missing = fromCount - this.loadedCount;
        MqlRates older[];
        if (!ArraySetAsSeries(older, true)
                || CopyRates(this.marketContext.symbolName, this.marketContext.timeFrame,
                    this.loadedCount, missing, older) != missing || !this.isCurrent()) {
            this.failure = "補正に必要な過去の確定足を取得できません。";

            return false;
        }

        datetime previousTime = this.rates[this.loadedCount - 1].time;
        for (int i = 0; i < missing; i++) {
            if (older[i].time <= 0 || older[i].time >= previousTime) {
                this.failure = "追加した履歴の足時刻が不正です。";

                return false;
            }

            previousTime = older[i].time;
        }

        // 系列の添字を明示して元観測の直後に古い足を連結する。
        MqlRates combined[];
        if (ArrayResize(combined, fromCount) != fromCount || !ArraySetAsSeries(combined, true)) {
            this.failure = "価格系列の拡張領域を確保できません。";

            return false;
        }

        for (int i = 0; i < this.loadedCount; i++) {
            combined[i] = this.rates[i];
        }

        for (int i = 0; i < missing; i++) {
            combined[this.loadedCount + i] = older[i];
        }

        if (!ArraySwap(this.rates, combined)) {
            this.failure = "追加した履歴を価格系列に反映できません。";

            return false;
        }

        if (!ArraySetAsSeries(this.rates, true) || this.rates[0].time != this.currentBar.time
                || this.rates[fromCount - 1].time != previousTime) {
            ArraySwap(this.rates, combined);
            ArraySetAsSeries(this.rates, true);
            this.failure = "拡張後の系列の並びが不正です。";

            return false;
        }

        this.loadedCount = fromCount;

        return true;
    }
};

#endif

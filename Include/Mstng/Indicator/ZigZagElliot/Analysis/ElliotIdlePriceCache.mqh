//+------------------------------------------------------------------+
//|                                         ElliotIdlePriceCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_IDLE_PRICE_CACHE_MQH
#define MSTNG_ELLIOT_IDLE_PRICE_CACHE_MQH

#include <Mstng\Elliot\Analysis\ElliotWithHigherUtil.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Oscillator\GmmaUtil.mqh>

/**
 * 同じ配信時刻のティックと各時間足の価格履歴を保存し、次回の分析前に照合する。
 * 価格配列は再利用し、分析結果や波動への参照は保持しない。
 */
class ElliotIdlePriceCache {
public:
    /**
     * 配列の確保領域だけを残し、以前の分析を再利用できない状態に戻す。
     */
    void reset() {
        this.capturedAt = 0;
    }

    /**
     * 初回と期限切れ時は履歴を保存し、分析を実行させる。
     * @return 保存から60秒未満で、照合中も価格が変化しなかった場合だけtrue。
     */
    bool matchesOrCapture(ElliotAll *fromPrevious, Logger &fromLogger) {
        ulong now = GetTickCount64();
        string symbol = fromPrevious.marketContext.symbolName;
        MqlTick tick;
        if (now == 0 || !SymbolInfoTick(symbol, tick) || tick.time_msc <= 0) {
            this.reset();

            return false;
        }

        bool compare = this.capturedAt > 0 && now >= this.capturedAt && now - this.capturedAt < 60000
            && this.sameTick(this.previousTick, tick);
        if (!this.checkSeries(fromPrevious, compare, fromLogger)) {
            this.reset();

            return false;
        }

        MqlTick verified;
        if (fromPrevious.tradeTimeInfo.serverTime != TimeCurrent() || !SymbolInfoTick(symbol, verified)
                || !this.sameTick(tick, verified)) {
            this.reset();

            return false;
        }

        if (!compare) {
            this.capturedAt = now;
            this.previousTick = tick;

            return false;
        }

        return true;
    }

private:
    /** 再利用元の分析を開始した単調時刻。 */
    ulong capturedAt;

    /** 価格・出来高を含む照合元の気配。 */
    MqlTick previousTick;

    /** 時間足ごとの照合対象本数。 */
    int lengths[8];

    /** 各時間足の履歴総数。 */
    int totals[8];

    /** 照合元の時間足。 */
    ENUM_TIMEFRAMES frames[8];

    /** 照合元の時間足数。 */
    int frameCount;

    /** 全時間足を連結した照合元。最大16,384本に制限し、分析結果やポインタは所有しない。 */
    MqlRates saved[];

    /** 一つの時間足だけを読み込む作業領域。 */
    MqlRates current[];

    /**
     * 上位足から分析対象の範囲を照合する。大きな履歴ではメモリを増やさず通常分析に戻す。
     */
    bool checkSeries(ElliotAll *fromPrevious, const bool fromCompare, Logger &fromLogger) {
        int count = fromPrevious.elliotList.Total();
        if (count <= 0 || count > ArraySize(this.frames) || (fromCompare && count != this.frameCount)) {
            return false;
        }

        this.frameCount = count;
        int offset = 0;
        Elliot *higher = NULL;
        for (int i = count - 1; i >= 0; i--) {
            Elliot *frame = fromPrevious.elliotList.At(i);
            if (frame == NULL) {
                return false;
            }

            int required = ZigZagElliotAnalysisProfile::getZigZagHighestMaxBars();
            if (higher != NULL) {
                required = ElliotWithHigherUtil::getBars(fromLogger, higher, frame.marketContext);
            }

            if (required <= 0 || !this.checkFrame(i, frame.marketContext, required, offset, fromCompare)) {
                return false;
            }

            offset += this.lengths[i];
            higher = frame;
        }

        return true;
    }

    /**
     * ZigZagとGMMAの最大参照範囲を照合する。M5確定足のシフトも含める。
     * 取得不足や再同期、足数の変化は全て再分析する。
     */
    bool checkFrame(const int fromIndex, const MarketContext &fromMarket, const int fromRequired,
            const int fromOffset, const bool fromCompare) {
        string symbol = fromMarket.symbolName;
        ENUM_TIMEFRAMES frame = fromMarket.timeFrame;
        int total = Bars(symbol, frame);
        int gmmaBars = GmmaUtil::getRequiredBars(ZigZagElliotAnalysisProfile::getGmmaTrendLookback(),
            ZigZagElliotAnalysisProfile::getGmmaCrossLookback(), MathMax(1, ZigZagElliotAnalysisProfile::getGmmaShift()));
        int length = MathMin(total, MathMax(gmmaBars, fromRequired));
        if (length < 2 || length > 16384 - fromOffset
                || !SeriesInfoInteger(symbol, frame, SERIES_SYNCHRONIZED)
                || (fromCompare && (this.frames[fromIndex] != frame || this.totals[fromIndex] != total
                    || this.lengths[fromIndex] != length))) {
            return false;
        }

        if (CopyRates(symbol, frame, 0, length, this.current) != length || Bars(symbol, frame) != total) {
            return false;
        }

        if (!fromCompare) {
            this.frames[fromIndex] = frame;
            this.totals[fromIndex] = total;
            this.lengths[fromIndex] = length;
            if (ArraySize(this.saved) < fromOffset + length
                    && ArrayResize(this.saved, fromOffset + length, 512) != fromOffset + length) {
                return false;
            }

            return ArrayCopy(this.saved, this.current, fromOffset, 0, length) == length;
        }

        for (int i = 0; i < length; i++) {
            if (!this.sameRate(this.saved[fromOffset + i], this.current[i])) {
                return false;
            }
        }

        return true;
    }

    /**
     * 同一ミリ秒の気配変更も検出する。
     */
    bool sameTick(const MqlTick &fromLeft, const MqlTick &fromRight) const {
        return fromLeft.time_msc == fromRight.time_msc && fromLeft.bid == fromRight.bid
            && fromLeft.ask == fromRight.ask && fromLeft.last == fromRight.last
            && fromLeft.volume == fromRight.volume && fromLeft.volume_real == fromRight.volume_real
            && fromLeft.flags == fromRight.flags;
    }

    /**
     * 本数が変わらない履歴修正も検出する。
     */
    bool sameRate(const MqlRates &fromLeft, const MqlRates &fromRight) const {
        return fromLeft.time == fromRight.time && fromLeft.open == fromRight.open
            && fromLeft.high == fromRight.high && fromLeft.low == fromRight.low && fromLeft.close == fromRight.close
            && fromLeft.spread == fromRight.spread && fromLeft.tick_volume == fromRight.tick_volume
            && fromLeft.real_volume == fromRight.real_volume;
    }
};

#endif // MSTNG_ELLIOT_IDLE_PRICE_CACHE_MQH

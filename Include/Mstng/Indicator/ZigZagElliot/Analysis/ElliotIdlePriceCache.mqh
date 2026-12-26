//+------------------------------------------------------------------+
//|                                         ElliotIdlePriceCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_IDLE_PRICE_CACHE_MQH
#define MSTNG_ELLIOT_IDLE_PRICE_CACHE_MQH

#include <Mstng\Common\DrawWorkload.mqh>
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
     * 初回・期限切れ・気配や履歴の変更時は照合元を更新し、必ず通常分析を実行させる。
     * @return 保存から60秒未満で、照合中も価格が変化しなかった場合だけtrue。
     */
    bool matchesOrCapture(ElliotAll *fromPrevious, Logger &fromLogger) {
        ulong now = GetTickCount64();
        string symbol = fromPrevious.marketContext.symbolName;
        MqlTick tick;
        if (now == 0 || !SymbolInfoTick(symbol, tick) || tick.time_msc <= 0) {
            return this.reject(idleMissTick);
        }

        bool compare = false;
        ENUM_DRAW_CHECK_DETAIL reason = idleMissChanged;
        if (this.capturedAt == 0) {
            reason = idleMissCapture;
        } else if (now < this.capturedAt || now - this.capturedAt >= 60000) {
            reason = idleMissExpired;
        } else if (!this.sameTick(this.previousTick, tick)) {
            reason = idleMissTick;
        } else {
            compare = true;
        }

        if (!this.prepareSeries(fromPrevious, compare, fromLogger)) {
            return false;
        }

        int offset = 0;
        for (int i = this.frameCount - 1; i >= 0; i--) {
            int length = this.lengths[i];
            if (!SeriesInfoInteger(symbol, this.frames[i], SERIES_SYNCHRONIZED)
                    || CopyRates(symbol, this.frames[i], 0, length, this.current) != length) {
                return this.reject(idleMissHistory);
            }

            if (Bars(symbol, this.frames[i]) != this.totals[i]) {
                return this.reject(idleMissChanged);
            }

            // 一致済みの上位足はそのまま残し、修正を検知した時間足以降を保存し直す。
            if (compare && !this.matchesFrame(offset, length)) {
                compare = false;
            }

            if (!compare && ArrayCopy(this.saved, this.current, offset, 0, length) != length) {
                return this.reject(idleMissHistory);
            }

            offset += length;
        }

        if (fromPrevious.tradeTimeInfo.serverTime != TimeCurrent()) {
            return this.reject(idleMissServer);
        }

        MqlTick verified;
        if (!SymbolInfoTick(symbol, verified) || !this.sameTick(tick, verified)) {
            return this.reject(idleMissTick);
        }

        if (!compare) {
            DrawWorkload::recordCheck(reason);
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
     * 照合や保存に失敗した最初の理由だけを記録し、未完成の履歴を破棄する。
     */
    bool reject(const ENUM_DRAW_CHECK_DETAIL fromReason) {
        DrawWorkload::recordCheck(fromReason);
        this.reset();

        return false;
    }

    /**
     * 全時間足の必要本数を先に確認し、上限超過時は価格配列の確保と取得を省く。
     */
    bool prepareSeries(ElliotAll *fromPrevious, const bool fromCompare, Logger &fromLogger) {
        int count = fromPrevious.elliotList.Total();
        if (count <= 0 || count > ArraySize(this.frames)) {
            return this.reject(idleMissHistory);
        }

        if (fromCompare && count != this.frameCount) {
            return this.reject(idleMissChanged);
        }

        this.frameCount = count;
        int offset = 0;
        Elliot *higher = NULL;
        for (int i = count - 1; i >= 0; i--) {
            Elliot *frame = fromPrevious.elliotList.At(i);
            if (frame == NULL || frame.marketContext.symbolName != fromPrevious.marketContext.symbolName) {
                return this.reject(idleMissHistory);
            }

            int required = ZigZagElliotAnalysisProfile::getZigZagHighestMaxBars();
            if (higher != NULL) {
                required = ElliotWithHigherUtil::getBars(fromLogger, higher, frame.marketContext);
            }

            if (required <= 0) {
                return this.reject(idleMissHistory);
            }

            if (!this.prepareFrame(i, frame.marketContext, required, offset, fromCompare)) {
                return false;
            }

            offset += this.lengths[i];
            higher = frame;
        }

        if (!fromCompare && ArraySize(this.saved) < offset && ArrayResize(this.saved, offset, 512) != offset) {
            return this.reject(idleMissHistory);
        }

        return true;
    }

    /**
     * ZigZagとGMMAの最大参照範囲を照合する。M5確定足のシフトも含める。
     * 取得不足や再同期、足数の変化は全て再分析する。
     */
    bool prepareFrame(const int fromIndex, const MarketContext &fromMarket, const int fromRequired,
            const int fromOffset, const bool fromCompare) {
        string symbol = fromMarket.symbolName;
        ENUM_TIMEFRAMES frame = fromMarket.timeFrame;
        int total = Bars(symbol, frame);
        int gmmaBars = GmmaUtil::getRequiredBars(ZigZagElliotAnalysisProfile::getGmmaTrendLookback(),
            ZigZagElliotAnalysisProfile::getGmmaCrossLookback(), MathMax(1, ZigZagElliotAnalysisProfile::getGmmaShift()));
        int length = MathMin(total, MathMax(gmmaBars, fromRequired));
        if (length > 16384 - fromOffset) {
            return this.reject(idleMissLimit);
        }

        if (length < 2) {
            return this.reject(idleMissHistory);
        }

        if (fromCompare && (this.frames[fromIndex] != frame || this.totals[fromIndex] != total
                || this.lengths[fromIndex] != length)) {
            return this.reject(idleMissChanged);
        }

        if (!fromCompare) {
            this.frames[fromIndex] = frame;
            this.totals[fromIndex] = total;
            this.lengths[fromIndex] = length;
        }

        return true;
    }

    /**
     * 今回読み込んだ時間足と保存済みの同じ範囲を全項目で照合する。
     */
    bool matchesFrame(const int fromOffset, const int fromLength) const {
        for (int i = 0; i < fromLength; i++) {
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

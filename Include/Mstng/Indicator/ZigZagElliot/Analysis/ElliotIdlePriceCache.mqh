//+------------------------------------------------------------------+
//|                                         ElliotIdlePriceCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_IDLE_PRICE_CACHE_MQH
#define MSTNG_ELLIOT_IDLE_PRICE_CACHE_MQH

#include <Mstng\Common\DrawSyncPolicy.mqh>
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
     * 以前の分析を失効させる。配信再開後など、照合が60秒以上途絶えたら拡張分を解放する。
     */
    void reset() {
        this.capturedAt = 0;
        this.extended = false;
        if (ArraySize(this.saved) > 16384) {
            ulong now = GetTickCount64();
            if (now < this.lastReadAt || now - this.lastReadAt >= 60000) {
                ArrayFree(this.saved);
            }
        }
    }

    /**
     * 初回・期限切れ・気配や履歴の変更時は照合元を更新し、必ず通常分析を実行させる。
     * 満了時にも全入力が一致した場合だけ、次の通常分析の有効期間を60秒から最大120秒に延ばす。
     * @return 固定期限内で、照合中も価格が変化しなかった場合だけtrue。
     */
    bool matchesOrCapture(ElliotAll *fromPrevious, Logger &fromLogger, const datetime fromServer) {
        ulong now = GetTickCount64();
        string symbol = fromPrevious.marketContext.symbolName;
        MqlTick tick;
        if (now == 0 || !SymbolInfoTick(symbol, tick) || tick.time_msc <= 0) {
            return this.reject(idleMissTick);
        }

        // 他銘柄の配信で時計だけ進んだ場合も、対象銘柄への新しい配信や期限を超えた履歴は許可しない。
        if (fromServer != fromPrevious.tradeTimeInfo.serverTime
                && (tick.time_msc / 1000 > fromPrevious.tradeTimeInfo.serverTime
                    || (this.capturedAt > 0 && (now < this.capturedAt || now - this.capturedAt > 30000)))) {
            DrawWorkload::recordCheck(idleTimeRejected);

            return this.reject(idleMissServer);
        }

        const ulong normalMs = 60000;
        ulong limitMs = normalMs;
        if (this.extended) {
            // 延長時だけ期限を最大30秒弱前倒しする。通常の60秒は変えず、延長時も120秒以内とする。
            limitMs = 120000 - DrawSyncPolicy::getDisplayShift() % 30000;
        }

        ulong elapsed = 0;
        bool compare = false;
        ENUM_DRAW_CHECK_DETAIL reason = idleMissChanged;
        if (this.capturedAt == 0) {
            reason = idleMissCapture;
        } else if (now < this.lastReadAt || now - this.lastReadAt >= normalMs) {
            reason = idleMissExpired;
        } else if (!this.sameTick(this.previousTick, tick)) {
            reason = idleMissTick;
        } else {
            elapsed = now - this.capturedAt;
            compare = true;
        }

        if (!this.prepareSeries(fromPrevious, compare, fromLogger)) {
            return false;
        }

        this.lastReadAt = now;
        const int blockSize = 4096;
        int offset = 0;
        for (int i = this.frameCount - 1; i >= 0; i--) {
            int length = this.lengths[i];
            if (!SeriesInfoInteger(symbol, this.frames[i], SERIES_SYNCHRONIZED)) {
                return this.reject(idleMissHistory);
            }

            // CopyRatesの開始位置は最新から数え、配列には古い足から隙間なく格納する。
            int remaining = length;
            while (remaining > 0) {
                int block = MathMin(remaining, blockSize);
                remaining -= block;
                if (CopyRates(symbol, this.frames[i], remaining, block, this.current) != block) {
                    return this.reject(idleMissHistory);
                }

                // 一致済みの範囲を残し、修正を検知した区間以降を保存し直す。
                if (compare && !this.matchesBlock(offset, block)) {
                    compare = false;
                }

                if (!compare && ArrayCopy(this.saved, this.current, offset, 0, block) != block) {
                    return this.reject(idleMissHistory);
                }

                offset += block;
            }

            DrawWorkload::recordIdleBuffers(ArraySize(this.saved), MathMin(length, blockSize));
            if (length > blockSize && !SeriesInfoInteger(symbol, this.frames[i], SERIES_SYNCHRONIZED)) {
                return this.reject(idleMissHistory);
            }

            if (Bars(symbol, this.frames[i]) != this.totals[i]) {
                return this.reject(idleMissChanged);
            }
        }

        if (fromServer != TimeCurrent()) {
            return this.reject(idleMissServer);
        }

        MqlTick verified;
        if (!SymbolInfoTick(symbol, verified) || !this.sameTick(tick, verified)) {
            return this.reject(idleMissTick);
        }

        if (!compare || elapsed >= limitMs) {
            // 照合の中断・入力変更時は通常間隔に戻し、期限内の再利用では起点を動かさない。
            this.extended = compare;
            if (compare) {
                reason = idleMissExpired;
            }

            DrawWorkload::recordCheck(reason);
            this.capturedAt = now;
            this.previousTick = tick;

            return false;
        }

        if (elapsed >= normalMs) {
            DrawWorkload::recordCheck(idleExtended);
        }

        return true;
    }

private:
    /** 満了まで照合が途切れず、再分析後の固定期限を120秒に延ばす場合true。 */
    bool extended;

    /** 再利用元の分析を開始した単調時刻。 */
    ulong capturedAt;

    /** 保存配列を最後に使用した単調時刻。再利用の有効期限は延長しない。 */
    ulong lastReadAt;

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

    /** 全時間足を連結した照合元。最大73,728本に制限し、分析結果やポインタは所有しない。 */
    MqlRates saved[];

    /** 時間足の履歴を最大4,096本ずつ読み込む作業領域。 */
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
        long requiredBars = 0;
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

            if (!this.prepareFrame(i, frame.marketContext, required, fromCompare)) {
                return false;
            }

            requiredBars += this.lengths[i];
            higher = frame;
        }

        DrawWorkload::recordIdleHistory(this.frames, this.lengths, count, requiredBars);
        // 保存用と照合用を合わせて6 MiB以内。超過時は履歴を切り捨てず通常分析する。
        const long budgetBytes = 6 * 1024 * 1024;
        if ((requiredBars + 4096) * sizeof(MqlRates) > budgetBytes) {
            return this.reject(idleMissLimit);
        }

        int size = (int)requiredBars;
        if (!fromCompare && ArraySize(this.saved) < size && ArrayResize(this.saved, size, 0) != size) {
            return this.reject(idleMissHistory);
        }

        return true;
    }

    /**
     * ZigZagとGMMAの最大参照範囲を照合する。M5確定足のシフトも含める。
     * 取得不足や再同期、足数の変化は全て再分析する。
     */
    bool prepareFrame(const int fromIndex, const MarketContext &fromMarket, const int fromRequired,
            const bool fromCompare) {
        string symbol = fromMarket.symbolName;
        ENUM_TIMEFRAMES frame = fromMarket.timeFrame;
        int total = Bars(symbol, frame);
        int gmmaBars = GmmaUtil::getRequiredBars(ZigZagElliotAnalysisProfile::getGmmaTrendLookback(),
            ZigZagElliotAnalysisProfile::getGmmaCrossLookback(), MathMax(1, ZigZagElliotAnalysisProfile::getGmmaShift()));
        int length = MathMin(total, MathMax(gmmaBars, fromRequired));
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
    bool matchesBlock(const int fromOffset, const int fromLength) const {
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

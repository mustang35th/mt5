//+------------------------------------------------------------------+
//|                                           ElliotIdleAnalysis.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_IDLE_ANALYSIS_MQH
#define MSTNG_ELLIOT_IDLE_ANALYSIS_MQH

#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotAnalysisUpdate.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotIdlePriceCache.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotIdleStrengthMatcher.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotUpdateResult.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 対象銘柄の配信が止まった処理済み足に限り、通常60秒、照合が続けば最長120秒まで再利用する。
 * 他銘柄でサーバー時刻が進む場合は同一分内かつ履歴保存から30秒以内に限る。
 * 最初の照合では履歴を保存して必ず分析する。価格通知・失敗・足交代で失効する。
 */
class ElliotIdleAnalysis {
public:
    /**
     * 以前の分析を失効させ、使用していない大きな履歴配列を解放する。
     */
    void reset() {
        this.priceCache.reset();
    }

    /**
     * 同じ処理済み足の通常更新だけを再利用対象に残す。
     */
    void finishUpdate(const ElliotUpdateResult fromResult) {
        if (fromResult != updateNormal) {
            this.reset();
        }
    }

    /**
     * 同じ配信時刻で入力の一致を確認する。再利用時に有効期間を延長しない。
     */
    bool tryReuse(const ElliotAnalysisUpdate &fromUpdate, const bool fromProcessed, ElliotAll *fromPrevious,
            Logger &fromLogger) {
        if (!fromUpdate.timerMode || fromUpdate.source != analysisTimer) {
            return this.reject(idleMissMode);
        }

        if (!fromProcessed) {
            return this.reject(idleMissBar);
        }

        if (fromPrevious == NULL || !fromPrevious.isAnalysisSucceeded || fromPrevious.elliotCurrent == NULL) {
            return this.reject(idleMissPrevious);
        }

        if (fromPrevious.elliotCurrent.currentOhlcBarTime != fromUpdate.startBarTime) {
            return this.reject(idleMissBar);
        }

        datetime server = TimeCurrent();
        datetime previous = fromPrevious.tradeTimeInfo.serverTime;
        if (previous <= 0 || server < previous || server / 60 != previous / 60 || server - previous > 30) {
            return this.reject(idleMissServer);
        }

        if (!ElliotIdleStrengthMatcher::matches(fromPrevious.currencyStrengthExecutionInfo, fromUpdate.executionInfo)) {
            return this.reject(idleMissStrength);
        }

        ulong started = GetMicrosecondCount();
        if (!this.priceCache.matchesOrCapture(fromPrevious, fromLogger, server)) {
            return false;
        }

        if (server != previous) {
            fromPrevious.tradeTimeInfo.setData(server);
            DrawWorkload::recordCheck(idleTimeReused);
        }

        this.refreshQuote(fromPrevious);
        DrawWorkload::recordOperation(workloadIdleReuse, GetMicrosecondCount() - started);

        return true;
    }

private:
    /** 前回の通常分析に対応する価格と履歴。 */
    ElliotIdlePriceCache priceCache;

    /**
     * 価格照合に進めなかった最初の理由だけを記録し、前回の履歴を失効させる。
     */
    bool reject(const ENUM_DRAW_CHECK_DETAIL fromReason) {
        DrawWorkload::recordCheck(fromReason);
        this.reset();

        return false;
    }

    /**
     * 日足と円換算用の他銘柄は独立して更新されるため、通常分析と同じ初期状態から読み直す。
     */
    void refreshQuote(ElliotAll *fromPrevious) {
        TodayRate today(fromPrevious.marketContext);
        LossCut loss(fromPrevious.marketContext);
        loss.setData(fromPrevious.elliotCurrent, today);
        fromPrevious.todayRate = today;
        fromPrevious.lossCut = loss;
    }
};

#endif // MSTNG_ELLIOT_IDLE_ANALYSIS_MQH

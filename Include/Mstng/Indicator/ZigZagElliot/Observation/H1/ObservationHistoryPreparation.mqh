//+------------------------------------------------------------------+
//|                                ObservationHistoryPreparation.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_OBSERVATION_HISTORY_PREPARATION_MQH
#define MSTNG_ZZE_OBSERVATION_HISTORY_PREPARATION_MQH

#include <Mstng\Elliot\Profile\ZigZagElliotObservationProfile.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationSymbolState.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationCycleTiming.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Util\ElliotHistoryPreparation.mqh>

/**
 * H1・M5観測の履歴準備と通貨別の不足通知を管理する。実分析の成功判定は行わない。
 */
class ObservationHistoryPreparation {
public:
    /**
     * 全通貨の観測対象系列を共通の履歴準備へ登録する。
     */
    void warmUpTargetSymbols(
        const ObservationSymbolState &fromSymbols,
        const ZigZagElliotObservationProfile &fromProfile,
        const datetime fromStartTime
    ) {
        this.m5 = fromProfile.isM5();
        this.observationTesterSaveStartTime = fromStartTime;
        this.initializeStateArrays(ArraySize(fromSymbols.symbolNames));

        for (int i = 0; i < ArraySize(fromSymbols.symbolNames); i++) {
            this.historyPreparations[i].initialize(
                fromSymbols.symbolNames[i],
                fromProfile.getAnchorTimeFrame()
            );
        }
    }

    /**
     * 通貨状態用の動的配列を解放する。
     */
    void clearStateArrays() {
        for (int i = 0; i < ArraySize(this.historyPreparations); i++) {
            this.historyPreparations[i].reset();
        }

        ArrayResize(this.lastHistoryLogTexts, 0);
        ArrayResize(this.lastHistoryLogTimes, 0);
    }

    /**
     * 指定通貨の全観測対象系列の同期状態と必要本数を共通条件で確認する。
     *
     * @param fromIndex 対象通貨インデックス
     * @return 全系列が同期済みで必要本数を満たす場合true
     */
    bool isAnalysisSeriesReady(
        const int fromIndex,
        const string fromSymbol,
        M5ObservationCycleTiming &fromTiming,
        Logger &fromLogger
    ) {
        if (this.m5) {
            return this.isM5AnalysisSeriesReady(fromIndex, fromSymbol, fromTiming, fromLogger);
        }

        return this.historyPreparations[fromIndex].prepare(
            this.observationTesterSaveStartTime
        );
    }

    /**
     * 履歴を再取得せず最後の確認結果だけを返す。
     */
    bool isReady(const int fromIndex) const {
        return this.historyPreparations[fromIndex].isReady();
    }

private:
    /** M5の7系列と計測・不足通知を使用する場合true。 */
    bool m5;

    /** 保存開始前の準備間隔を判断する基準時刻。 */
    datetime observationTesterSaveStartTime;

    /** 通貨ごとの共通履歴準備。実分析の成功状態とは分離する。 */
    ElliotHistoryPreparation historyPreparations[28];

    /** 通貨ごとに最後に出力したM5履歴不足の内容。空文字は不足未通知。 */
    string lastHistoryLogTexts[];

    /** 通貨ごとのM5履歴不足ログ最終出力サーバー時刻。 */
    datetime lastHistoryLogTimes[];

    /**
     * 履歴通知用の配列を初期化する。
     */
    void initializeStateArrays(const int total) {
        ArrayResize(this.lastHistoryLogTexts, total);
        ArrayResize(this.lastHistoryLogTimes, total);

        for (int i = 0; i < total; i++) {
            this.lastHistoryLogTexts[i] = "";
            this.lastHistoryLogTimes[i] = 0;
        }
    }

    /**
     * M5の全7系列を確認し、不足系列の本数・最古日時・同期状態を通知する。
     *
     * 正常な足の本数変化で不足ログが増えないよう、不足系列だけを比較する。
     * この成功は履歴準備だけを示し、Elliott実分析の成功を代用しない。
     *
     * @param fromIndex 対象通貨インデックス。
     * @return 全7系列が同期済みかつ必要本数を満たす場合true。
     */
    bool isM5AnalysisSeriesReady(
        const int fromIndex,
        const string fromSymbol,
        M5ObservationCycleTiming &fromTiming,
        Logger &fromLogger
    ) {
        ulong historyStart = GetMicrosecondCount();
        bool historyReady = this.historyPreparations[fromIndex].prepare(
            this.observationTesterSaveStartTime
        );

        fromTiming.historyUs += GetMicrosecondCount() - historyStart;
        this.logM5HistoryStatus(
            fromIndex, fromSymbol, fromLogger,
            this.historyPreparations[fromIndex].getMissingStatusText()
        );

        return historyReady;
    }

    /**
     * M5の履歴不足を初回・変化時最短1時間・不変時24時間間隔で通知する。
     *
     * 不足解消は直ちに1回通知する。時計後退時はログを抑制しない。
     *
     * @param fromIndex 対象通貨インデックス。
     * @param fromHistoryText 不足系列の内容。空文字は全系列の準備完了。
     */
    void logM5HistoryStatus(
        const int fromIndex,
        const string fromSymbol,
        Logger &fromLogger,
        const string fromHistoryText
    ) {
        if (fromHistoryText == "") {
            if (this.lastHistoryLogTexts[fromIndex] != "") {
                fromLogger.info(__FUNCTION__,
                    "HISTORY_READY symbol=" + fromSymbol
                        + " MN1-M5系列の準備完了（実分析成功とは別）");
            }
            this.lastHistoryLogTexts[fromIndex] = "";
            this.lastHistoryLogTimes[fromIndex] = 0;

            return;
        }

        datetime currentTime = TimeCurrent();
        long elapsedSeconds = (long)(currentTime - this.lastHistoryLogTimes[fromIndex]);
        if (this.lastHistoryLogTexts[fromIndex] != "" && elapsedSeconds >= 0
                && elapsedSeconds < 86400
                && (fromHistoryText == this.lastHistoryLogTexts[fromIndex]
                    || elapsedSeconds < 3600)) {
            return;
        }

        fromLogger.info(__FUNCTION__,
            "ANALYSIS_HISTORY_UNAVAILABLE symbol=" + fromSymbol
                + " " + fromHistoryText);
        this.lastHistoryLogTexts[fromIndex] = fromHistoryText;
        this.lastHistoryLogTimes[fromIndex] = currentTime;
    }
};

#endif // MSTNG_ZZE_OBSERVATION_HISTORY_PREPARATION_MQH

//+------------------------------------------------------------------+
//|                                       ElliotHistoryReadiness.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_ELLIOT_HISTORY_READINESS_MQH
#define MSTNG_INDICATOR_ELLIOT_HISTORY_READINESS_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Elliot\ElliotTimeFrameRange.mqh>
#include <Mstng\Elliot\Profile\ZigZagElliotAnalysisProfile.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotHistoryWarmUpProgress.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Util\TimeUtil.mqh>
#include <Mstng\Util\WarmUpSeriesUtil.mqh>

/**
 * 未同期の価格系列を最後に再要求した表示足を記録する。
 * 時刻を取得できない場合も、未要求と時刻0での要求済みを区別する。
 */
struct ElliotSeriesRequestState {
    /** 同期後に履歴を再要求した場合true。 */
    bool requested;

    /** 再要求時の表示足の開始時刻。 */
    datetime barTime;

    /**
     * 初期化時と同期確認時に次の再要求を許可する。
     */
    void reset() {
        this.requested = false;
        this.barTime = 0;
    }

    /**
     * 同じ表示足ですでに再要求済みか判定する。
     */
    bool isRequested(const datetime fromBarTime) {
        return this.requested && this.barTime == fromBarTime;
    }

    /**
     * 履歴を再要求した表示足を記録する。
     */
    void record(const datetime fromBarTime) {
        this.requested = true;
        this.barTime = fromBarTime;
    }
};

/**
 * 通常版ZigZagElliotの分析履歴の同期・必要本数・取得要求を管理する。
 * 分析や処理済み時刻は扱わず、ログの識別名と出力条件は従来のController形式を維持する。
 */
class ElliotHistoryReadiness {
public:
    /**
     * 履歴取得前の状態で初期化する。
     */
    ElliotHistoryReadiness() {
        this.reset();
    }

    /**
     * 対象時間足と取得状態を初期化する。履歴の取得要求は別途行う。
     *
     * @param fromMarketContext 分析対象の市場コンテキスト。
     * @param fromTimerMode 通常チャートのタイマー実行の場合true。
     * @return 分析対象時間足を構築できた場合true。
     */
    bool initialize(MarketContext &fromMarketContext, const bool fromTimerMode) {
        this.reset();
        this.marketContext = fromMarketContext;
        this.timerMode = fromTimerMode;
        if (!ElliotTimeFrameRange::build(
                ZigZagElliotAnalysisProfile::getAnalysisStartTimeFrame(),
                this.marketContext.timeFrame,
                this.analysisTimeFrames
            )) {
            return false;
        }

        int analysisTimeFrameCount = ArraySize(this.analysisTimeFrames);
        if (ArrayResize(this.seriesRequests, analysisTimeFrameCount) != analysisTimeFrameCount) {
            return false;
        }

        for (int i = 0; i < analysisTimeFrameCount; i++) {
            this.seriesRequests[i].reset();
        }

        this.initialized = true;

        return true;
    }

    /**
     * 終了・再初期化時に進捗と履歴の再要求状態を破棄する。
     */
    void reset() {
        this.initialized = false;
        this.timerMode = true;
        this.warmUpProgress.reset();
        this.unsynchronizedTimeFrame = PERIOD_CURRENT;
        ArrayResize(this.analysisTimeFrames, 0);
        ArrayResize(this.seriesRequests, 0);
    }

    /**
     * 初期化済みの全分析対象時間足に、従来と同じ500本の履歴を要求する。
     */
    void requestHistory() {
        if (!this.initialized) {
            return;
        }

        WarmUpSeriesUtil::warmUp(
            this.marketContext,
            this.analysisTimeFrames,
            historyRequestBars
        );
    }

    /**
     * テスターの初回履歴準備がまだ完了していない場合trueを返す。
     */
    bool isWarmingUp() const {
        return !this.timerMode && this.warmUpProgress.isWarmingUp();
    }

    /**
     * 既存の準備確認で取得した不足情報を返す。追加の履歴取得は行わない。
     */
    string getProgressDetails() const {
        if (this.unsynchronizedTimeFrame != PERIOD_CURRENT) {
            return "価格系列の同期待ち=" + TimeUtil::convertTimeFrameToString(this.unsynchronizedTimeFrame);
        }

        return this.warmUpProgress.getProgressDetails();
    }

    /**
     * 分析対象の価格系列が準備済みか判定する。
     *
     * 未同期の時間足だけ価格系列の取得を再要求し、次回実行へ持ち越す。
     *
     * @param fromLogger 呼び出し元のロガー。既存のログ設定を引き継ぐ。
     * @return 分析データが準備済みの場合true
     */
    bool isReady(Logger &fromLogger) {
        if (!this.initialized) {
            return false;
        }

        if (!this.checkSeriesSynchronization(fromLogger)) {
            return false;
        }

        return this.timerMode || this.warmUpProgress.update(
            this.marketContext.symbolName, this.analysisTimeFrames, fromLogger);
    }

private:
    enum HistoryRequestCount {
        /** 初回取得と未同期時の再要求で共通の履歴本数。 */
        historyRequestBars = 500
    };

    /** テスターで必要な価格バー数の確認と進捗通知。 */
    ElliotHistoryWarmUpProgress warmUpProgress;

    /** 最初に見つかった未同期の時間足。未同期なしはPERIOD_CURRENT。 */
    ENUM_TIMEFRAMES unsynchronizedTimeFrame;

    /** 分析対象の市場コンテキスト。 */
    MarketContext marketContext;

    /** 対象時間足と取得状態を初期化済みの場合true。 */
    bool initialized;

    /** 通常チャートのタイマー実行の場合true。 */
    bool timerMode;

    /** MN1から表示足までの分析対象時間足。 */
    ENUM_TIMEFRAMES analysisTimeFrames[];

    /** 分析対象の時間足ごとの再要求状態。 */
    ElliotSeriesRequestState seriesRequests[];

    /**
     * 全時間足の同期状態を確認し、最初の未同期足を進捗表示用に保持する。
     * 未同期足が複数あってもすべて確認し、必要な足だけ履歴を再要求する。
     */
    bool checkSeriesSynchronization(Logger &fromLogger) {
        int total = ArraySize(this.analysisTimeFrames);
        bool isTesterWarmUp = this.isWarmingUp();
        bool isSynchronized = true;
        this.unsynchronizedTimeFrame = PERIOD_CURRENT;
        datetime currentBarTime = 0;

        if (isTesterWarmUp) {
            currentBarTime = this.getSeriesWarmUpRequestBarTime();
        }

        for (int i = 0; i < total; i++) {
            ENUM_TIMEFRAMES timeFrame = this.analysisTimeFrames[i];
            if (this.isFrameSynchronized(i, timeFrame, isTesterWarmUp)) {
                continue;
            }

            bool shouldLogNotReady = isTesterWarmUp || isSynchronized;
            if (isSynchronized) {
                this.unsynchronizedTimeFrame = timeFrame;
            }

            isSynchronized = false;

            if (this.requestMissingHistory(i, timeFrame, isTesterWarmUp, currentBarTime) && shouldLogNotReady) {
                this.logMissingHistory(fromLogger, timeFrame);
            }
        }

        return isSynchronized;
    }

    /**
     * 同期が回復した時間足は同じ足内で再び同期を失っても要求できるようにする。
     */
    bool isFrameSynchronized(const int fromIndex, const ENUM_TIMEFRAMES fromTimeFrame, const bool fromTesterWarmUp) {
        if (!WarmUpSeriesUtil::isSeriesSynchronized(this.marketContext.symbolName, fromTimeFrame)) {
            return false;
        }

        if (fromTesterWarmUp) {
            this.seriesRequests[fromIndex].reset();
        }

        return true;
    }

    /**
     * LIVEでは毎回再要求し、テスターの準備中だけ時間足ごとに同一足の重複要求を抑える。
     * @return 今回履歴を要求した場合はtrue。
     */
    bool requestMissingHistory(const int fromIndex, const ENUM_TIMEFRAMES fromTimeFrame,
            const bool fromTesterWarmUp, const datetime fromCurrentBarTime) {
        if (fromTesterWarmUp && this.seriesRequests[fromIndex].isRequested(fromCurrentBarTime)) {
            return false;
        }

        this.requestSeriesHistory(fromTimeFrame);
        if (fromTesterWarmUp) {
            this.seriesRequests[fromIndex].record(fromCurrentBarTime);
        }

        return true;
    }

    /**
     * 未同期の時間足を既存のログ出力元と書式で記録する。
     */
    void logMissingHistory(Logger &fromLogger, const ENUM_TIMEFRAMES fromTimeFrame) {
        fromLogger.info(
            "ZigZagElliotController::isAnalysisDataReady",
            StringFormat(
                "price series is not ready. symbol=%s timeframe=%s",
                this.marketContext.symbolName,
                EnumToString(fromTimeFrame)
            )
        );
    }

    /**
     * 指定した未同期足だけに初回と同じ本数の履歴を要求する。
     */
    void requestSeriesHistory(const ENUM_TIMEFRAMES fromTimeFrame) {
        ENUM_TIMEFRAMES timeFrames[1];
        timeFrames[0] = fromTimeFrame;
        WarmUpSeriesUtil::warmUp(this.marketContext, timeFrames, historyRequestBars);
    }

    /**
     * 未同期系列の再要求をまとめる表示足バー時刻を取得する。
     *
     * 表示足系列が未準備の場合はテスター時刻を表示足単位へ丸める。
     * どちらも未取得の場合は0を返し、初回要求後は同期または時刻更新を待つ。
     *
     * @return 再要求をまとめるバー時刻
     */
    datetime getSeriesWarmUpRequestBarTime() {
        datetime currentBarTime = iTime(
            this.marketContext.symbolName,
            this.marketContext.timeFrame,
            0
        );

        if (currentBarTime > 0) {
            return currentBarTime;
        }

        currentBarTime = TimeCurrent();
        int periodSeconds = PeriodSeconds(this.marketContext.timeFrame);

        if (currentBarTime > 0 && periodSeconds > 0) {
            currentBarTime -= currentBarTime % periodSeconds;
        }

        return currentBarTime;
    }
};

#endif // MSTNG_INDICATOR_ELLIOT_HISTORY_READINESS_MQH

//+------------------------------------------------------------------+
//|                                    ObservationTesterProgress.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_OBSERVATION_TESTER_PROGRESS_MQH
#define MSTNG_ZZE_OBSERVATION_TESTER_PROGRESS_MQH

#include <Mstng\Indicator\ZigZagElliot\Observation\H1\H1ElliotObservationAllStatus.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * M5テスターの収集進捗を判定し、同じ内容の連続出力を抑える。
 */
class ObservationTesterProgress {
public:
    /**
     * 新しいRunに前回の進捗と時刻を引き継がない。
     */
    void reset() {
        this.lastM5TesterProgressText = "";
        this.lastM5TesterProgressTime = 0;
    }

    /**
     * 状態集計後に初回・変化時・1時間経過時の進捗を出力する。
     */
    void report(
        Logger &fromLogger,
        const H1ElliotObservationAllStatus &fromStatus,
        const datetime fromBatchTime,
        const int fromSavedCount,
        const bool fromStopped,
        const string fromSourceServer,
        const bool fromWindowEnabled,
        const datetime fromStartTime,
        const bool fromGateOpen
    ) {
        datetime currentTime = TimeCurrent();
        string progressText = StringFormat(
            "phase=%s gateOpened=%d ready=%d/%d dbReady=%d saved=%d queued=%d gaps=%d message=%s",
            this.getM5TesterProgressPhase(currentTime, fromStatus, fromStopped, fromSourceServer,
                fromWindowEnabled, fromStartTime, fromGateOpen),
            (int)fromGateOpen,
            fromStatus.readyCount,
            fromStatus.targetCount,
            (int)fromStatus.isDatabaseConnected,
            fromSavedCount,
            fromStatus.queueSize,
            fromStatus.gapCount,
            fromStatus.message
        );
        long elapsedSeconds = (long)(currentTime - this.lastM5TesterProgressTime);
        if (this.lastM5TesterProgressText != ""
                && progressText == this.lastM5TesterProgressText
                && elapsedSeconds >= 0 && elapsedSeconds < 3600) {
            return;
        }

        fromLogger.info(__FUNCTION__, StringFormat(
            "M5_TESTER_PROGRESS saveStart=%s serverTime=%s lastM5=%s %s",
            this.formatDateTime(fromStartTime),
            this.formatDateTime(currentTime),
            this.formatDateTime(fromBatchTime),
            progressText
        ));
        this.lastM5TesterProgressText = progressText;
        this.lastM5TesterProgressTime = currentTime;
    }

private:
    /** 最後に出力したM5 TESTER進捗。日時は比較へ含めない。 */
    string lastM5TesterProgressText;

    /** 最後にM5 TESTER進捗を出力したサーバー時刻。 */
    datetime lastM5TesterProgressTime;

    /**
     * M5 TESTERの進捗区分を取得する。STOPPEDは収集停止でありテスター終了ではない。
     *
     * @param fromCurrentTime 現在のサーバー時刻。
     * @return 実行元待機・準備・開始待ち・DB待機・収集中・異常停止の区分。
     */
    string getM5TesterProgressPhase(
        const datetime fromCurrentTime,
        const H1ElliotObservationAllStatus &fromStatus,
        const bool fromStopped,
        const string fromSourceServer,
        const bool fromWindowEnabled,
        const datetime fromStartTime,
        const bool fromGateOpen
    ) {
        if (fromStopped) {
            return "STOPPED";
        }

        if (fromSourceServer == ""
                || fromStatus.message == "取引サーバー情報を取得待ち") {
            return "SOURCE_WAIT";
        }

        if (fromWindowEnabled) {
            if (fromCurrentTime < fromStartTime) {
                return "WARMUP";
            }

            if (!fromGateOpen) {
                return "WAIT_GATE";
            }
        }

        if (!fromStatus.isDatabaseConnected) {
            return "DB_WAIT";
        }

        return "COLLECTING";
    }

    /**
     * datetimeをログ表示用文字列へ変換する。
     *
     * @param fromDateTime 変換対象日時
     * @return 日時文字列
     */
    string formatDateTime(const datetime fromDateTime) {
        if (fromDateTime <= 0) {
            return "";
        }

        return TimeToString(fromDateTime, TIME_DATE | TIME_SECONDS);
    }
};

#endif // MSTNG_ZZE_OBSERVATION_TESTER_PROGRESS_MQH

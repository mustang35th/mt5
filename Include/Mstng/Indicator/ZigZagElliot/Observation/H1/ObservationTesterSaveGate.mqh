//+------------------------------------------------------------------+
//|                                    ObservationTesterSaveGate.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_OBSERVATION_TESTER_SAVE_GATE_MQH
#define MSTNG_ZZE_OBSERVATION_TESTER_SAVE_GATE_MQH

#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationSymbolState.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * テスターの準備間隔を管理し、同一基準足の全通貨の事前分析成功後に保存を許可する。
 */
class ObservationTesterSaveGate {
public:
    /**
     * LIVEでは開始日時を無効にし、TESTERでは指定された日時を使う。
     */
    void initialize(const bool fromTesterMode, const datetime fromTesterSaveStartTime) {
        this.testerMode = fromTesterMode;
        this.observationTesterSaveStartTime = 0;

        if (this.testerMode) {
            this.observationTesterSaveStartTime =
                fromTesterSaveStartTime;
        }
        this.testerSaveGateOpen =
            !this.isTesterSaveWindowEnabled();
    }

    /**
     * 事前分析と確認間隔の状態をクリアする。
     */
    void reset() {
        this.testerMode = false;
        this.observationTesterSaveStartTime = 0;
        this.testerSaveGateOpen = false;
        this.lastTesterWarmupTime = 0;
        this.testerWarmupActive = false;
    }

    /**
     * @return 実際に適用した保存開始サーバー時刻。
     */
    datetime getStartTime() const { return this.observationTesterSaveStartTime; }

    /**
     * @return 全通貨の事前分析完了または開始待ちが不要の場合true。
     */
    bool isOpen() const { return this.testerSaveGateOpen; }

    /**
     * TESTERの保存開始日時を使用するか確認する。
     *
     * @return TESTERで0以外の保存開始日時を使用する場合true
     */
    bool isTesterSaveWindowEnabled() {
        return this.testerMode
            && this.observationTesterSaveStartTime > 0;
    }

    /**
     * DB接続とSnapshot保存を実行可能か確認する。
     *
     * @return 保存処理を実行可能な場合true
     */
    bool isPersistenceAllowed() {
        return !this.isTesterSaveWindowEnabled()
            || this.testerSaveGateOpen;
    }

    /**
     * M5 TESTER保存開始前だけ28通貨の準備確認を最短1時間間隔にする。
     *
     * 保存開始時刻到達後は待機を持ち越さず、通常のM5事前分析へ戻す。
     * H1、LIVE、保存開始0、保存ゲート開放後の処理周期は変更しない。
     *
     * @return 今回の準備確認を省略する場合true。
     */
    bool shouldSkipM5TesterWarmup(const bool fromM5, Logger &fromLogger) {
        if (!fromM5
                || !this.isTesterSaveWindowEnabled()
                || this.testerSaveGateOpen) {
            return false;
        }

        datetime currentTime = TimeCurrent();
        if (currentTime <= 0) {
            return false;
        }

        if (currentTime >= this.observationTesterSaveStartTime) {
            if (this.testerWarmupActive) {
                fromLogger.info(__FUNCTION__,
                    "TESTER_WARMUP_END 保存開始時刻到達。通常のM5事前分析へ復帰");
            }
            this.testerWarmupActive = false;
            this.lastTesterWarmupTime = 0;

            return false;
        }

        if (!this.testerWarmupActive) {
            this.testerWarmupActive = true;
            fromLogger.info(__FUNCTION__, StringFormat(
                "TESTER_WARMUP saveStart=%s intervalSeconds=3600 保存開始前の準備確認を間引き",
                this.formatDateTime(this.observationTesterSaveStartTime)
            ));
        }

        long elapsedSeconds = (long)(currentTime - this.lastTesterWarmupTime);
        if (this.lastTesterWarmupTime > 0 && elapsedSeconds >= 0
                && elapsedSeconds < 3600) {
            return true;
        }

        this.lastTesterWarmupTime = currentTime;

        return false;
    }

    /**
     * TESTER保存開始条件を確認し、全通貨を同一H1の保存対象にする。
     *
     * @return この呼び出しで保存ゲートを開いた場合true
     */
    bool tryOpenTesterSaveGate(
        ObservationSymbolState &fromSymbols,
        const bool fromM5,
        const string fromAnchor,
        Logger &fromLogger
    ) {
        if (!this.isTesterSaveWindowEnabled()
                || this.testerSaveGateOpen
                || fromSymbols.getReadyCount()
                    != requiredTargetSymbolCount) {
            return false;
        }

        for (int i = 0; i < ArraySize(fromSymbols.symbolNames); i++) {
            if (fromSymbols.currentH1BarTimes[i]
                        < this.observationTesterSaveStartTime
                    || fromSymbols.currentH1BarTimes[i]
                        != fromSymbols.currentBatchH1BarTime
                    || fromSymbols.testerPreflightH1BarTimes[i]
                        != fromSymbols.currentH1BarTimes[i]) {
                return false;
            }

            if (fromM5
                    && iTime(fromSymbols.symbolNames[i], PERIOD_M5, 0)
                        != fromSymbols.currentBatchH1BarTime) {
                return false;
            }
        }

        this.testerSaveGateOpen = true;

        for (int i = 0; i < ArraySize(fromSymbols.symbolNames); i++) {
            fromSymbols.lastDetectedH1BarTimes[i] =
                fromSymbols.currentH1BarTimes[i];
            fromSymbols.pendingAnalysisH1BarTimes[i] =
                fromSymbols.currentH1BarTimes[i];
            fromSymbols.symbolRetryCounts[i] = 0;
            fromSymbols.setSymbolStatus(
                i,
                "BASE",
                "TESTER観測保存を開始"
            );
        }

        fromLogger.info(
            __FUNCTION__,
            StringFormat(
                "TESTER observation save gate opened. saveStart=%s %s=%s",
                this.formatDateTime(
                    this.observationTesterSaveStartTime
                ),
                fromAnchor,
                this.formatDateTime(fromSymbols.currentBatchH1BarTime)
            )
        );

        return true;
    }

private:
    enum TargetSymbolCount {
        /** 必須対象通貨数。 */
        requiredTargetSymbolCount = 28
    };

    /** 初期化時の実行モード。 */
    bool testerMode;

    /** TESTERの全通貨事前分析が完了し保存可能な場合true。 */
    bool testerSaveGateOpen;

    /** M5 TESTER保存開始前の直近準備確認サーバー時刻。 */
    datetime lastTesterWarmupTime;

    /** M5 TESTER保存開始前の間引き区間へ入った場合true。 */
    bool testerWarmupActive;

    /** TESTERで観測保存を開始するサーバー時刻。 */
    datetime observationTesterSaveStartTime;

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

#endif // MSTNG_ZZE_OBSERVATION_TESTER_SAVE_GATE_MQH

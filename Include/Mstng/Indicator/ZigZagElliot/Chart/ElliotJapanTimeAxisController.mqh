//+------------------------------------------------------------------+
//|                                ElliotJapanTimeAxisController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_ELLIOT_JAPAN_TIME_AXIS_CONTROLLER_MQH
#define MSTNG_ZZE_ELLIOT_JAPAN_TIME_AXIS_CONTROLLER_MQH

#include <Mstng\Common\DrawSyncPolicy.mqh>
#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Draw\Info\DrawZigZagElliotInfoLayout.mqh>
#include <Mstng\Indicator\JapanTimeAxisView.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\AuxiliaryUpdateSchedule.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ElliotAuxiliaryTiming.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 日本時間軸の生成・定期更新・履歴再計算後の強制更新を管理する。
 */
class ElliotJapanTimeAxisController {
public:
    /**
     * 時間軸未作成の状態から開始する。
     */
    ElliotJapanTimeAxisController() {
        this.japanTimeAxisView = NULL;
        this.initialDelayMs = 0;
        this.timeAxisFullUpdatePending = false;
        this.lastTimeAxisFullUpdateTick = 0;
    }

    /**
     * 日本時間軸を作成し、次回の全体更新の基準時刻を記録する。
     */
    bool initialize(MarketContext &fromMarketContext, const int fromInfoRightDistance) {
        this.japanTimeAxisView = new JapanTimeAxisView(fromMarketContext);

        if (this.japanTimeAxisView == NULL) {
            return false;
        }

        if (!Util::isStrategyTester()) {
            this.japanTimeAxisView.enableScheduledChecks();
        }

        this.japanTimeAxisView.setRemainingXDistance(
            DrawZigZagElliotInfoLayout::getXDistance(fromInfoRightDistance)
        );
        // 初回の補助描画だけを端末・チャートごとに分散する。テスターは即時表示する。
        this.initialDelayMs = 0;
        if (!Util::isStrategyTester()) {
            this.initialDelayMs = DrawSyncPolicy::getDisplayShift() % 3 * 1000;
        }

        this.japanTimeAxisView.create(this.initialDelayMs > 0);
        this.timeAxisFullUpdatePending = this.initialDelayMs > 0;
        this.lastTimeAxisFullUpdateTick = GetTickCount64();

        return true;
    }

    /**
     * 時間軸を再作成せず、残り時間の位置を変更する。
     */
    void repositionRemainingTime(const int fromXDistance) {
        if (this.japanTimeAxisView != NULL) {
            this.japanTimeAxisView.setRemainingXDistance(fromXDistance);
            this.japanTimeAxisView.updateRemainingTime();
        }
    }

    /**
     * 日本時間軸の削除通知を次回の更新へ反映する。
     */
    void noticeAxisDeletion(const string fromName) {
        if (this.japanTimeAxisView != NULL) {
            this.japanTimeAxisView.noticeAxisDeletion(fromName);
        }
    }

    /**
     * 通常チャートの履歴再計算を次のタイマー更新へ反映する。
     */
    void requestFullUpdate() {
        this.timeAxisFullUpdatePending = true;
    }

    /**
     * 日本時間軸の定期確認と毎回の残り時間更新をまとめて計測する。
     */
    void update(ElliotAuxiliaryTiming *fromTiming) {
        if (this.japanTimeAxisView != NULL) {
            const ulong fullUpdateIntervalMilliseconds = 60000;
            ulong currentTick = GetTickCount64();
            if (this.initialDelayMs > 0 && currentTick >= this.lastTimeAxisFullUpdateTick
                    && currentTick - this.lastTimeAxisFullUpdateTick < this.initialDelayMs) {
                return;
            }

            this.initialDelayMs = 0;
            bool forceTimeAxisUpdate = this.timeAxisFullUpdatePending
                || AuxiliaryUpdateSchedule::isDue(currentTick, this.lastTimeAxisFullUpdateTick,
                    fullUpdateIntervalMilliseconds, ChartID(), 3, Util::isStrategyTester());

            ulong startMicroseconds = GetMicrosecondCount();
            this.japanTimeAxisView.updateTimeAxis(forceTimeAxisUpdate);
            this.japanTimeAxisView.updateRemainingTime();
            ulong elapsedMicroseconds = GetMicrosecondCount() - startMicroseconds;
            fromTiming.recordSlowOperation(stageJapanTimeAxis, elapsedMicroseconds);
            bool isSucceeded = this.japanTimeAxisView.isTimeAxisUpdateSucceeded()
                && this.japanTimeAxisView.isRemainingTimeUpdateSucceeded();
            string updateMode = this.japanTimeAxisView.getLastUpdateMode();
            if (!isSucceeded) {
                updateMode = "再試行";
            }

            fromTiming.recordProcessingTime(processingJapanTime, elapsedMicroseconds, isSucceeded, updateMode);

            if (forceTimeAxisUpdate) {
                // 取得・描画失敗後の再試行待ちはView側が保持する。
                this.timeAxisFullUpdatePending = false;
                this.lastTimeAxisFullUpdateTick = currentTick;
            }
        }
    }

    /**
     * 初期化途中の終了や再初期化でも、所有する時間軸だけを解放する。
     */
    void destroy() {
        if (this.japanTimeAxisView != NULL) {
            this.japanTimeAxisView.destroy();
            delete this.japanTimeAxisView;
            this.japanTimeAxisView = NULL;
        }

        this.timeAxisFullUpdatePending = false;
        this.lastTimeAxisFullUpdateTick = 0;
    }

private:
    /** 日本時間軸表示。 */
    JapanTimeAxisView *japanTimeAxisView;

    /** 初回だけ適用する補助描画の待ち時間。 */
    ulong initialDelayMs;

    /** 通常チャートの履歴再計算後、日本時間軸の強制更新待ちの場合true。 */
    bool timeAxisFullUpdatePending;

    /** 日本時間軸の強制更新を最後に試行した経過ミリ秒。 */
    ulong lastTimeAxisFullUpdateTick;
};

#endif // MSTNG_ZZE_ELLIOT_JAPAN_TIME_AXIS_CONTROLLER_MQH

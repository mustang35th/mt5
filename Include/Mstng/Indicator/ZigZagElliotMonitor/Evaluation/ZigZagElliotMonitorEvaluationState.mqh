//+------------------------------------------------------------------+
//|                           ZigZagElliotMonitorEvaluationState.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_MONITOR_EVALUATION_STATE_MQH
#define MSTNG_ZIGZAG_ELLIOT_MONITOR_EVALUATION_STATE_MQH

#include <Mstng\Indicator\ZigZagElliot\Observation\M5BarTime.mqh>

/**
 * 1通貨の評価対象足・固定M5・再試行期限・処理済み足を管理する。
 * 時計や価格系列は呼出側で取得し、進捗表示・シグナル回数・分析資源は所有しない。
 */
class ZigZagElliotMonitorEvaluationState {
public:
    /**
     * 未評価で直ちに確認可能な状態を設定する。
     */
    ZigZagElliotMonitorEvaluationState() {
        this.reset();
    }

    /**
     * 初回・監視再開・対象への再参加時に、現在足を再確認できる状態へ戻す。
     */
    void reset() {
        this.lastProcessedBarTime = 0;
        this.evaluationBarTime = 0;
        this.targetM5BarTime = 0;
        this.nextRetryTick = 0;
    }

    /**
     * 処理済み足と再試行間隔内を除き、今回の評価を受け付ける。
     * 別の正の監視足の時刻なら再試行期限を待たず対象M5を固定し直す。
     * 足時刻が未取得の場合も再試行期限を更新し、既存の対象時刻は保持する。
     */
    bool tryBegin(const datetime fromBarTime, const ulong fromNowTick, const int fromRetrySeconds) {
        if (this.isProcessed(fromBarTime)) {
            return false;
        }

        bool isNewEvaluationBar = fromBarTime > 0 && fromBarTime != this.evaluationBarTime;
        if (!isNewEvaluationBar && !this.isRetryDue(fromNowTick)) {
            return false;
        }

        this.nextRetryTick = fromNowTick + (ulong)fromRetrySeconds * 1000;
        if (isNewEvaluationBar) {
            this.evaluationBarTime = fromBarTime;
            this.targetM5BarTime = M5BarTime::getBarTime(fromBarTime);
        }

        return true;
    }

    /**
     * 結果が完了し、正の足時刻を持つ場合だけ処理済みとして記録する。
     * 準備待ち・エラーでは、同じ対象足を再試行できる状態を維持する。
     */
    void complete(const bool fromCompleted, const datetime fromBarTime) {
        if (fromCompleted && fromBarTime > 0) {
            this.lastProcessedBarTime = fromBarTime;
        }
    }

    /**
     * 正の対象足が処理済みかを返す。
     */
    bool isProcessed(const datetime fromBarTime) const {
        return fromBarTime > 0 && fromBarTime == this.lastProcessedBarTime;
    }

    /**
     * 同じ足の不足データや未解決銘柄を再確認できる時刻かを返す。
     */
    bool isRetryDue(const ulong fromNowTick) const {
        return fromNowTick >= this.nextRetryTick;
    }

    /**
     * 現在評価している監視足の開始時刻を返す。
     */
    datetime getEvaluationBarTime() const {
        return this.evaluationBarTime;
    }

    /**
     * 監視足評価へ固定したM5開始時刻を返す。
     */
    datetime getTargetM5BarTime() const {
        return this.targetM5BarTime;
    }

private:
    /** 判定を完了した監視足の開始時刻。 */
    datetime lastProcessedBarTime;

    /** 現在評価している監視足の開始時刻。 */
    datetime evaluationBarTime;

    /** 今回の監視足評価へ固定したM5開始時刻。 */
    datetime targetM5BarTime;

    /** 次に不足データを再確認できる経過ミリ秒。 */
    ulong nextRetryTick;
};

#endif // MSTNG_ZIGZAG_ELLIOT_MONITOR_EVALUATION_STATE_MQH

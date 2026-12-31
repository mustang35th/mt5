//+------------------------------------------------------------------+
//|                                        DrawObjectCheckBudget.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_OBJECT_CHECK_BUDGET_MQH
#define MSTNG_DRAW_OBJECT_CHECK_BUDGET_MQH

#include <Mstng\Draw\Cache\DrawChartActivity.mqh>
#include <Mstng\Draw\Cache\DrawObjectAuditSettings.mqh>

/**
 * 波動とZigZagの確認時間を管理する。共有するのは同一描画の残り時間と優先順だけで、
 * 最初の照会時刻はそれぞれの巡回で取り直す。
 */
class DrawObjectCheckBudget {
public:
    /**
     * 同じ描画のZigZag線と波動に合計5msを割り当てる。
     * 前回の線確認で使い切った場合は、今回だけ波動を優先する。
     */
    static void beginPair() {
        paired = true;
        remainingChecks = drawAuditPairChecks;
        reservedChecks = drawAuditPairChecks / 2;
        remainingUs = drawAuditBudgetUs;
        limitUs = drawAuditLineBudgetUs;
        if (wavesFirst) {
            limitUs = 0;
        }
    }

    /**
     * 線の照合だけを差し引き、途中の描画やラベル計算は予算に含めない。
     */
    static void beginWaves() {
        reservedChecks = 0;
        wavesFirst = remainingUs == 0;
        limitUs = remainingUs;
    }

    /**
     * 単独の描画では従来の5msを適用する。
     */
    static void endPair() {
        paired = false;
    }

    /**
     * 通常版のZigZag線・波動を組み合わせて確認している場合true。
     */
    static bool isPaired() { return paired; }

    /**
     * 確認開始前の状態へ戻す。
     */
    void reset() {
        this.started = false;
    }

    /**
     * 同時描画で今回の割当が空なら、巡回位置を進めず次回へ回す。
     */
    bool isBlocked() {
        return paired && limitUs == 0;
    }

    /**
     * 通常の組み合わせ描画でだけ、多数のラベルの巡回間隔を延ばす。
     */
    static ulong slotMillis(const int fromCount) {
        if (paired && fromCount > drawAuditNormalThreshold) {
            return drawAuditLargeWaveSlotMs;
        }

        if (paired) {
            return drawAuditPairedSlotMs;
        }

        return drawAuditWaveSlotMs;
    }

    /**
     * 定期確認の開始時に上限を決める。削除通知による確認には適用しない。
     */
    void beginScheduled(const bool fromQuiet, const bool fromNotifiedLines = false) {
        this.scheduledRemaining = 0;
        if (!DrawChartActivity::isBackground()) {
            return;
        }

        if (fromNotifiedLines) {
            this.scheduledRemaining = drawAuditBackgroundLineChecks;
        } else if (fromQuiet) {
            this.scheduledRemaining = drawAuditBackgroundChecks;
        }
    }

    /**
     * 定期確認を1件消化し、次の位置を取得する前に中断すべきか返す。
     */
    bool reachedScheduledLimit() {
        if (this.scheduledRemaining <= 0) {
            return false;
        }

        this.scheduledRemaining--;

        return this.scheduledRemaining == 0;
    }

    /**
     * 最初の照会からの経過時間で、次の照会を開始できるか判断する。
     */
    bool canCheck() {
        if (paired) {
            if (remainingChecks <= reservedChecks) {
                return false;
            }

            remainingChecks--;
        }

        ulong now = GetMicrosecondCount();
        if (!this.started) {
            this.started = true;
            this.startMicros = now;

            return true;
        }

        return now >= this.startMicros && now - this.startMicros < drawAuditBudgetUs
            && (!paired || now - this.startMicros < limitUs);
    }

    /**
     * 欠落で途中終了した場合も、実際に照合した時間だけを差し引く。
     */
    void finish() {
        if (!paired || !this.started) {
            return;
        }

        ulong now = GetMicrosecondCount();
        if (now < this.startMicros || now - this.startMicros >= remainingUs) {
            remainingUs = 0;
        } else {
            remainingUs -= now - this.startMicros;
        }
    }

private:
    /** 背面での定期確認の残件数。開始時の0は件数制限なし。 */
    int scheduledRemaining;

    /** 同じ描画で残っている存在確認の上限。 */
    static int remainingChecks;

    /** 後続の波動要素に確保する件数。 */
    static int reservedChecks;

    /** 同じインジケーターの直列描画で時間を共有中の場合true。 */
    static bool paired;

    /** 線の照合で時間を使い切り、次回は波動から確認する場合true。 */
    static bool wavesFirst;

    /** 2種類の照合に残っている合計時間（マイクロ秒）。 */
    static ulong remainingUs;

    /** 現在の照合に使える時間（マイクロ秒）。 */
    static ulong limitUs;

    /** 今回の描画で存在確認を開始した場合true。 */
    bool started;

    /** 今回の最初の存在確認の開始時刻。マイクロ秒。 */
    ulong startMicros;
};

int DrawObjectCheckBudget::remainingChecks = 0;
int DrawObjectCheckBudget::reservedChecks = 0;
bool DrawObjectCheckBudget::paired = false;
bool DrawObjectCheckBudget::wavesFirst = false;
ulong DrawObjectCheckBudget::remainingUs = 0;
ulong DrawObjectCheckBudget::limitUs = 0;

#endif // MSTNG_DRAW_OBJECT_CHECK_BUDGET_MQH

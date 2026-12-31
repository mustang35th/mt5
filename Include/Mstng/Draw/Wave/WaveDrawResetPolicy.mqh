//+------------------------------------------------------------------+
//|                                          WaveDrawResetPolicy.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_WAVE_DRAW_RESET_POLICY_MQH
#define MSTNG_WAVE_DRAW_RESET_POLICY_MQH

/** 自動復旧を開始する連続反映失敗回数。 */
const int waveResetFailureLimit = 3;

/** 自動復旧の最短間隔（ミリ秒）。 */
const ulong waveResetCooldownMs = 60000;

/**
 * 波動の書込失敗だけを数え、自動復旧の連続実行を抑える。
 */
class WaveDrawResetPolicy {
public:
    /**
     * 初回の復旧は待機しない。
     */
    WaveDrawResetPolicy() {
        this.failures = 0;
        this.nextReset = 0;
    }

    /**
     * 端点の履歴待ちは書込失敗に含めない。
     */
    void recordResult(const bool fromSucceeded) {
        if (fromSucceeded) {
            this.failures = 0;
        } else if (this.failures < waveResetFailureLimit) {
            this.failures++;
        }
    }

    /**
     * 連続失敗が上限に達し、待機時間が過ぎていれば自動復旧を予約する。
     */
    bool takeAutomatic() {
        if (this.failures < waveResetFailureLimit) {
            return false;
        }

        ulong now = GetTickCount64();
        if (now < this.nextReset) {
            return false;
        }

        this.nextReset = now + waveResetCooldownMs;

        return true;
    }

    /**
     * 手動復旧時も自動復旧の待機期限は維持する。
     */
    void clearFailures() {
        this.failures = 0;
    }

private:
    /** 連続反映失敗回数。 */
    int failures;

    /** 次に自動復旧できる端末時刻（ミリ秒）。 */
    ulong nextReset;
};

#endif // MSTNG_WAVE_DRAW_RESET_POLICY_MQH

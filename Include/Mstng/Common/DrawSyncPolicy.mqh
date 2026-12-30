//+------------------------------------------------------------------+
//|                                               DrawSyncPolicy.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_SYNC_POLICY_MQH
#define MSTNG_DRAW_SYNC_POLICY_MQH

/**
 * 描画の同期取得と存在確認で共通の遅延基準・チャート別巡回枠を決める。
 * 単独の同期取得と巡回全体で測定した時間を、同じ単位で判定する。
 */
class DrawSyncPolicy {
public:
    /**
     * 同期取得または巡回全体が20ms以上かかった場合に後続の処理を分散する。
     */
    static bool isSlow(const ulong fromElapsedUs) {
        return fromElapsedUs >= 20000;
    }

    /**
     * 通常版の分析と同じ端末・チャート別の担当秒と周期を受け取る。単独表示は未指定のまま使う。
     */
    static void setAnalysisSlot(const int fromSlot, const int fromSlotSeconds) {
        analysisSlot = -1;
        displayShift = 0;
        if (fromSlot < 0 || fromSlot >= fromSlotSeconds) {
            return;
        }

        analysisSlot = fromSlot;
        slotSeconds = (ulong)fromSlotSeconds;
    }

    /**
     * 通常起動時に一度だけ端末とチャートから補助表示のずれを求める。
     * 分析枠・エントリーの期限には使用しない。
     */
    static void setDisplayShift(const string fromPath, const long fromChart) {
        displayShift = 0;
        if (analysisSlot < 0 || fromPath == "") {
            return;
        }

        ulong mixed = (ulong)fromChart % 1000003;
        int length = StringLen(fromPath);
        for (int i = 0; i < length; i++) {
            mixed = (mixed * 131 + (ulong)StringGetCharacter(fromPath, i)) % 1000003;
        }

        displayShift = (mixed * 7919) % 30000;
    }

    /**
     * 定期描画の周期内でのみ使用する時刻のずれを返す。
     */
    static ulong getDisplayShift() { return displayShift; }

    /**
     * 同一チャートの定期確認を上下FIT、時間軸、パネル、気配、波動の順に分散する。
     * 期限後に担当秒を逃しても、次の呼び出しで実行する。
     */
    static bool auditDue(const ulong fromNow, const ulong fromLast, const ulong fromInterval, const ulong fromSlot) {
        if (fromLast == 0 || fromNow < fromLast) {
            return true;
        }

        ulong elapsed = fromNow - fromLast;
        if (elapsed < fromInterval) {
            return false;
        }

        if (displayShift == 0 || elapsed - fromInterval >= 5000) {
            return true;
        }

        ulong due = fromLast + fromInterval + displayShift;
        ulong slot = (due / 1000) % 5;
        ulong offset = (fromSlot + 5 - slot) % 5;

        return (fromNow + displayShift) / 1000 >= due / 1000 + offset;
    }

    /**
     * 上下FITの確認間隔が最大になる安定回数を返す。
     */
    static int idleFitCheckLimit() { return 4; }

    /**
     * 上下FITを端末別にずらして再確認する。安定時は前面で最大30秒、背面・最小化時は最大60秒まで延ばす。
     */
    static bool idleFitDue(const ulong fromNow, const ulong fromPrevious, const bool fromUnchanged = false,
            const int fromStableChecks = 0, const bool fromMinimized = false, const bool fromBehind = false) {
        const ulong minimumGapMs = 1000;
        ulong interval = idleFitInterval(fromUnchanged, fromStableChecks, fromMinimized, fromBehind);

        if (fromNow < fromPrevious || fromNow - fromPrevious >= interval) {
            return true;
        }

        return displayShift > 0 && fromNow - fromPrevious >= minimumGapMs
            && (fromNow + displayShift) / interval != (fromPrevious + displayShift) / interval;
    }

    /**
     * 通常チャートごとに設定された波動分析の担当秒か判定する。
     */
    static bool isLiveAnalysisSlot(const ulong fromNow) {
        return isAnalysisOffset(fromNow, 0);
    }

    /**
     * 通常版は分析の翌秒を時間軸に割り当てる。単独表示では従来の3秒周期を使う。
     */
    static bool isAxisSlot(const ulong fromNow, const long fromChartId) {
        if (analysisSlot >= 0) {
            return isAnalysisOffset(fromNow, 1);
        }

        const ulong slots = 3;

        return (fromNow / 1000) % slots == (ulong)fromChartId % slots;
    }

    /**
     * 波動分析と時間軸確認の担当秒では、保存観測の状態欄の定期確認を後に回す。
     */
    static bool skipStatusSlot(const ulong fromNow, const long fromChartId) {
        return isAnalysisOffset(fromNow, 0) || isAxisSlot(fromNow, fromChartId);
    }

    /**
     * 静止中は前回の確認から3秒以上空け、担当枠を逃しても5秒で再開する。
     */
    static bool isAxisDue(const ulong fromNow, const ulong fromPrevious, const long fromChartId) {
        if (fromPrevious == 0 || fromNow < fromPrevious) {
            return true;
        }

        ulong elapsed = fromNow - fromPrevious;

        if (elapsed < 3000) {
            return false;
        }

        if (elapsed >= 5000 || isAxisSlot(fromNow, fromChartId)) {
            return true;
        }

        // 初回や操作直後の確認が担当秒の直前なら、一度だけ中間の枠を使い次回から担当秒に揃える。
        return analysisSlot >= 0 && !isAxisSlot(fromPrevious, fromChartId)
            && isAnalysisOffset(fromNow, 3);
    }

private:
    /** 補助描画用の位相。通常版の実時間タイマー以外は0。 */
    static ulong displayShift;

    /** 通常版の分析枠。未指定は-1。 */
    static int analysisSlot;

    /** 通常版の分析枠を一巡する秒数。 */
    static ulong slotSeconds;

    /**
     * 表示状態と連続して変化がなかった回数から上下FITの確認間隔を決める。
     */
    static ulong idleFitInterval(const bool fromUnchanged, const int fromStableChecks,
            const bool fromMinimized, const bool fromBehind) {
        const ulong activeMs = 5000;
        const ulong unchangedMs = 10000;
        const ulong stableMs = 20000;
        const ulong idleMs = 30000;
        const ulong behindFirstMs = 15000;
        const ulong backgroundMs = 60000;
        const int stableChecks = 2;

        ulong interval = activeMs;
        if (fromUnchanged) {
            interval = unchangedMs;
            if ((fromBehind || fromMinimized) && fromStableChecks >= stableChecks) {
                interval = backgroundMs;
            } else if (fromMinimized || fromStableChecks >= idleFitCheckLimit()) {
                interval = idleMs;
            } else if (fromBehind) {
                interval = behindFirstMs;
            } else if (fromStableChecks >= stableChecks) {
                interval = stableMs;
            }
        }

        return interval;
    }

    /**
     * 分析の担当秒を基準に、周期をまたぐ描画枠を判定する。
     */
    static bool isAnalysisOffset(const ulong fromNow, const int fromOffset) {
        return analysisSlot >= 0 && (fromNow / 1000) % slotSeconds == (ulong)(analysisSlot + fromOffset) % slotSeconds;
    }
};

int DrawSyncPolicy::analysisSlot = -1;
ulong DrawSyncPolicy::displayShift = 0;
ulong DrawSyncPolicy::slotSeconds = 0;

#endif // MSTNG_DRAW_SYNC_POLICY_MQH

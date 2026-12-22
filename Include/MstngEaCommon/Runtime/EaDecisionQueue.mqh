//+------------------------------------------------------------------+
//|                                              EaDecisionQueue.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_RUNTIME_EADECISIONQUEUE_MQH
#define MSTNGEACOMMON_RUNTIME_EADECISIONQUEUE_MQH

/**
 * M5・M15・H1で保存待ちの確定判定を扱う。再保存から戦略判定や発注へは戻らない。
 */
class EaDecisionQueue {
public:
    /**
     * 監査用に確定したSKIPを最大256件まで保持する。
     * @return 上限到達または配列確保失敗時は既存の記録を残してfalse。
     */
    template<typename Decision>
    static bool append(Decision &fromQueue[], const Decision &fromDecision) {
        int queueSize = ArraySize(fromQueue);
        if (queueSize >= 256 || ArrayResize(fromQueue, queueSize + 1) != queueSize + 1) {
            return false;
        }

        fromQueue[queueSize] = fromDecision;

        return true;
    }

    /**
     * 先頭から保存し、失敗した記録以降は次回の再試行用に残す。
     * @return 保存待ちがなくなればtrue。先頭の保存に失敗したらfalse。
     */
    template<typename Decision, typename Persistence>
    static bool flush(Decision &fromQueue[], const long fromRunId, Persistence &fromPersistence) {
        while (ArraySize(fromQueue) > 0) {
            if (!fromPersistence.saveDecision(fromRunId, fromQueue[0])) {
                return false;
            }

            int queueSize = ArraySize(fromQueue);
            for (int i = 1; i < queueSize; i++) {
                fromQueue[i - 1] = fromQueue[i];
            }

            ArrayResize(fromQueue, queueSize - 1);
        }

        return true;
    }
};

#endif

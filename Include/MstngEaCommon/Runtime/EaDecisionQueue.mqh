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
        int size = ArraySize(fromQueue);
        int saved = 0;
        while (saved < size && fromPersistence.saveDecision(fromRunId, fromQueue[saved])) {
            saved++;
        }

        // 先頭の保存失敗時は触らず、途中失敗時だけ残りを一度詰める。
        if (saved > 0) {
            for (int i = saved; i < size; i++) {
                fromQueue[i - saved] = fromQueue[i];
            }

            ArrayResize(fromQueue, size - saved);
        }

        return saved == size;
    }

    /**
     * 監査文字列の確定失敗時も記録は残し、容量不足時は既存の待機分を優先する。
     */
    template<typename Decision>
    static bool appendSealed(Decision &fromQueue[], const Decision &fromDecision,
            const bool fromSealed, bool &fromAuditStateLost) {
        if (!fromSealed) {
            fromAuditStateLost = true;
        }

        if (!append(fromQueue, fromDecision)) {
            fromAuditStateLost = true;

            return false;
        }

        return true;
    }

    /**
     * 有効なRunで管理権がある場合だけ再試行し、保存失敗時はDBの復旧を待つ。
     */
    template<typename Decision, typename Persistence, typename OperationLogger>
    static void flushPending(Decision &fromQueue[], const long fromRunId, Persistence &fromPersistence,
            bool &fromDatabaseReady, const bool fromLeaseLost, OperationLogger &fromLogger,
            const string fromCaller) {
        if (!fromDatabaseReady || fromLeaseLost || fromRunId <= 0) {
            return;
        }

        if (!flush(fromQueue, fromRunId, fromPersistence)) {
            fromDatabaseReady = false;
            fromLogger.error(fromCaller, fromPersistence.getLastError());
        }
    }
};

#endif

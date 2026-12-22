//+------------------------------------------------------------------+
//|                                         H1EaWarmupController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGH1EA_RUNTIME_H1EAWARMUPCONTROLLER_MQH
#define MSTNGH1EA_RUNTIME_H1EAWARMUPCONTROLLER_MQH

#include <Mstng\Database\Service\H1EaPersistenceService.mqh>

/**
 * 全通貨テスターの予約Leaseを管理し、DB更新成功後だけ予約状態を切り替える。
 */
class H1EaWarmupController {
public:
    /**
     * 通常Leaseから予約へ移行する。
     */
    static bool begin(H1EaPersistenceService &fromStore, H1EaRunEntity &fromRun, bool &fromActive) {
        if (!fromStore.beginTesterWarmupLease(fromRun, TimeLocal())) {
            return false;
        }

        fromActive = true;

        return true;
    }

    /**
     * 予約中の更新は1時間間隔とし、更新時だけ管理権限を再評価させる。
     */
    static bool maintain(H1EaPersistenceService &fromStore, H1EaRunEntity &fromRun, bool &fromRefreshed) {
        datetime now = TimeLocal();
        fromRefreshed = false;
        if ((long)now < fromRun.heartbeatAt + 3600) {
            return true;
        }

        fromRefreshed = fromStore.heartbeatTesterWarmupLease(fromRun, now);

        return fromRefreshed;
    }

    /**
     * 通常Leaseの復元に失敗した場合は予約中のまま保護・発注を抑止する。
     */
    static bool end(H1EaPersistenceService &fromStore, H1EaRunEntity &fromRun,
            const string fromFile, const bool fromReady, bool &fromActive) {
        if ((!fromReady && !fromStore.open(fromFile, false))
                || !fromStore.endTesterWarmupLease(fromRun, TimeLocal())) {
            return false;
        }

        fromActive = false;

        return true;
    }
};

#endif

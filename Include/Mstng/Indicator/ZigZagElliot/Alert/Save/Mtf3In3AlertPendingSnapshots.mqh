//+------------------------------------------------------------------+
//|                                 Mtf3In3AlertPendingSnapshots.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_MTF3_IN3_ALERT_PENDING_SNAPSHOTS_MQH
#define MSTNG_ZZE_MTF3_IN3_ALERT_PENDING_SNAPSHOTS_MQH

#include <Arrays\ArrayObj.mqh>
#include <Mstng\Database\ZigZagElliotAlertDatabaseContext.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Mtf3In3AlertSymbolState.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Save\Mtf3In3AlertAllRun.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 通貨別に固定したSnapshotを通貨順に保存する。失敗時は未保存分を残し、保存済みだけを解放する。
 */
class Mtf3In3AlertPendingSnapshots {
public:
    /**
     * Returns true when at least one staged snapshot exists.
     *
     * @return True when a staged snapshot exists.
     */
    static bool hasPendingSnapshots(CArrayObj &fromStates) {
        for (int i = 0; i < fromStates.Total(); i++) {
            Mtf3In3AlertSymbolState *state = fromStates.At(i);

            if (state != NULL && state.hasPendingSnapshot) {
                return true;
            }
        }

        return false;
    }

    /**
     * Saves all staged Alerts under the same Run ID.
     *
     * @return True when every staged snapshot was saved.
     */
    static bool savePendingSnapshots(
        CArrayObj &fromStates,
        Mtf3In3AlertAllRun &fromRun,
        Logger &fromLogger
    ) {
        if (!fromRun.databaseReady || fromRun.databaseContext == NULL) {
            return false;
        }

        ZigZagElliotAlertPersistenceService *persistenceService =
            fromRun.databaseContext.getPersistenceService();

        if (persistenceService == NULL) {
            return false;
        }

        for (int i = 0; i < fromStates.Total(); i++) {
            Mtf3In3AlertSymbolState *state = fromStates.At(i);

            if (state == NULL || !state.hasPendingSnapshot) {
                continue;
            }

            if (!persistenceService.saveSnapshot(
                    state.pendingSnapshot.alert,
                    state.pendingSnapshot.timeFrames,
                    state.pendingSnapshot.points,
                    state.pendingSnapshot.correction,
                    state.pendingSnapshot.correctedTimeFrames,
                    state.pendingSnapshot.correctedPoints
                )) {
                fromLogger.error(
                    __FUNCTION__,
                    "all-symbol Alert database save failed symbol="
                        + state.symbolName
                );

                return false;
            }

            state.lastSavedH1BarTime =
                state.pendingSnapshot.alert.currentBarTime;
            state.clearPendingSnapshot();
            fromRun.totalSavedCount++;
        }

        return true;
    }

    /**
     * Counts staged snapshots that were not saved.
     *
     * @return Number of pending snapshots.
     */
    static int countPendingSnapshots(CArrayObj &fromStates) {
        int pendingCount = 0;

        for (int i = 0; i < fromStates.Total(); i++) {
            Mtf3In3AlertSymbolState *state = fromStates.At(i);

            if (state != NULL && state.hasPendingSnapshot) {
                pendingCount++;
            }
        }

        return pendingCount;
    }
};

#endif // MSTNG_ZZE_MTF3_IN3_ALERT_PENDING_SNAPSHOTS_MQH

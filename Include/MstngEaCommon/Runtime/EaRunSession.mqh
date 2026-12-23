//+------------------------------------------------------------------+
//|                                                 EaRunSession.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_EA_RUN_SESSION_MQH
#define MSTNG_EA_RUN_SESSION_MQH

#include <MstngEaCommon\Runtime\EaClock.mqh>

/**
 * 3EAのRun取得・管理権の確認・定期更新をまとめる。
 * 失効したRunでは再接続せず、取引の復元や保護の許可は各EAで判断する。
 */
template<typename StoreType, typename RunType, typename LoggerType>
class EaRunSession {
protected:
    /**
     * 初回の復旧期限を確認し、DBを開いて自分のRunを取得・照合する。
     * @param fromPreparation H1全通貨の親が事前にスキーマを準備している場合true。
     */
    bool openRun(const string fromFileName, const datetime fromStartedAt,
            const bool fromPreparation, const string fromCaller) {
        if (this.leaseLost) {
            return false;
        }

        if (this.run.id == 0 && TimeLocal() >= fromStartedAt + 60) {
            this.leaseLost = true;
            this.logger.error(fromCaller, "INITIAL_DB_RECOVERY_DEADLINE_EXPIRED");

            return false;
        }

        if (!this.persistence.open(fromFileName, this.run.id == 0 && !fromPreparation)) {
            return false;
        }

        if (this.run.id == 0 && !this.persistence.acquireRun(this.run)) {
            if (this.persistence.getLastError() == "RUN_CONTEXT_ALREADY_ACTIVE") {
                this.leaseLost = true;
            }

            return false;
        }

        if (!this.persistence.hasLease(this.run.id, TimeLocal())) {
            if (this.persistence.getLastError() == "LEASE_NOT_OWNED") {
                this.leaseLost = true;
            }

            return false;
        }

        return true;
    }

    /**
     * 期限切れを先に検出し、更新失敗時は再接続可能な障害と管理権喪失を区別する。
     * H1全通貨の準備中は取引の復元前も取得済みのRunを維持する。
     */
    void maintainLease(const int fromHeartbeatSeconds, const bool fromPreparation,
            const string fromCaller, const string fromExpiredMessage) {
        datetime now = TimeLocal();
        if (this.run.id > 0 && this.run.leaseExpiresAt <= now && !this.leaseLost) {
            this.leaseLost = true;
            this.logger.error(fromCaller, fromExpiredMessage);
        }

        bool heartbeatDue = (this.databaseReady || (fromPreparation && this.run.id > 0)) && !this.leaseLost
            && now >= this.run.heartbeatAt + fromHeartbeatSeconds;
        if (heartbeatDue && !this.persistence.heartbeat(this.run, now)) {
            if (!this.persistence.hasLease(this.run.id, now)
                    && this.persistence.getLastError() == "LEASE_NOT_OWNED") {
                this.leaseLost = true;
            }

            this.databaseReady = false;
            this.logger.error(fromCaller, "HEARTBEAT_FAILED");
        }
    }

    /**
     * 管理権の反映後に再接続・保存の周期だけを制限する。
     */
    bool beginMaintenance(const ulong fromIntervalMilliseconds) {
        if (EaClock::milliseconds() < this.nextMaintenanceTick) {
            return false;
        }

        this.nextMaintenanceTick = EaClock::milliseconds() + fromIntervalMilliseconds;

        return true;
    }

    /** 時間足別の運用ログ。 */
    LoggerType logger;

    /** EA専用DBと共通TradeStoreの接続。 */
    StoreType persistence;

    /** 今回のLease所有Run。 */
    RunType run;

    /** DBとRunが使用可能な場合true。 */
    bool databaseReady;

    /** 一度失効した管理権は同Run内で復活させない。 */
    bool leaseLost;

    /** 次回DB再接続・保存の試行時刻。 */
    ulong nextMaintenanceTick;
};

#endif // MSTNG_EA_RUN_SESSION_MQH

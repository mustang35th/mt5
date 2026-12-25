//+------------------------------------------------------------------+
//|                                ZigZagElliotEaHandoverManager.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_EA_HANDOVER_MANAGER_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_EA_HANDOVER_MANAGER_MQH

#include <Mstng\ExpertAdvisor\ZigZagElliotEa\ZigZagElliotEaHandover.mqh>
#include <Mstng\ExpertAdvisor\ZigZagElliotEa\ZigZagElliotEaScopeHistory.mqh>
#include <Mstng\Log\Logger.mqh>
#include <MstngEaCommon\Runtime\EaSymbolRegistry.mqh>

/**
 * 銘柄ごとのロックと旧時間足の保護をまとめ、引継ぎが終わった銘柄を通知する。
 */
class ZigZagElliotEaHandoverManager {
public:
    /**
     * 解放対象と引継ぎ中の銘柄数を初期化する。
     */
    ZigZagElliotEaHandoverManager() {
        this.targetCount = 0;
        this.count = 0;
        this.pending = 0;
    }

    /**
     * 初期化に失敗した銘柄も終了時の解放対象に含める。
     */
    bool initialize(const ZigZagElliotEaScope fromScope, EaSymbolRegistry &fromSymbols,
            const int fromTarget, const ZigZagElliotEaConfig &fromConfig, Logger &fromLogger, const string fromMethod) {
        if (this.count != 0 || fromTarget < 1 || fromTarget > MSTNG_EA_SYMBOL_COUNT) {
            return false;
        }

        string previous[];
        if (!this.history.load(previous)) {
            fromLogger.error(fromMethod, "SCOPE_HISTORY_READ_FAILED");
            return false;
        }

        // ロック取得後は管理中のインスタンスを移動しない。
        int capacity = fromTarget + ArraySize(previous);
        if (ArrayResize(this.handover, capacity) != capacity) {
            fromLogger.error(fromMethod, "HANDOVER_ALLOCATION_FAILED");
            return false;
        }

        this.targetCount = fromTarget;
        for (int i = 0; i < fromTarget; i++) {
            string symbol = _Symbol;
            if (fromScope == ZIGZAG_ELLIOT_ALL_SYMBOLS) {
                symbol = fromSymbols.nameAt(i);
            }

            this.count++;
            if (!this.handover[i].initialize(symbol, fromConfig)) {
                fromLogger.error(fromMethod, "LOCK_OR_HANDOVER_FAILED: " + symbol);
                return false;
            }

            if (this.handover[i].active()) {
                this.pending++;
                fromLogger.info(fromMethod, "ENTRY_SUSPENDED: " + symbol);
            }
        }

        return this.restoreExcluded(previous, fromConfig, fromLogger, fromMethod);
    }

    /**
     * 保護専用の銘柄を除いた監視対象数を返す。
     */
    int size() const { return this.targetCount; }

    /**
     * 監視対象の銘柄だけ新規判定の再開を許可する。
     */
    bool isTarget(const string fromSymbol) const {
        for (int i = 0; i < this.targetCount; i++) {
            if (this.handover[i].getSymbol() == fromSymbol) {
                return true;
            }
        }

        return false;
    }

    /**
     * 次回起動では監視対象と保護中の銘柄を再照合する。
     */
    bool saveScope() {
        string names = "";
        for (int i = 0; i < this.count; i++) {
            if (i >= this.targetCount && !this.handover[i].active()) {
                continue;
            }

            if (names != "") {
                names += "|";
            }
            names += this.handover[i].getSymbol();
        }

        return this.history.save(names);
    }

    /**
     * 旧取引を管理中の銘柄数を返す。
     */
    int pendingCount() const { return this.pending; }

    /**
     * 旧時間足が管理中の銘柄だけ新規エントリーを保留する。
     */
    void applyEntrySuspension(IZigZagElliotEaController *fromCurrent) {
        for (int i = 0; i < this.targetCount; i++) {
            if (this.handover[i].active()) {
                fromCurrent.suspend(this.handover[i].getSymbol(), true);
            }
        }
    }

    /**
     * 表示通貨の旧取引へTickを渡す。
     */
    void onTick() {
        if (this.pending > 0) {
            for (int i = 0; i < this.count; i++) {
                this.handover[i].onTick();
            }
        }
    }

    /**
     * 今回の巡回で保護が終了した銘柄を順に返す。次回の呼出しでは続きから処理する。
     */
    bool maintainNext(int &fromIndex, string &fromSymbol) {
        while (fromIndex < this.count) {
            int index = fromIndex;
            fromIndex++;
            if (!this.handover[index].active()) {
                continue;
            }

            this.handover[index].maintain();
            if (!this.handover[index].active()) {
                this.pending--;
                fromSymbol = this.handover[index].getSymbol();
                if (index >= this.targetCount) {
                    this.handover[index].shutdown(REASON_CHARTCHANGE);
                }

                return true;
            }
        }

        return false;
    }

    /**
     * 取引通知を旧時間足の照合へ渡す。
     */
    void onTradeTransaction(const MqlTradeTransaction &fromTransaction,
            const MqlTradeRequest &fromRequest, const MqlTradeResult &fromResult) {
        if (this.pending > 0) {
            for (int i = 0; i < this.count; i++) {
                this.handover[i].onTradeTransaction(fromTransaction, fromRequest, fromResult);
            }
        }
    }

    /**
     * 初期化途中も含めて旧取引管理を終了し、銘柄のロックを解放する。
     */
    void shutdown(const int fromReason) {
        for (int i = 0; i < this.count; i++) {
            this.handover[i].shutdown(fromReason);
        }

        this.targetCount = 0;
        this.count = 0;
        this.pending = 0;
    }

private:
    /** 口座別・銘柄別の統合EA管理権。 */
    ZigZagElliotEaHandover handover[];

    /** 起動前の監視範囲と保護継続銘柄の保存先。 */
    ZigZagElliotEaScopeHistory history;

    /** 先頭から通常Controllerが担当する銘柄数。 */
    int targetCount;

    /** 解放が必要な銘柄数。 */
    int count;

    /** 旧取引を管理中の銘柄数。 */
    int pending;

    /**
     * 前回の対象から外れた銘柄は全時間足を照合し、未完了取引がある間だけ排他を維持する。
     */
    bool restoreExcluded(const string &fromPrevious[], const ZigZagElliotEaConfig &fromConfig,
            Logger &fromLogger, const string fromMethod) {
        for (int i = 0; i < ArraySize(fromPrevious); i++) {
            string symbol = fromPrevious[i];
            if (this.isTarget(symbol)) {
                continue;
            }

            int index = this.count;
            this.count++;
            if (!this.handover[index].initialize(symbol, fromConfig, true)) {
                fromLogger.error(fromMethod, "PROTECTION_RESTORE_FAILED: " + symbol);
                return false;
            }

            if (!this.handover[index].active()) {
                this.handover[index].shutdown(REASON_CHARTCHANGE);
                this.count--;
                continue;
            }

            this.pending++;
            fromLogger.info(fromMethod, "PROTECTION_ONLY: " + symbol);
        }

        return true;
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_EA_HANDOVER_MANAGER_MQH

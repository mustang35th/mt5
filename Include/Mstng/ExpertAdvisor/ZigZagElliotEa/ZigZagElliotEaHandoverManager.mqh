//+------------------------------------------------------------------+
//|                                ZigZagElliotEaHandoverManager.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_EA_HANDOVER_MANAGER_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_EA_HANDOVER_MANAGER_MQH

#include <Mstng\ExpertAdvisor\ZigZagElliotEa\ZigZagElliotEaHandover.mqh>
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
        this.count = 0;
        this.pending = 0;
    }

    /**
     * 初期化に失敗した銘柄も終了時の解放対象に含める。
     */
    bool initialize(const ZigZagElliotEaScope fromScope, EaSymbolRegistry &fromSymbols,
            const int fromTarget, const ZigZagElliotEaConfig &fromConfig, Logger &fromLogger, const string fromMethod) {
        if (this.count != 0 || fromTarget < 1 || fromTarget > ArraySize(this.handover)) {
            return false;
        }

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

        return true;
    }

    /**
     * 登録した銘柄数を返す。
     */
    int size() const { return this.count; }

    /**
     * 旧取引を管理中の銘柄数を返す。
     */
    int pendingCount() const { return this.pending; }

    /**
     * 旧時間足が管理中の銘柄だけ新規エントリーを保留する。
     */
    void applyEntrySuspension(IZigZagElliotEaController *fromCurrent) {
        for (int i = 0; i < this.count; i++) {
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

        this.count = 0;
        this.pending = 0;
    }

private:
    /** 口座別・銘柄別の統合EA管理権。 */
    ZigZagElliotEaHandover handover[MSTNG_EA_SYMBOL_COUNT];

    /** 解放が必要な銘柄数。 */
    int count;

    /** 旧取引を管理中の銘柄数。 */
    int pending;
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_EA_HANDOVER_MANAGER_MQH

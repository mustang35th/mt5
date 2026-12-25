//+------------------------------------------------------------------+
//|                                        ZigZagElliotEaRuntime.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_EA_RUNTIME_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_EA_RUNTIME_MQH

#include <Mstng\ExpertAdvisor\ZigZagElliotEa\ZigZagElliotEaHandoverManager.mqh>
#include <Mstng\ExpertAdvisor\ZigZagElliotEa\ZigZagElliotEaStatus.mqh>
#include <Mstng\Log\Logger.mqh>
#include <MstngEaCommon\Runtime\EaSymbolRegistry.mqh>

/**
 * チャートの基準足で1つの戦略を起動する。
 * 時間足の切替前から残る取引は、元の戦略による保護を優先する。
 */
class ZigZagElliotEaRuntime {
public:
    /**
     * チャート変更による再初期化のたびに新しい状態で開始する。
     */
    ZigZagElliotEaRuntime() {
        this.current = NULL;
        this.logger.setSymbolNameAndTimeFrame(_Symbol, _Period);
        this.logger.setLevel(LOG_INFO);
    }

    /**
     * 対象全銘柄の排他と旧取引の照合を終えてから新規判定を接続する。
     */
    bool initialize(const ZigZagElliotEaScope fromScope, const ZigZagElliotEaConfig &fromConfig,
            const bool fromShowStatus) {
        bool supported = ZigZagElliotEaControllerFactory::supported(_Period);
        if (!supported && Util::isStrategyTester()) {
            this.logger.error(__FUNCTION__, "M5_M15_H1_REQUIRED");
            return false;
        }

        EaSymbolRegistry symbols;
        int target = 1;
        if (!this.prepareSymbols(fromScope, symbols, target, __FUNCTION__)
                || !this.manager.initialize(fromScope, symbols, target, fromConfig, this.logger, __FUNCTION__)
                || !this.initializeController(supported, fromScope, fromConfig, symbols, __FUNCTION__)) {
            return false;
        }

        if (!this.manager.saveScope()) {
            this.logger.error(__FUNCTION__, "SCOPE_HISTORY_SAVE_FAILED");
            return false;
        }

        if (fromShowStatus && (!Util::isStrategyTester() || MQLInfoInteger(MQL_VISUAL_MODE))) {
            this.status.createStatus();
        }

        this.updateStatus();

        return true;
    }

    /**
     * 表示通貨の保護後、選択したControllerへTickを渡す。
     */
    void onTick() {
        this.manager.onTick();
        if (this.current != NULL) {
            this.current.onTick();
        }
    }

    /**
     * 旧取引の終了が確認できた銘柄だけ判定を再開する。
     */
    void onTimer() {
        if (this.manager.pendingCount() > 0) {
            this.maintainHandovers(__FUNCTION__);
            this.stopProtectionTimerIfIdle();
        }

        if (this.current != NULL) {
            this.current.onTimer();
        }
    }

    /**
     * 取引通知は新旧双方で元の識別子を照合する。
     */
    void onTradeTransaction(const MqlTradeTransaction &fromTransaction,
            const MqlTradeRequest &fromRequest, const MqlTradeResult &fromResult) {
        this.manager.onTradeTransaction(fromTransaction, fromRequest, fromResult);
        if (this.current != NULL) {
            this.current.onTradeTransaction(fromTransaction, fromRequest, fromResult);
        }
    }

    /**
     * 初期化途中を含めて全Controllerを解放する。
     */
    void shutdown(const int fromReason) {
        EventKillTimer();
        ZigZagElliotEaControllerFactory::release(this.current, fromReason);
        this.manager.shutdown(fromReason);
        this.status.clear();
    }

private:
    /** 現在の表示足専用。未対応の時間足はNULL。 */
    IZigZagElliotEaController *current;

    /** 銘柄ごとの旧取引とロックの管理。 */
    ZigZagElliotEaHandoverManager manager;

    /** このインスタンスが作成した状態ラベル。 */
    ZigZagElliotEaStatus status;

    /** 起動、保留、再開の履歴。 */
    Logger logger;

    /**
     * 対象範囲を検証し、全通貨の場合だけ銘柄一覧を準備する。
     */
    bool prepareSymbols(const ZigZagElliotEaScope fromScope, EaSymbolRegistry &fromSymbols,
            int &fromTarget, const string fromMethod) {
        if (fromScope == ZIGZAG_ELLIOT_ALL_SYMBOLS) {
            fromTarget = MSTNG_EA_SYMBOL_COUNT;
            string error = fromSymbols.ensure(fromTarget);
            if (error != "") {
                this.logger.error(fromMethod, error);
                return false;
            }
        } else if (fromScope != ZIGZAG_ELLIOT_CHART_SYMBOL) {
            return false;
        }

        return true;
    }

    /**
     * 未対応足では旧取引保護用のタイマーだけを起動する。
     */
    bool initializeController(const bool fromSupported, const ZigZagElliotEaScope fromScope,
            const ZigZagElliotEaConfig &fromConfig, EaSymbolRegistry &fromSymbols, const string fromMethod) {
        if (!fromSupported) {
            if (this.manager.pendingCount() > 0 && !EventSetTimer(1)) {
                this.logger.error(fromMethod, "PROTECTION_TIMER_FAILED");
                return false;
            }

            return true;
        }

        this.current = ZigZagElliotEaControllerFactory::create(_Period, fromScope);
        if (this.current == NULL || !this.current.initialize(_Symbol, fromConfig, false, GetPointer(fromSymbols))) {
            this.logger.error(fromMethod, "CONTROLLER_START_FAILED");
            return false;
        }

        this.manager.applyEntrySuspension(this.current);

        return true;
    }

    /**
     * 旧時間足の管理が完了した銘柄ごとに、新規判定を再開して表示を更新する。
     */
    void maintainHandovers(const string fromMethod) {
        int index = 0;
        string symbol;
        bool scopeChanged = false;
        while (this.manager.maintainNext(index, symbol)) {
            this.logger.info(fromMethod, "HANDOVER_COMPLETE: " + symbol);
            if (!this.manager.isTarget(symbol)) {
                scopeChanged = true;
            } else if (this.current != NULL) {
                this.current.suspend(symbol, false);
            }

            this.updateStatus();
        }

        if (scopeChanged && !this.manager.saveScope()) {
            this.logger.error(fromMethod, "SCOPE_HISTORY_SAVE_FAILED");
        }
    }

    /**
     * 非対応足で保護対象がなくなった場合だけ、保護専用Timerを止める。
     */
    void stopProtectionTimerIfIdle() {
        if (this.manager.pendingCount() == 0 && this.current == NULL) {
            EventKillTimer();
        }
    }

    /**
     * チャート非表示時も従来どおり稼働状態を記録する。
     */
    void updateStatus() {
        this.status.updateStatus(this.manager.size(), this.manager.pendingCount(),
            this.current != NULL, this.logger, __FUNCTION__);
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_EA_RUNTIME_MQH

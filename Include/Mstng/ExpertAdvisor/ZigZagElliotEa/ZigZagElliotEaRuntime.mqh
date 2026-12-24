//+------------------------------------------------------------------+
//|                                        ZigZagElliotEaRuntime.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_EA_RUNTIME_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_EA_RUNTIME_MQH

#include <Mstng\ExpertAdvisor\ZigZagElliotEa\ZigZagElliotEaHandover.mqh>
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
        this.count = 0;
        this.pending = 0;
        this.statusName = "";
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

        SymbolNameInfoAll symbols;
        int target = 1;
        if (fromScope == ZIGZAG_ELLIOT_ALL_SYMBOLS) {
            target = ArraySize(this.handover);
            string error = EaSymbolRegistry::prepare(symbols, target);
            if (error != "") {
                this.logger.error(__FUNCTION__, error);
                return false;
            }
        } else if (fromScope != ZIGZAG_ELLIOT_CHART_SYMBOL) {
            return false;
        }

        for (int i = 0; i < target; i++) {
            string symbol = _Symbol;
            if (fromScope == ZIGZAG_ELLIOT_ALL_SYMBOLS) {
                symbol = symbols.getSymbolNameInfo(i).symbolName;
            }

            this.count++;
            if (!this.handover[i].initialize(symbol, fromConfig)) {
                this.logger.error(__FUNCTION__, "LOCK_OR_HANDOVER_FAILED: " + symbol);
                return false;
            }

            if (this.handover[i].active()) {
                this.pending++;
                this.logger.info(__FUNCTION__, "ENTRY_SUSPENDED: " + symbol);
            }
        }

        if (supported) {
            this.current = ZigZagElliotEaControllerFactory::create(_Period, fromScope);
            if (this.current == NULL || !this.current.initialize(_Symbol, fromConfig, false)) {
                this.logger.error(__FUNCTION__, "CONTROLLER_START_FAILED");
                return false;
            }

            for (int i = 0; i < this.count; i++) {
                if (this.handover[i].active()) {
                    this.current.suspend(this.handover[i].getSymbol(), true);
                }
            }
        } else if (this.pending > 0 && !EventSetTimer(1)) {
            this.logger.error(__FUNCTION__, "PROTECTION_TIMER_FAILED");
            return false;
        }

        if (fromShowStatus && (!Util::isStrategyTester() || MQLInfoInteger(MQL_VISUAL_MODE))) {
            this.createStatus();
        }

        this.updateStatus();

        return true;
    }

    /**
     * 表示通貨の保護後、選択したControllerへTickを渡す。
     */
    void onTick() {
        if (this.pending > 0) {
            for (int i = 0; i < this.count; i++) {
                this.handover[i].onTick();
            }
        }

        if (this.current != NULL) {
            this.current.onTick();
        }
    }

    /**
     * 旧取引の終了が確認できた銘柄だけ判定を再開する。
     */
    void onTimer() {
        if (this.pending > 0) {
            for (int i = 0; i < this.count; i++) {
                if (!this.handover[i].active()) {
                    continue;
                }

                this.handover[i].maintain();
                if (!this.handover[i].active()) {
                    this.pending--;
                    string symbol = this.handover[i].getSymbol();
                    this.logger.info(__FUNCTION__, "HANDOVER_COMPLETE: " + symbol);
                    if (this.current != NULL) {
                        this.current.suspend(symbol, false);
                    }

                    this.updateStatus();
                }
            }

            if (this.pending == 0 && this.current == NULL) {
                EventKillTimer();
            }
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
        if (this.pending > 0) {
            for (int i = 0; i < this.count; i++) {
                this.handover[i].onTradeTransaction(fromTransaction, fromRequest, fromResult);
            }
        }

        if (this.current != NULL) {
            this.current.onTradeTransaction(fromTransaction, fromRequest, fromResult);
        }
    }

    /**
     * 初期化途中を含めて全Controllerを解放する。
     */
    void shutdown(const int fromReason) {
        EventKillTimer();
        if (this.current != NULL) {
            this.current.shutdown(fromReason);
            delete this.current;
            this.current = NULL;
        }

        for (int i = 0; i < this.count; i++) {
            this.handover[i].shutdown(fromReason);
        }

        this.count = 0;
        this.pending = 0;
        if (this.statusName != "") {
            ObjectDelete(0, this.statusName);
            this.statusName = "";
        }
    }

private:
    /** 現在の表示足専用。未対応の時間足はNULL。 */
    IZigZagElliotEaController *current;

    /** 口座別・銘柄別の統合EA管理権。 */
    ZigZagElliotEaHandover handover[28];

    /** 解放が必要な銘柄数。 */
    int count;

    /** 旧取引を管理中の銘柄数。 */
    int pending;

    /** このインスタンスが作成した状態ラベル。 */
    string statusName;

    /** 起動、保留、再開の履歴。 */
    Logger logger;

    /**
     * 他のインジケーターのコメントを変更せず、左上に専用ラベルを作る。
     */
    void createStatus() {
        string name = "ZigZagElliotEa.Status." + IntegerToString(ChartID());
        if (ObjectFind(0, name) >= 0 || !ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0)) {
            return;
        }

        this.statusName = name;
        ObjectSetInteger(0, name, OBJPROP_XDISTANCE, 10);
        ObjectSetInteger(0, name, OBJPROP_YDISTANCE, 24);
        ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
        ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 10);
        ObjectSetString(0, name, OBJPROP_FONT, "Meiryo UI");
    }

    /**
     * エントリーの対象範囲と、保護による保留数を表示する。
     */
    void updateStatus() {
        string scope = _Symbol;
        if (this.count > 1) {
            scope = "全28通貨";
        }

        string text = "ZigZagElliotEa  " + TimeUtil::convertTimeFrameToString(_Period) + "  " + scope;
        if (this.current == NULL) {
            text += "  対応外・新規停止";
        }

        if (this.pending > 0) {
            text += "  旧時間足を管理中 " + IntegerToString(this.pending) + "通貨";
        }

        this.logger.info(__FUNCTION__, text);
        if (this.statusName != "") {
            color labelColor = clrDeepSkyBlue;
            if (this.current == NULL || this.pending > 0) {
                labelColor = clrOrange;
            }

            ObjectSetInteger(0, this.statusName, OBJPROP_COLOR, labelColor);
            ObjectSetString(0, this.statusName, OBJPROP_TEXT, text);
        }
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_EA_RUNTIME_MQH

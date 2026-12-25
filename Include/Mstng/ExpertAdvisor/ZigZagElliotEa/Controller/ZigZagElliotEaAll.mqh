//+------------------------------------------------------------------+
//|                                            ZigZagElliotEaAll.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_EA_ALL_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_EA_ALL_MQH

#include <Mstng\ExpertAdvisor\ZigZagElliotEa\Controller\ZigZagElliotEaController.mqh>

/**
 * 28通貨を管理する親だけにイベントを渡す。
 */
template<typename Parent>
class ZigZagElliotEaAll : public IZigZagElliotEaController {
public:
    /**
     * 28通貨すべてを初期化してから親Timerを設定する。
     */
    virtual bool initialize(const string fromSymbol, const ZigZagElliotEaConfig &fromConfig,
            const bool fromProtectionOnly, EaSymbolRegistry *fromRegistry = NULL) override {
        return !fromProtectionOnly && this.parent.initialize(fromConfig, fromRegistry) && this.parent.startTimer();
    }

    /**
     * チャート通貨の保護を補助する。
     */
    virtual void onTick() override {
        this.parent.onTick();
    }

    /**
     * 親が全通貨の管理権・保護・分析を順に実行する。
     */
    virtual void onTimer() override {
        this.parent.onTimer();
    }

    /**
     * 同じ銘柄のEntryだけを保留する。
     */
    virtual void suspend(const string fromSymbol, const bool fromBlocked) override {
        this.parent.setEntrySuspended(fromSymbol, fromBlocked);
    }

    /**
     * 全通貨版は旧時間足の保護専用インスタンスには使用しない。
     */
    virtual bool hasManagedWork() override {
        return true;
    }

    /**
     * 親に通知の振り分けを委ねる。
     */
    virtual void onTradeTransaction(const MqlTradeTransaction &fromTransaction,
            const MqlTradeRequest &fromRequest, const MqlTradeResult &fromResult) override {
        this.parent.onTradeTransaction(fromTransaction, fromRequest, fromResult);
    }

    /**
     * 親Timerと28通貨の資源を解放する。
     */
    virtual void shutdown(const int fromReason) override {
        this.parent.shutdown(fromReason);
    }

private:
    /** 選択した時間足の親Controller。 */
    Parent parent;
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_EA_ALL_MQH

//+------------------------------------------------------------------+
//|                                         ZigZagElliotEaSingle.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_EA_SINGLE_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_EA_SINGLE_MQH

#include <Mstng\ExpertAdvisor\ZigZagElliotEa\Controller\ZigZagElliotEaController.mqh>

/**
 * 単一通貨は既存EAのTick・Timer・テスター判定を維持する。
 */
template<typename Frame>
class ZigZagElliotEaSingle : public IZigZagElliotEaController {
public:
    /**
     * 保護専用時は呼び出し側のTimerを共有する。
     */
    virtual bool initialize(const string fromSymbol, const ZigZagElliotEaConfig &fromConfig,
            const bool fromProtectionOnly, EaSymbolRegistry *fromRegistry = NULL) override {
        this.protectionOnly = fromProtectionOnly;
        this.blocked = false;
        if (!this.frame.configure(fromSymbol, fromConfig, "", fromProtectionOnly)) {
            return false;
        }

        return fromProtectionOnly || this.frame.startTimer();
    }

    /**
     * Tickでは旧時間足の注文を開始しない。
     */
    virtual void onTick() override {
        if (this.processProtectionIfRequired()) {
            return;
        }

        this.frame.onTick();
    }

    /**
     * 保有の照合中は通常のEntryイベントを渡さない。
     */
    virtual void onTimer() override {
        if (this.processProtectionIfRequired()) {
            return;
        }

        this.frame.onTimer();
    }

    /**
     * チャート通貨の保護状態を反映する。
     */
    virtual void suspend(const string fromSymbol, const bool fromBlocked) override {
        if (fromSymbol == _Symbol) {
            this.blocked = fromBlocked;
        }
    }

    /**
     * 復元前と保存待ちも保護継続とする。
     */
    virtual bool hasManagedWork() override {
        return this.frame.hasManagedWork();
    }

    /**
     * 単体版と同じ識別子で照合する。
     */
    virtual void onTradeTransaction(const MqlTradeTransaction &fromTransaction,
            const MqlTradeRequest &fromRequest, const MqlTradeResult &fromResult) override {
        this.frame.onTradeTransaction(fromTransaction, fromRequest, fromResult);
    }

    /**
     * 既存の終了監査と排他解放を行う。
     */
    virtual void shutdown(const int fromReason) override {
        this.frame.shutdown(fromReason);
    }

private:
    /** 選択された時間足の制御本体。 */
    Frame frame;

    /** 切替前の管理専用インスタンス。 */
    bool protectionOnly;

    /** 旧時間足の照合が終わるまでの保留。 */
    bool blocked;

    /**
     * 旧時間足の管理中または新規停止中は、通常イベントの代わりに取引を保護する。
     */
    bool processProtectionIfRequired() {
        if (!this.protectionOnly && !this.blocked) {
            return false;
        }

        this.frame.protectPrevious();

        return true;
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_EA_SINGLE_MQH

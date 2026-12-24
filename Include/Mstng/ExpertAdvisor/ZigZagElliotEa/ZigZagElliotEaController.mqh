//+------------------------------------------------------------------+
//|                                     ZigZagElliotEaController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_EA_CONTROLLER_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_EA_CONTROLLER_MQH

#include <Mstng\ExpertAdvisor\ZigZagElliotEa\ZigZagElliotEaConfig.mqh>
#include <MstngEaCommon\Runtime\EaSymbolRegistry.mqh>
#include <MstngH1Ea\H1EaMultiSymbolController.mqh>

/**
 * 統合EAの起動・通知・終了契約。時間足別のControllerはこの契約の内側で所有する。
 */
class IZigZagElliotEaController {
public:
    /**
     * Factoryが返した派生インスタンスを安全に解放する。
     */
    virtual ~IZigZagElliotEaController() {}

    /**
     * 管理専用の場合は子のTimerと新規判定を開始しない。
     */
    virtual bool initialize(const string fromSymbol, const ZigZagElliotEaConfig &fromConfig,
            const bool fromProtectionOnly, EaSymbolRegistry *fromRegistry = NULL) = 0;

    /**
     * Tickを処理する。
     */
    virtual void onTick() = 0;

    /**
     * 通常の巡回または旧時間足の保護を実行する。
     */
    virtual void onTimer() = 0;

    /**
     * 選択した時間足の新規エントリーだけを保留する。
     */
    virtual void suspend(const string fromSymbol, const bool fromBlocked) = 0;

    /**
     * 旧時間足の保護と監査が終了したかの判定に使う。
     */
    virtual bool hasManagedWork() = 0;

    /**
     * 約定・SL通知を引き渡す。
     */
    virtual void onTradeTransaction(const MqlTradeTransaction &fromTransaction,
            const MqlTradeRequest &fromRequest, const MqlTradeResult &fromResult) = 0;

    /**
     * 保存して資源を解放する。時間足変更を理由に決済しない。
     */
    virtual void shutdown(const int fromReason) = 0;
};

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
        if (this.protectionOnly || this.blocked) {
            this.frame.protectPrevious();
            return;
        }

        this.frame.onTick();
    }

    /**
     * 保有の照合中は通常のEntryイベントを渡さない。
     */
    virtual void onTimer() override {
        if (this.protectionOnly || this.blocked) {
            this.frame.protectPrevious();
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
};

/**
 * H1全通貨版の専用初期化とウォームアップを維持する。
 */
class ZigZagElliotEaH1All : public H1EaMultiSymbolController {
public:
    /**
     * H1全通貨版の既存入力を引き渡す。
     */
    bool initialize(const ZigZagElliotEaConfig &fromConfig, EaSymbolRegistry *fromRegistry = NULL) {
        return H1EaMultiSymbolController::initialize(fromConfig.trade.lotSize,
            fromConfig.trade.maxInitialStopLossPips, fromConfig.trade.testerTradeStartTime, fromRegistry);
    }
};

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

#endif // MSTNG_ZIG_ZAG_ELLIOT_EA_CONTROLLER_MQH

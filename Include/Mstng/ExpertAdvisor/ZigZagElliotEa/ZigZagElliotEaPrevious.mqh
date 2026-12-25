//+------------------------------------------------------------------+
//|                                       ZigZagElliotEaPrevious.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_EA_PREVIOUS_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_EA_PREVIOUS_MQH

#include <Mstng\ExpertAdvisor\ZigZagElliotEa\ZigZagElliotEaControllerFactory.mqh>
#include <Mstng\ExpertAdvisor\ZigZagElliotEa\ZigZagElliotEaPendingChecker.mqh>

/**
 * 旧時間足の保有・未決注文と未完了のDB取引を照合する。
 * 銘柄・Magic・復元キーは単体版の設定から取得する。
 */
class ZigZagElliotEaPrevious {
public:
    /**
     * 旧時間足に復元対象がある場合だけControllerを所有する。
     */
    ZigZagElliotEaPrevious() {
        this.controller = NULL;
    }

    /**
     * 過去のRunを検索し、既存Controllerの管理処理だけを開始する。
     */
    bool restore(const ENUM_TIMEFRAMES fromPeriod, const EaConfigInitializer &fromIdentity,
            const string fromTable, const ZigZagElliotEaConfig &fromConfig) {
        this.checker.configure(fromIdentity, fromTable);
        ZigZagElliotEaPendingState state = this.checker.findPending();
        if (state == eaPendingError) {
            return false;
        }

        if (state == eaPendingNone) {
            return true;
        }

        this.controller = ZigZagElliotEaControllerFactory::create(fromPeriod, ZIGZAG_ELLIOT_CHART_SYMBOL);

        return this.controller != NULL && this.controller.initialize(fromIdentity.symbolName, fromConfig, true);
    }

    /**
     * 監査・DB・口座のすべてで完了を確認した場合だけ管理を終了する。
     */
    void maintain() {
        if (this.controller == NULL) {
            return;
        }

        this.controller.onTimer();
        if (this.canFinish()) {
            this.shutdown(REASON_CHARTCHANGE);
        }
    }

    /**
     * 引継ぎ対象の有無を返す。
     */
    bool active() const { return this.controller != NULL; }

    /**
     * 表示銘柄の保護を補助する。
     */
    void onTick() {
        if (this.controller != NULL) {
            this.controller.onTick();
        }
    }

    /**
     * 旧Magicの取引通知も既存の照合処理へ渡す。
     */
    void onTradeTransaction(const MqlTradeTransaction &fromTransaction,
            const MqlTradeRequest &fromRequest, const MqlTradeResult &fromResult) {
        if (this.controller != NULL) {
            this.controller.onTradeTransaction(fromTransaction, fromRequest, fromResult);
        }
    }

    /**
     * 初期化失敗時も取得済みの管理権を解放する。
     */
    void shutdown(const int fromReason) {
        ZigZagElliotEaControllerFactory::release(this.controller, fromReason);
    }

private:
    /** 新規エントリーを行わない旧時間足の制御本体。 */
    IZigZagElliotEaController *controller;

    /** 起動時と保護中の旧取引照合。 */
    ZigZagElliotEaPendingChecker checker;

    /**
     * 管理中は照合を省略し、口座やDBの照合に失敗した場合も保護を続ける。
     */
    bool canFinish() {
        return !this.controller.hasManagedWork() && this.checker.findPending() == eaPendingNone;
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_EA_PREVIOUS_MQH

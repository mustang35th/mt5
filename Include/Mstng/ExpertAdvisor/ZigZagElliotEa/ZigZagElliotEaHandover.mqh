//+------------------------------------------------------------------+
//|                                       ZigZagElliotEaHandover.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_EA_HANDOVER_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_EA_HANDOVER_MQH

#include <Mstng\Database\Dao\H1Ea\H1EaDbProfile.mqh>
#include <Mstng\ExpertAdvisor\ZigZagElliotEa\ZigZagElliotEaControllerFactory.mqh>
#include <Mstng\ExpertAdvisor\ZigZagElliotEa\ZigZagElliotEaPendingChecker.mqh>
#include <MstngEaCommon\Runtime\EaInstanceLock.mqh>
#include <MstngM15Ea\Persistence\M15EaDbProfile.mqh>
#include <MstngM5Ea\Persistence\M5EaDbProfile.mqh>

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
        if (!this.controller.hasManagedWork() && this.checker.findPending() == eaPendingNone) {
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
};

/**
 * 統合EA間で口座・銘柄を排他し、異なる時間足での新規発注を保留する。
 * Testerの取引状態はRunごとに独立させ、LIVEの履歴を参照しない。
 */
class ZigZagElliotEaHandover : public EaInstanceLock {
public:
    /**
     * 表示時間足以外の復元対象を確認する。非対応足では3足とも確認する。
     */
    bool initialize(const string fromSymbol, const ZigZagElliotEaConfig &fromConfig) {
        this.symbol = fromSymbol;
        if (Util::isStrategyTester()) {
            return true;
        }

        if (!this.acquireSymbolLock()) {
            return false;
        }

        return this.restorePreviousFrames(fromConfig);
    }

    /**
     * 新規判定を保留している銘柄を返す。
     */
    string getSymbol() const { return this.symbol; }

    /**
     * 1つでも保護対象が残る間は同一銘柄を保留する。
     */
    bool active() const {
        for (int i = 0; i < ArraySize(this.previous); i++) {
            if (this.previous[i].active()) {
                return true;
            }
        }

        return false;
    }

    /**
     * すべての引継ぎ元を巡回する。
     */
    void maintain() {
        for (int i = 0; i < ArraySize(this.previous); i++) {
            this.previous[i].maintain();
        }
    }

    /**
     * チャート銘柄に限りTickを渡す。
     */
    void onTick() {
        if (this.symbol == _Symbol) {
            for (int i = 0; i < ArraySize(this.previous); i++) {
                this.previous[i].onTick();
            }
        }
    }

    /**
     * 銘柄が省略された通知は元のControllerで照合する。
     */
    void onTradeTransaction(const MqlTradeTransaction &fromTransaction,
            const MqlTradeRequest &fromRequest, const MqlTradeResult &fromResult) {
        if (fromTransaction.symbol != "" && fromTransaction.symbol != this.symbol) {
            return;
        }

        for (int i = 0; i < ArraySize(this.previous); i++) {
            this.previous[i].onTradeTransaction(fromTransaction, fromRequest, fromResult);
        }
    }

    /**
     * 旧時間足の終了監査が完了してから統合EAの排他を解除する。
     */
    void shutdown(const int fromReason) {
        for (int i = 0; i < ArraySize(this.previous); i++) {
            this.previous[i].shutdown(fromReason);
        }

        this.release();
    }

private:
    /** 排他対象の銘柄。 */
    string symbol;

    /** M5、M15、H1の保護専用制御。 */
    ZigZagElliotEaPrevious previous[zigZagEaFrameCount];

    /**
     * 同じサーバー・口座・銘柄の時間足をまたいで管理権を確保する。
     */
    bool acquireSymbolLock() {
        string key = AccountInfoString(ACCOUNT_SERVER) + "|" + IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN))
            + "|" + this.symbol;

        return this.acquireFor("ZigZagElliotEa", key);
    }

    /**
     * 現在足を除き、復元失敗時は後続の時間足を開始しない。
     */
    bool restorePreviousFrames(const ZigZagElliotEaConfig &fromConfig) {
        int currentIndex = ZigZagElliotEaPeriods::indexOf(_Period);
        if (currentIndex != zigZagEaM5 && !this.restoreM5(fromConfig)) {
            return false;
        }

        if (currentIndex != zigZagEaM15 && !this.restoreM15(fromConfig)) {
            return false;
        }

        if (currentIndex != zigZagEaH1 && !this.restoreH1(fromConfig)) {
            return false;
        }

        return true;
    }

    /**
     * M5の識別情報で照合し、必要な場合だけ保護専用で復元する。
     */
    bool restoreM5(const ZigZagElliotEaConfig &fromConfig) {
        M5EaConfig identity;
        identity.protectionOnly = true;
        M5EaSettings settings;
        settings.lotSize = fromConfig.trade.lotSize;
        settings.maxInitialStopLossPips = fromConfig.trade.maxInitialStopLossPips;

        return identity.initialize(this.symbol, settings)
            && this.previous[zigZagEaM5].restore(ZigZagElliotEaPeriods::periodAt(zigZagEaM5),
                identity, M5EaDbProfile::trades(), fromConfig);
    }

    /**
     * M15の識別情報で照合し、必要な場合だけ保護専用で復元する。
     */
    bool restoreM15(const ZigZagElliotEaConfig &fromConfig) {
        M15EaConfig identity;
        identity.protectionOnly = true;

        return identity.initialize(this.symbol, fromConfig.trade.lotSize, fromConfig.trade.maxInitialStopLossPips)
            && this.previous[zigZagEaM15].restore(ZigZagElliotEaPeriods::periodAt(zigZagEaM15),
                identity, M15EaDbProfile::trades(), fromConfig);
    }

    /**
     * H1の識別情報で照合し、必要な場合だけ保護専用で復元する。
     */
    bool restoreH1(const ZigZagElliotEaConfig &fromConfig) {
        H1EaConfig identity;
        identity.protectionOnly = true;

        return identity.initialize(this.symbol, fromConfig.trade.lotSize, fromConfig.trade.maxInitialStopLossPips)
            && this.previous[zigZagEaH1].restore(ZigZagElliotEaPeriods::periodAt(zigZagEaH1),
                identity, H1EaDbProfile::trades(), fromConfig);
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_EA_HANDOVER_MQH

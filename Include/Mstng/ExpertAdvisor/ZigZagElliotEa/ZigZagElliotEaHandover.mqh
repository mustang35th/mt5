//+------------------------------------------------------------------+
//|                                       ZigZagElliotEaHandover.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_EA_HANDOVER_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_EA_HANDOVER_MQH

#include <Mstng\Database\Dao\H1Ea\H1EaDbProfile.mqh>
#include <Mstng\ExpertAdvisor\ZigZagElliotEa\ZigZagElliotEaPrevious.mqh>
#include <MstngEaCommon\Runtime\EaInstanceLock.mqh>
#include <MstngM15Ea\Persistence\M15EaDbProfile.mqh>
#include <MstngM5Ea\Persistence\M5EaDbProfile.mqh>

/**
 * 統合EA間で口座・銘柄を排他し、異なる時間足での新規発注を保留する。
 * Testerの取引状態はRunごとに独立させ、LIVEの履歴を参照しない。
 */
class ZigZagElliotEaHandover : public EaInstanceLock {
public:
    /**
     * 新規対象は現在足を通常Controllerに任せる。監視範囲外と非対応足では3足とも保護する。
     */
    bool initialize(const string fromSymbol, const ZigZagElliotEaConfig &fromConfig,
            const bool fromProtectionOnly = false) {
        this.symbol = fromSymbol;
        if (Util::isStrategyTester()) {
            return true;
        }

        if (!this.acquireSymbolLock()) {
            return false;
        }

        return this.restorePreviousFrames(fromConfig, fromProtectionOnly);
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
     * 通常Controllerの担当足だけを除き、復元失敗時は後続の時間足を開始しない。
     */
    bool restorePreviousFrames(const ZigZagElliotEaConfig &fromConfig, const bool fromProtectionOnly) {
        int currentIndex = -1;
        if (!fromProtectionOnly) {
            currentIndex = ZigZagElliotEaPeriods::indexOf(_Period);
        }

        for (int i = 0; i < zigZagEaFrameCount; i++) {
            if (i != currentIndex && !this.restoreFrame(i, fromConfig)) {
                return false;
            }
        }

        return true;
    }

    /**
     * 復元先の添字と単体EAの識別情報・取引テーブルを対応させる。
     */
    bool restoreFrame(const int fromIndex, const ZigZagElliotEaConfig &fromConfig) {
        if (fromIndex == zigZagEaM5) {
            M5EaConfig identity;
            identity.protectionOnly = true;
            M5EaSettings settings;
            settings.lotSize = fromConfig.trade.lotSize;
            settings.maxInitialStopLossPips = fromConfig.trade.maxInitialStopLossPips;

            return identity.initialize(this.symbol, settings)
                && this.restorePrevious(fromIndex, identity, M5EaDbProfile::trades(), fromConfig);
        }

        if (fromIndex == zigZagEaM15) {
            M15EaConfig identity;

            return this.restoreStandard(fromIndex, identity, M15EaDbProfile::trades(), fromConfig);
        }

        if (fromIndex == zigZagEaH1) {
            H1EaConfig identity;

            return this.restoreStandard(fromIndex, identity, H1EaDbProfile::trades(), fromConfig);
        }

        return false;
    }

    /**
     * M15とH1はロットと最大初期SLを使って復元用の識別情報を生成する。
     */
    template<typename Identity>
    bool restoreStandard(const int fromIndex, Identity &fromIdentity, const string fromTable,
            const ZigZagElliotEaConfig &fromConfig) {
        fromIdentity.protectionOnly = true;

        return fromIdentity.initialize(this.symbol, fromConfig.trade.lotSize, fromConfig.trade.maxInitialStopLossPips)
            && this.restorePrevious(fromIndex, fromIdentity, fromTable, fromConfig);
    }

    /**
     * 配列と時間足の対応を一か所で決めて旧取引を照合する。
     */
    bool restorePrevious(const int fromIndex, const EaConfigInitializer &fromIdentity, const string fromTable,
            const ZigZagElliotEaConfig &fromConfig) {
        return this.previous[fromIndex].restore(ZigZagElliotEaPeriods::periodAt(fromIndex),
            fromIdentity, fromTable, fromConfig);
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_EA_HANDOVER_MQH

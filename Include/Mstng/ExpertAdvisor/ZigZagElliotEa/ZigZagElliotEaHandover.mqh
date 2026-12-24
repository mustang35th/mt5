//+------------------------------------------------------------------+
//|                                       ZigZagElliotEaHandover.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_EA_HANDOVER_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_EA_HANDOVER_MQH

#include <Mstng\Database\Dao\H1Ea\H1EaDbProfile.mqh>
#include <Mstng\ExpertAdvisor\ZigZagElliotEa\ZigZagElliotEaControllerFactory.mqh>
#include <MstngEaCommon\Persistence\EaSql.mqh>
#include <MstngEaCommon\Persistence\EaTradeQuery.mqh>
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
        this.symbol = fromIdentity.symbolName;
        this.magic = fromIdentity.magicNumber;
        this.context = fromIdentity.contextKey;
        this.database = fromIdentity.databaseFileName;
        this.table = fromTable;
        bool pending = false;
        if (!this.findPending(pending)) {
            return false;
        }

        if (!pending) {
            return true;
        }

        this.controller = ZigZagElliotEaControllerFactory::create(fromPeriod, ZIGZAG_ELLIOT_CHART_SYMBOL);

        return this.controller != NULL && this.controller.initialize(this.symbol, fromConfig, true);
    }

    /**
     * 監査・DB・口座のすべてで完了を確認した場合だけ管理を終了する。
     */
    void maintain() {
        if (this.controller == NULL) {
            return;
        }

        this.controller.onTimer();
        bool pending = true;
        if (!this.controller.hasManagedWork() && this.findPending(pending) && !pending) {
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
        if (this.controller != NULL) {
            this.controller.shutdown(fromReason);
            delete this.controller;
            this.controller = NULL;
        }
    }

private:
    /** 新規エントリーを行わない旧時間足の制御本体。 */
    IZigZagElliotEaController *controller;

    /** 復元対象銘柄。 */
    string symbol;

    /** 単体EAと共通のMagic。 */
    ulong magic;

    /** 口座・銘柄・時間足別の復元キー。 */
    string context;

    /** LIVE用のCommon DB名。 */
    string database;

    /** 時間足別の取引テーブル。 */
    string table;

    /**
     * 照合不能時は完了扱いにしない。初回起動で存在しないDBは作成しない。
     */
    bool findPending(bool &fromPending) {
        fromPending = true;
        for (int i = PositionsTotal() - 1; i >= 0; i--) {
            if (PositionGetTicket(i) == 0) {
                return false;
            }

            if (PositionGetString(POSITION_SYMBOL) == this.symbol
                    && (ulong)PositionGetInteger(POSITION_MAGIC) == this.magic) {
                return true;
            }
        }

        for (int i = OrdersTotal() - 1; i >= 0; i--) {
            if (OrderGetTicket(i) == 0) {
                return false;
            }

            if (OrderGetString(ORDER_SYMBOL) == this.symbol
                    && (ulong)OrderGetInteger(ORDER_MAGIC) == this.magic) {
                return true;
            }
        }

        if (!FileIsExist(this.database, FILE_COMMON)) {
            fromPending = false;
            return true;
        }

        int handle = DatabaseOpen(this.database, DATABASE_OPEN_READONLY | DATABASE_OPEN_COMMON);
        if (handle == INVALID_HANDLE) {
            return false;
        }

        long count = 0;
        bool success = EaSql::scalar(handle, "SELECT COUNT(*) FROM " + this.table
            + " WHERE " + EaTradeQuery::active(this.context), count);
        DatabaseClose(handle);
        fromPending = !success || count > 0;

        return success;
    }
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

        string key = AccountInfoString(ACCOUNT_SERVER) + "|" + IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN))
            + "|" + this.symbol;
        if (!this.acquireFor("ZigZagElliotEa", key)) {
            return false;
        }

        if (_Period != PERIOD_M5) {
            M5EaConfig identity;
            identity.protectionOnly = true;
            M5EaSettings settings;
            settings.lotSize = fromConfig.settings.lotSize;
            settings.maxInitialStopLossPips = fromConfig.settings.maxInitialStopLossPips;
            if (!identity.initialize(this.symbol, settings)
                    || !this.previous[0].restore(PERIOD_M5, identity, M5EaDbProfile::trades(), fromConfig)) {
                return false;
            }
        }

        if (_Period != PERIOD_M15) {
            M15EaConfig identity;
            identity.protectionOnly = true;
            if (!identity.initialize(this.symbol, fromConfig.settings.lotSize,
                    fromConfig.settings.maxInitialStopLossPips)
                    || !this.previous[1].restore(PERIOD_M15, identity, M15EaDbProfile::trades(), fromConfig)) {
                return false;
            }
        }

        if (_Period != PERIOD_H1) {
            H1EaConfig identity;
            identity.protectionOnly = true;
            if (!identity.initialize(this.symbol, fromConfig.settings.lotSize,
                    fromConfig.settings.maxInitialStopLossPips)
                    || !this.previous[2].restore(PERIOD_H1, identity, H1EaDbProfile::trades(), fromConfig)) {
                return false;
            }
        }

        return true;
    }

    /**
     * 新規判定を保留している銘柄を返す。
     */
    string getSymbol() const { return this.symbol; }

    /**
     * 1つでも保護対象が残る間は同一銘柄を保留する。
     */
    bool active() const {
        return this.previous[0].active() || this.previous[1].active() || this.previous[2].active();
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
    ZigZagElliotEaPrevious previous[3];
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_EA_HANDOVER_MQH

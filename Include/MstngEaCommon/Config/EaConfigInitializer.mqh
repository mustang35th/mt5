//+------------------------------------------------------------------+
//|                                          EaConfigInitializer.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_CONFIG_EACONFIGINITIALIZER_MQH
#define MSTNGEACOMMON_CONFIG_EACONFIGINITIALIZER_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Elliot\Profile\ZigZagElliotAnalysisProfile.mqh>
#include <Mstng\Util\TimeUtil.mqh>
#include <Mstng\Util\Util.mqh>
#include <MstngEa\Trade\MagicNumberUtil.mqh>
#include <MstngEaCommon\Runtime\EaTextUtil.mqh>

/**
 * M5・M15・H1 EAの共通設定を保持し、実行環境と取引対象を検証する。
 * EA固有の入力確認を終えてから口座・銘柄を参照し、復元用の識別子を組み立てる。
 */
class EaConfigInitializer {
public:
    /** LIVEで旧時間足の建玉管理だけを引き継ぐ場合true。 */
    bool protectionOnly;

    /** 親Timerで管理する分足EAの起動ID。単体起動では空文字。 */
    string parentSessionUid;

    /**
     * 時間足別EAは従来どおり表示足の一致を必須とする。
     */
    EaConfigInitializer() {
        this.protectionOnly = false;
        this.parentSessionUid = "";
    }

    /** 対象シンボル。 */
    string symbolName;

    /** 接続サーバー。 */
    string accountServer;

    /** 口座番号。 */
    long accountLogin;

    /** 自EAの識別番号。 */
    ulong magicNumber;

    /** 固定ロット。 */
    double lotSize;

    /** 許容する最大初期SL幅。 */
    double maxInitialStopLossPips;

    /** 価格の最小表示単位。 */
    double pointSize;

    /** 注文価格の最小刻み。 */
    double tickSize;

    /** 1pipの価格幅。 */
    double pipSize;

    /** 価格の小数桁数。 */
    int digits;

    /** Tester実行の場合true。 */
    bool isTester;

    /** Tester売買開始日時。LIVEは0。 */
    datetime testerTradeStartTime;

    /** LIVEまたはTESTER。 */
    string sourceMode;

    /** 再起動ごとの識別子。 */
    string runUid;

    /** 再起動復元用の実行コンテキスト。 */
    string contextKey;

    /** OS排他ハンドルのscope。 */
    string lockScope;

    /** Common内のDBファイル名。 */
    string databaseFileName;

    /** 最後の初期化エラー。 */
    string lastError;

    /**
     * Testerの開始日時前だけ新規Entryを止める。
     */
    bool isBeforeTesterTradeStart(const datetime fromTime) const {
        return this.isTester && this.testerTradeStartTime > 0 && fromTime < this.testerTradeStartTime;
    }

protected:
    /**
     * 単一通貨EAの生成時に入力設定以外の取得値を初期化する。
     */
    void resetRuntime(const string fromDatabaseName) {
        this.symbolName = "";
        this.accountServer = "";
        this.accountLogin = 0;
        this.magicNumber = 0;
        this.pointSize = 0.0;
        this.tickSize = 0.0;
        this.pipSize = 0.0;
        this.digits = 0;
        this.isTester = false;
        this.testerTradeStartTime = 0;
        this.sourceMode = "LIVE";
        this.runUid = "";
        this.contextKey = "";
        this.lockScope = "";
        this.databaseFileName = fromDatabaseName;
        this.lastError = "";
    }

    /**
     * LIVEとTESTERの保存先を分け、テスター時だけ開始日時を適用する。
     */
    bool initializeRuntime(const ENUM_TIMEFRAMES fromTimeFrame, const string fromDatabaseStem,
            const datetime fromTesterTradeStartTime) {
        this.isTester = Util::isStrategyTester();
        this.testerTradeStartTime = 0;
        this.sourceMode = "LIVE";
        this.databaseFileName = fromDatabaseStem + ".sqlite";
        if (this.isTester) {
            this.sourceMode = "TESTER";
            this.databaseFileName = fromDatabaseStem + "-tester.sqlite";
            if (fromTesterTradeStartTime < 0) {
                return this.fail("INVALID_TESTER_TRADE_START_TIME");
            }

            this.testerTradeStartTime = fromTesterTradeStartTime;
        }

        if (_Period != fromTimeFrame && (!this.protectionOnly || this.isTester)) {
            return this.fail(TimeUtil::convertTimeFrameToString(fromTimeFrame) + "_CHART_REQUIRED");
        }

        if (MQLInfoInteger(MQL_OPTIMIZATION)) {
            return this.fail("OPTIMIZATION_NOT_SUPPORTED");
        }

        return this.validateTradeInputs(fromTimeFrame);
    }

    /**
     * 口座とシンボルの確認後、価格単位を取得して既存EAの識別子を生成する。
     *
     * @param fromEaCode マジックナンバーのEAコード。
     * @param fromSessionUid H1複数通貨運用の共通起動ID。単一通貨は空文字。
     */
    bool initializeMarket(const ENUM_TIMEFRAMES fromTimeFrame, const int fromEaCode,
            const string fromSessionUid = "") {
        if (AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING) {
            return this.fail("HEDGING_ACCOUNT_REQUIRED");
        }

        this.accountServer = AccountInfoString(ACCOUNT_SERVER);
        this.accountLogin = AccountInfoInteger(ACCOUNT_LOGIN);
        if (this.accountServer == "" || this.accountLogin <= 0 || this.symbolName == ""
                || StringFind(this.accountServer, "|") >= 0 || StringFind(this.symbolName, "|") >= 0) {
            return this.fail("INVALID_CONTEXT");
        }

        if (!SymbolSelect(this.symbolName, true)) {
            return this.fail("SYMBOL_UNAVAILABLE");
        }

        this.digits = (int)SymbolInfoInteger(this.symbolName, SYMBOL_DIGITS);
        this.pointSize = SymbolInfoDouble(this.symbolName, SYMBOL_POINT);
        this.tickSize = SymbolInfoDouble(this.symbolName, SYMBOL_TRADE_TICK_SIZE);
        this.pipSize = this.pointSize * ZigZagElliotAnalysisProfile::getPipInPoints(this.digits);
        if (!MathIsValidNumber(this.pointSize) || this.pointSize <= 0.0
                || !MathIsValidNumber(this.tickSize) || this.tickSize <= 0.0
                || !MathIsValidNumber(this.pipSize) || this.pipSize <= 0.0) {
            return this.fail("INVALID_PRICE_UNITS");
        }

        MarketContext context(this.symbolName, fromTimeFrame);
        this.magicNumber = MagicNumberUtil::build(fromEaCode, context, STRATEGY_TYPE_MTF_3IN3);

        if (this.parentSessionUid != "") {
            return this.initializeIdentity(context.timeFrameLabel, this.parentSessionUid);
        }

        return this.initializeIdentity(context.timeFrameLabel, fromSessionUid);
    }

    /**
     * 初期化拒否理由を保持する。
     */
    bool fail(const string fromReason) {
        this.lastError = fromReason;

        return false;
    }

private:
    /**
     * H1は従来の数値判定と案内文を維持し、M5・M15は未取得値も明示的に拒否する。
     */
    bool validateTradeInputs(const ENUM_TIMEFRAMES fromTimeFrame) {
        bool rejectEmpty = fromTimeFrame != PERIOD_H1;
        if (!MathIsValidNumber(this.lotSize) || (rejectEmpty && this.lotSize == EMPTY_VALUE)
                || this.lotSize <= 0.0) {
            return this.fail("INVALID_LOT_SIZE");
        }

        if (!MathIsValidNumber(this.maxInitialStopLossPips)
                || (rejectEmpty && this.maxInitialStopLossPips == EMPTY_VALUE)
                || this.maxInitialStopLossPips <= 0.0) {
            if (fromTimeFrame == PERIOD_H1) {
                return this.fail("MAX_INITIAL_SL_UNSET: InpMaxInitialStopLossPipsへ正の上限pipsを設定してください");
            }

            return this.fail("MAX_INITIAL_SL_UNSET");
        }

        if (MathAbs(NormalizeDouble(this.maxInitialStopLossPips, 1)
                - this.maxInitialStopLossPips) > 0.00000001) {
            return this.fail("MAX_INITIAL_SL_REQUIRES_ONE_DECIMAL_PLACE");
        }

        return true;
    }

    /**
     * 同時起動を防ぐ排他範囲はセッションによらず固定し、Testerの復元キーだけをRun別にする。
     */
    bool initializeIdentity(const string fromTimeFrameLabel, const string fromSessionUid) {
        string identity = this.accountServer + "|" + IntegerToString(this.accountLogin);
        string target = this.symbolName + "|" + fromTimeFrameLabel + "|" + EaTextUtil::ticket(this.magicNumber);
        this.runUid = EaTextUtil::hash(this.sourceMode + "|" + identity + "|"
            + IntegerToString(ChartID()) + "|" + IntegerToString(TimeLocal()) + "|"
            + EaTextUtil::ticket(GetTickCount64()));
        if (fromSessionUid != "") {
            this.runUid = EaTextUtil::hash(fromSessionUid + "|" + target);
        } else if (this.protectionOnly) {
            // 同じチャートから同一時刻に複数の旧取引を復元してもRunを重複させない。
            this.runUid = EaTextUtil::hash(this.runUid + "|PROTECTION|" + target);
        }

        this.lockScope = this.sourceMode + "|" + identity + "|" + target;
        this.contextKey = fromTimeFrameLabel + "_EA_CONTEXT_V1|" + this.sourceMode + "|";
        if (this.isTester) {
            this.contextKey += this.runUid + "|";
        }

        this.contextKey += identity + "|" + target;
        if (StringLen(this.runUid) != 64) {
            return this.fail("HASH_UNAVAILABLE");
        }

        return true;
    }
};

#endif

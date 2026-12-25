//+------------------------------------------------------------------+
//|                                     EaCurrencyStrengthLoader.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_EA_CURRENCY_STRENGTH_LOADER_MQH
#define MSTNG_EA_CURRENCY_STRENGTH_LOADER_MQH

#include <Mstng\Database\Service\CurrencyStrengthExecutionInfoProvider.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankGapDirectionProvider.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * エントリー判定時点のM5順位を取得する。H1は長中期だけを使用する。
 */
class EaCurrencyStrengthLoader {
public:
    /**
     * 所有リソースを空状態で初期化する。
     */
    EaCurrencyStrengthLoader() {
        this.executionInfoProvider = NULL;
        this.gapDirectionProvider = NULL;
        this.currencyStrengthEnabled = false;
        this.longMediumGapDirectionEnabled = false;
    }

    /**
     * 初期化途中のリソースも解放する。
     */
    ~EaCurrencyStrengthLoader() {
        this.destroy();
    }

    /**
     * 判定で通貨強弱を利用するか返す。
     */
    bool isEnabled() const { return this.currencyStrengthEnabled; }

    /**
     * 通常版と同じ順位・増減Providerを表示なしで準備する。
     */
    template<typename Settings>
    bool initialize(const Settings &fromConfig, const string fromSymbol, string &fromError) {
        this.destroy();
        this.currencyStrengthEnabled = fromConfig.currencyStrengthEnabled;
        this.longMediumGapDirectionEnabled = fromConfig.longMediumGapDirectionEnabled;
        if (!this.currencyStrengthEnabled) {
            return true;
        }

        this.executionInfoProvider = new CurrencyStrengthExecutionInfoProvider(
            fromConfig.currencyStrengthDatabaseFileName, fromConfig.currencyStrengthDatabaseSplitByYear,
            fromConfig.currencyStrengthDatabaseUseCommonFolder, fromConfig.currencyStrengthDatabaseProfile,
            CURRENCY_STRENGTH_RANK_QUERY_MODE_LATEST_AT_OR_BEFORE, 15,
            fromConfig.currencyStrengthVoteWeightMode);
        if (this.executionInfoProvider == NULL) {
            fromError = "CURRENCY_STRENGTH_PROVIDER_UNAVAILABLE";

            return false;
        }

        if (this.longMediumGapDirectionEnabled) {
            string baseCurrency = SymbolInfoString(fromSymbol, SYMBOL_CURRENCY_BASE);
            string quoteCurrency = SymbolInfoString(fromSymbol, SYMBOL_CURRENCY_PROFIT);
            if (baseCurrency == "" || quoteCurrency == "") {
                fromError = "CURRENCY_STRENGTH_CURRENCY_UNAVAILABLE";

                return false;
            }

            this.gapDirectionProvider = new CurrencyStrengthRankGapDirectionProvider(
                fromConfig.currencyStrengthDatabaseFileName, fromConfig.currencyStrengthDatabaseSplitByYear,
                fromConfig.currencyStrengthDatabaseUseCommonFolder, fromConfig.currencyStrengthDatabaseProfile,
                fromConfig.currencyStrengthVoteWeightMode, Util::isStrategyTester(),
                baseCurrency, quoteCurrency, 15);
            if (this.gapDirectionProvider == NULL) {
                fromError = "CURRENCY_STRENGTH_GAP_PROVIDER_UNAVAILABLE";

                return false;
            }
        }

        return true;
    }

    /**
     * 今回のM5と一致する現在順位・必要な履歴だけを採用する。
     * 待機は回数未消費で再確認し、方向不明は通常のJudgeへ渡す。
     */
    bool load(MarketContext &fromMarketContext, string &fromError,
            const datetime fromBarTime, CurrencyStrengthExecutionInfo &fromInfo) {
        fromInfo.reset();
        if (!this.currencyStrengthEnabled) {
            return true;
        }

        fromError = "CURRENCY_STRENGTH_WAITING";
        if (this.executionInfoProvider == NULL || fromBarTime <= 0) {
            return false;
        }

        datetime executionTime = TimeCurrent();
        if (executionTime <= 0) {
            executionTime = fromBarTime;
        }

        bool longMediumOnly = fromMarketContext.timeFrame == PERIOD_H1;
        this.executionInfoProvider.load(fromMarketContext, executionTime, fromInfo, false, longMediumOnly);
        if (!this.matchesBar(fromMarketContext.timeFrame, fromBarTime, executionTime, fromInfo)) {
            return false;
        }

        fromInfo.longMediumGapDirectionFilterEnabled = this.longMediumGapDirectionEnabled;
        if (this.longMediumGapDirectionEnabled) {
            if (this.gapDirectionProvider == NULL) {
                return false;
            }

            this.gapDirectionProvider.load(fromInfo, fromInfo.longMediumGapDirection);
            if (!fromInfo.longMediumGapDirection.enabled || fromInfo.longMediumGapDirection.waiting
                    || fromInfo.longMediumGapDirection.targetM5BarTime != fromBarTime) {
                return false;
            }
        }

        fromError = "";

        return true;
    }

    /**
     * 所有する両Providerを解放する。
     */
    void destroy() {
        if (this.executionInfoProvider != NULL) {
            delete this.executionInfoProvider;
            this.executionInfoProvider = NULL;
        }

        if (this.gapDirectionProvider != NULL) {
            delete this.gapDirectionProvider;
            this.gapDirectionProvider = NULL;
        }
    }

private:
    /**
     * テスターの下位足価格を要求せず、対象足の範囲と順位の実時刻を照合する。
     */
    bool matchesBar(const ENUM_TIMEFRAMES fromPeriod, const datetime fromBarTime,
            const datetime fromExecutionTime, const CurrencyStrengthExecutionInfo &fromInfo) const {
        if (fromPeriod == PERIOD_M5) {
            return fromInfo.targetM5BarTime == fromBarTime && fromInfo.isExactM5Bar();
        }

        if (fromPeriod != PERIOD_H1 && fromPeriod != PERIOD_M15) {
            return false;
        }

        datetime target = fromExecutionTime - fromExecutionTime % PeriodSeconds(PERIOD_M5);
        if (target < fromBarTime || target >= fromBarTime + PeriodSeconds(fromPeriod)
                || fromInfo.targetM5BarTime != target) {
            return false;
        }

        if (fromPeriod == PERIOD_H1) {
            return fromInfo.isExactLongMediumM5Bar();
        }

        return fromInfo.isExactM5Bar();
    }

    /** エントリーに通貨強弱条件を使用する場合true。 */
    bool currencyStrengthEnabled;

    /** 長中期の増減方向一致を使用する場合true。 */
    bool longMediumGapDirectionEnabled;

    /** 現在M5の順位取得。チャート表示を所有しない。 */
    CurrencyStrengthExecutionInfoProvider *executionInfoProvider;

    /** 過去M5の長中期増減情報取得。 */
    CurrencyStrengthRankGapDirectionProvider *gapDirectionProvider;
};

#endif // MSTNG_EA_CURRENCY_STRENGTH_LOADER_MQH

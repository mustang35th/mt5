//+------------------------------------------------------------------+
//|                                CurrencyStrengthRankProviders.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_CURRENCY_STRENGTH_RANK_PROVIDERS_MQH
#define MSTNG_INDICATOR_CURRENCY_STRENGTH_RANK_PROVIDERS_MQH

#include <Mstng\Database\Service\CurrencyStrengthExecutionInfoProvider.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthGapRequirements.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthPairInfo.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthReadSettings.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankGapDirectionProvider.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankQueryMode.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 現在順位と順位差履歴の取得先を所有し、片方の生成失敗時も他方を独立に管理する。
 */
class CurrencyStrengthRankProviders {
public:
    /**
     * 両方の取得先を未生成にする。
     */
    CurrencyStrengthRankProviders() {
        this.executionInfoProvider = NULL;
        this.gapDirectionProvider = NULL;
    }

    /**
     * 保持する取得先を解放する。
     */
    ~CurrencyStrengthRankProviders() {
        this.release();
    }

    /**
     * 通貨強弱実行情報Providerを作成する。
     */
    void createProvider(const bool fromEnabled, const CurrencyStrengthReadSettings &fromSettings,
            const CurrencyStrengthPairInfo &fromPair, const CurrencyStrengthGapRequirements &fromRequirements,
            Logger &fromLogger) {
        this.release();
        if (!fromEnabled) {
            return;
        }

        if (fromSettings.databaseFileName == "" || !fromPair.hasBoth()) {
            fromLogger.error(
                __FUNCTION__,
                StringFormat(
                    "currency strength rank setting is invalid. file=%s base=%s quote=%s",
                    fromSettings.databaseFileName,
                    fromPair.baseCurrency,
                    fromPair.quoteCurrency
                )
            );

            return;
        }

        if (!this.createExecutionInfoProvider(fromSettings)) {
            fromLogger.error(__FUNCTION__, "currency strength execution info provider allocation failed");
        }

        if (fromRequirements.needsHistory() && !this.createGapDirectionProvider(fromSettings, fromPair)) {
            fromLogger.error(__FUNCTION__, "currency strength gap direction provider allocation failed");
        }
    }

    /**
     * 現在順位の取得先を返す。未生成の場合はNULL。
     */
    CurrencyStrengthExecutionInfoProvider *getExecutionInfoProvider() {
        return this.executionInfoProvider;
    }

    /**
     * 増減判定・メール用の履歴取得先を返す。未生成の場合はNULL。
     */
    CurrencyStrengthRankGapDirectionProvider *getGapDirectionProvider() {
        return this.gapDirectionProvider;
    }

    /**
     * 順位差履歴を先に解放し、現在順位のDB接続を閉じる。
     */
    void release() {
        if (this.gapDirectionProvider != NULL) {
            delete this.gapDirectionProvider;
            this.gapDirectionProvider = NULL;
        }

        if (this.executionInfoProvider != NULL) {
            this.executionInfoProvider.close();
            delete this.executionInfoProvider;
            this.executionInfoProvider = NULL;
        }
    }

private:
    /** 通貨強弱実行情報Provider。 */
    CurrencyStrengthExecutionInfoProvider *executionInfoProvider;

    /** 増減フィルタまたはメール表示が有効な場合だけ作成する履歴取得先。 */
    CurrencyStrengthRankGapDirectionProvider *gapDirectionProvider;

    /**
     * 判定時刻以前の最新順位を取得するProviderを作成する。
     */
    bool createExecutionInfoProvider(const CurrencyStrengthReadSettings &fromSettings) {
        this.executionInfoProvider = new CurrencyStrengthExecutionInfoProvider(
            fromSettings.databaseFileName, fromSettings.databaseSplitByYear, fromSettings.databaseUseCommonFolder,
            fromSettings.databaseProfile, CURRENCY_STRENGTH_RANK_QUERY_MODE_LATEST_AT_OR_BEFORE,
            fromSettings.refreshSeconds, fromSettings.voteWeightMode);

        return this.executionInfoProvider != NULL;
    }

    /**
     * 順位差の履歴が必要な場合に、対象ペアと実行環境に合わせたProviderを作成する。
     */
    bool createGapDirectionProvider(const CurrencyStrengthReadSettings &fromSettings,
            const CurrencyStrengthPairInfo &fromPair) {
        this.gapDirectionProvider = new CurrencyStrengthRankGapDirectionProvider(
            fromSettings.databaseFileName, fromSettings.databaseSplitByYear, fromSettings.databaseUseCommonFolder,
            fromSettings.databaseProfile, fromSettings.voteWeightMode, Util::isStrategyTester(),
            fromPair.baseCurrency, fromPair.quoteCurrency, fromSettings.refreshSeconds, true);

        return this.gapDirectionProvider != NULL;
    }
};

#endif // MSTNG_INDICATOR_CURRENCY_STRENGTH_RANK_PROVIDERS_MQH

//+------------------------------------------------------------------+
//|                                 CurrencyStrengthReadSettings.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_CURRENCY_STRENGTH_READ_SETTINGS_MQH
#define MSTNG_INDICATOR_CURRENCY_STRENGTH_READ_SETTINGS_MQH

#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>

/**
 * 順位・順位差・保存観測の取得先に共通する設定。履歴の更新周期は各取得元で管理する。
 */
struct CurrencyStrengthReadSettings {
    /** DBファイル名。 */
    string databaseFileName;

    /** 年別DBを使用する場合true。 */
    bool databaseSplitByYear;

    /** Commonフォルダを使用する場合true。 */
    bool databaseUseCommonFolder;

    /** DB参照プロファイル。 */
    CurrencyStrengthRankDatabaseProfile databaseProfile;

    /** 投票ウェイト方式。 */
    CurrencyStrengthVoteWeightMode voteWeightMode;

    /** 順位の再取得間隔（秒）。 */
    int refreshSeconds;

    /**
     * 通常版の設定からDB参照に必要な項目を取り出す。
     */
    void initialize(const ZigZagElliotConfig &fromConfig) {
        this.initializeWithInterval(fromConfig, fromConfig.currencyStrengthRefreshSeconds);
    }

    /**
     * DB設定を共有し、EAなど取得間隔が固定の呼出元は秒数を明示する。
     */
    template<typename Settings>
    void initializeWithInterval(const Settings &fromConfig, const int fromRefreshSeconds) {
        this.databaseFileName = fromConfig.currencyStrengthDatabaseFileName;
        this.databaseSplitByYear = fromConfig.currencyStrengthDatabaseSplitByYear;
        this.databaseUseCommonFolder = fromConfig.currencyStrengthDatabaseUseCommonFolder;
        this.databaseProfile = fromConfig.currencyStrengthDatabaseProfile;
        this.voteWeightMode = fromConfig.currencyStrengthVoteWeightMode;
        this.refreshSeconds = fromRefreshSeconds;
    }
};

#endif // MSTNG_INDICATOR_CURRENCY_STRENGTH_READ_SETTINGS_MQH

//+------------------------------------------------------------------+
//|                               CurrencyStrengthElliotDatabase.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_ELLIOT_DATABASE_MQH
#define MSTNG_CURRENCY_STRENGTH_ELLIOT_DATABASE_MQH

#include <Mstng\Indicator\CurrencyStrengthElliot\CurrencyStrengthElliotContext.mqh>

/**
 * 集計結果の保存条件、年別DBと保持期限の管理。
 */
class CurrencyStrengthElliotDatabase {
public:
    /**
     * 初期状態を設定する。
     */
    CurrencyStrengthElliotDatabase() {
        this.persistenceService = NULL;
        this.lastSavedM5BarTime = 0;
        this.lastDatabaseCleanupTime = 0;
    }

    /**
     * Controllerが所有するオブジェクトを参照する。
     */
    void bind(CurrencyStrengthElliotContext &fromState) {
        this.state = GetPointer(fromState);
    }

    /**
     * 再初期化時に前回の保存・整理時刻をリセットする。
     */
    void resetSaveTimes() {
        this.lastSavedM5BarTime = 0;
        this.lastDatabaseCleanupTime = 0;
    }

    /**
     * 通貨強弱データベースを初期化する。
     *
     * @return 初期化に成功した場合true。
     */
    bool initializeDatabase() {
        this.persistenceService = new CurrencyStrengthYearlyPersistenceService(
            state.config.databaseFileName,
            state.config.databaseSplitByYear,
            state.config.databaseUseCommonFolder
        );

        if (this.persistenceService == NULL) {
            return false;
        }

        datetime initialM5BarTime = 0;

        if (Util::isStrategyTester() && state.config.databaseSaveStartTime > 0) {
            initialM5BarTime = state.config.databaseSaveStartTime;
        }

        if (initialM5BarTime <= 0) {
            initialM5BarTime = iTime(_Symbol, PERIOD_M5, 0);
        }

        if (initialM5BarTime <= 0) {
            initialM5BarTime = TimeCurrent();
        }

        if (initialM5BarTime <= 0) {
            initialM5BarTime = TimeLocal();
        }

        return this.persistenceService.openFor(initialM5BarTime);
    }

    /**
     * 通貨強弱データベース関連リソースを解放する。
     */
    void releaseDatabaseResources() {
        if (this.persistenceService != NULL) {
            delete this.persistenceService;
            this.persistenceService = NULL;
        }

        this.resetSaveTimes();
    }

    /**
     * テスターでは未確定の集計を再試行し、通常運転では保存失敗を記録する。
     */
    CurrencyStrengthExecutionStatus saveSnapshot(const datetime m5BarTime, const bool isTester, const bool isComplete) {
        datetime calculatedAt = TimeCurrent();

        if (isTester) {
            calculatedAt = m5BarTime;
        } else if (calculatedAt <= 0) {
            calculatedAt = TimeLocal();
        }

        bool saveDatabase = shouldSaveDatabase(m5BarTime);

        if (isTester) {
            if (!state.config.databaseEnabled) {
                if (isComplete) {
                    return currencyStrengthExecutionSucceeded;
                }

                return currencyStrengthExecutionNotReady;
            }

            if (this.persistenceService == NULL
                    || m5BarTime <= 0) {
                return currencyStrengthExecutionFailed;
            }

            if (!state.config.databaseSavePartialRuns && !isComplete) {
                return currencyStrengthExecutionNotReady;
            }

            saveDatabase = true;
        }

        if (saveDatabase) {
            string activeCalculationVersion =
                CurrencyStrengthCalculationProfile::getCalculationVersion(
                    isTester,
                    state.config.voteWeightMode
                );
            string sourceMode = CurrencyStrengthCalculationProfile::getSourceMode(
                isTester
            );

            if (this.persistenceService.save(
                calculatedAt,
                m5BarTime,
                activeCalculationVersion,
                sourceMode,
                AccountInfoString(ACCOUNT_SERVER),
                AccountInfoInteger(ACCOUNT_LOGIN),
                ChartID(),
                state.calculator
            )) {
                this.lastSavedM5BarTime = m5BarTime;

                if (isTester) {
                    state.testerPersistedSnapshotCount++;
                }
            } else {
                state.logger.error(__FUNCTION__, "currency strength database save failed");

                if (isTester) {
                    return currencyStrengthExecutionFailed;
                }
            }
        }

        if (isTester) {
            if (state.config.databaseSavePartialRuns && state.config.databaseEnabled) {
                return currencyStrengthExecutionSucceeded;
            }

            if (isComplete) {
                return currencyStrengthExecutionSucceeded;
            }

            return currencyStrengthExecutionNotReady;
        }

        cleanupDatabase(calculatedAt);

        return currencyStrengthExecutionSucceeded;
    }

private:
    /** イベント間で共有する状態とリソース。 */
    CurrencyStrengthElliotContext *state;

    /** 年別DB保存サービス。 */
    CurrencyStrengthYearlyPersistenceService *persistenceService;

    /** 最終保存足。 */
    datetime lastSavedM5BarTime;

    /** 期限切れデータの最終削除時刻。 */
    datetime lastDatabaseCleanupTime;

    /**
     * 現在の集計結果をデータベースへ保存するか判定する。
     *
     * @param fromM5BarTime M5現在足の開始時刻。
     * @return 保存対象の場合true。
     */
    bool shouldSaveDatabase(const datetime fromM5BarTime) {
        if (this.persistenceService == NULL
                || state.calculator == NULL
                || fromM5BarTime <= 0) {
            return false;
        }

        if (!state.config.databaseSavePartialRuns
                && state.calculator.validPairCount
                    != state.calculator.getExpectedPairCount()) {
            return false;
        }

        if (state.config.databaseSaveEveryRefresh) {
            return true;
        }

        return fromM5BarTime != this.lastSavedM5BarTime;
    }

    /**
     * 保持期間を超えた通貨強弱集計を1日1回削除する。
     *
     * @param fromCalculatedAt 現在時刻。
     */
    void cleanupDatabase(const datetime fromCalculatedAt) {
        if (this.persistenceService == NULL
                || state.config.databaseRetentionDays <= 0
                || fromCalculatedAt <= 0) {
            return;
        }

        if (this.lastDatabaseCleanupTime > 0
                && fromCalculatedAt - this.lastDatabaseCleanupTime < 86400) {
            return;
        }

        long retentionSeconds = (long)state.config.databaseRetentionDays * 86400;
        datetime cutoff = (datetime)((long)fromCalculatedAt - retentionSeconds);

        if (!this.persistenceService.deleteRunsBefore(
            cutoff,
            CurrencyStrengthCalculationProfile::getSourceMode(false)
        )) {
            state.logger.error(__FUNCTION__, "old currency strength run deletion failed");

            return;
        }

        this.lastDatabaseCleanupTime = fromCalculatedAt;
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_ELLIOT_DATABASE_MQH

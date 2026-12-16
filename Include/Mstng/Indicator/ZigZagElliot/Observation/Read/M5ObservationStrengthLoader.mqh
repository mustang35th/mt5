//+------------------------------------------------------------------+
//|                                  M5ObservationStrengthLoader.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_M5_OBSERVATION_STRENGTH_LOADER_MQH
#define MSTNG_INDICATOR_M5_OBSERVATION_STRENGTH_LOADER_MQH

#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\M5BarTime.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationRefreshInterval.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthPairInfo.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthPanelText.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthReadSettings.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankDeltaEvaluator.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankDeltaHistoryProvider.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 保存M5観測へ通貨強弱履歴を対応付け、取得用キャッシュを所有する。
 * 設定と銘柄は起動時の値を受け取り、参照口座・時刻の変更時は呼出側がresetする。
 */
class M5ObservationStrengthLoader {
public:
    /**
     * 通貨強弱の未取得状態を設定する。
     */
    M5ObservationStrengthLoader() {
        this.strengthProvider = NULL;
        this.lastStrengthFullRefreshTick = 0;
        this.strengthApplied = false;
        this.lastAppliedStartTime = 0;
    }

    /**
     * 所有する通貨強弱の接続とキャッシュを解放する。
     */
    ~M5ObservationStrengthLoader() {
        this.reset();
    }

    /**
     * 口座・サーバー変更や時刻巻戻りで、以前の通貨強弱履歴を破棄する。
     */
    void reset() {
        this.lastStrengthFullRefreshTick = 0;
        this.strengthApplied = false;
        this.lastAppliedStartTime = 0;
        if (this.strengthProvider != NULL) {
            delete this.strengthProvider;
            this.strengthProvider = NULL;
        }
    }

    /**
     * 通貨強弱の表示範囲と直前M5をまとめて読み、観測時刻へ厳密に対応付ける。
     * 失敗時は古いキャッシュを表示せず、波動とは独立した取得状態を残す。
     * @param fromRecordsChangedStart 観測を置換した開始時刻。0は全件、fromEnd以降は置換なし。
     */
    void update(const ZigZagElliotConfig &fromConfig, const string fromSymbolName,
            M5ObservationHistoryRecord &fromRecords[], const datetime fromStart, const datetime fromEnd,
            const datetime fromKnownTime, const bool fromForce, const datetime fromRecordsChangedStart = 0) {
        M5ObservationHistoryStrength strength;
        bool loaded = false;
        datetime applyStart = fromRecordsChangedStart;
        if (!this.strengthApplied || fromForce || Util::isStrategyTester()) {
            applyStart = 0;
        }

        if (this.prepareStrength(fromConfig, fromSymbolName, strength)) {
            this.ensureProvider(fromConfig, strength);
            loaded = this.refreshHistory(fromStart, fromEnd, fromKnownTime, fromForce, strength, applyStart);
        }

        this.applyHistory(fromRecords, strength, loaded, applyStart, fromEnd);
        this.strengthApplied = loaded;
    }

    /**
     * 最後に通貨強弱を反映した開始時刻。反映なしの場合はupdateの範囲終端を返す。
     */
    datetime getLastAppliedStartTime() { return this.lastAppliedStartTime; }

private:
    /** 最後に通貨強弱を反映した区間の先頭時刻。 */
    datetime lastAppliedStartTime;

    /** 表示範囲だけの通貨強弱履歴を読む専用キャッシュ。 */
    CurrencyStrengthRankDeltaHistoryProvider *strengthProvider;

    /** 通貨強弱を全範囲取得した単調時計。 */
    ulong lastStrengthFullRefreshTick;

    /** 正常な取得結果を表示配列へ反映済みの場合true。失敗後は全件反映する。 */
    bool strengthApplied;

    /**
     * 表示用の基本情報を設定し、取得対象外の場合は理由を残す。
     */
    bool prepareStrength(const ZigZagElliotConfig &fromConfig, const string fromSymbolName,
            M5ObservationHistoryStrength &fromStrength) {
        fromStrength.clear();
        CurrencyStrengthPairInfo pair;
        pair.load(fromSymbolName);

        fromStrength.enabled = fromConfig.currencyStrengthEnabled;
        fromStrength.baseCurrency = pair.baseCurrency;
        fromStrength.quoteCurrency = pair.quoteCurrency;
        fromStrength.weightLabel = CurrencyStrengthPanelText::getWeightLabel(fromConfig.currencyStrengthVoteWeightMode);

        if (!fromStrength.enabled) {
            fromStrength.status = "無効";
        } else if (!pair.isDistinctPair()) {
            fromStrength.status = "対象外";
        } else if (!CurrencyStrengthCalculationProfile::isVoteWeightModeValid(
                fromConfig.currencyStrengthVoteWeightMode)) {
            fromStrength.status = "設定エラー";
        } else {
            return true;
        }

        return false;
    }

    /**
     * 銘柄と設定に対応する履歴取得先を初回だけ生成する。
     */
    void ensureProvider(const ZigZagElliotConfig &fromConfig, const M5ObservationHistoryStrength &fromStrength) {
        if (this.strengthProvider == NULL) {
            CurrencyStrengthReadSettings settings;
            settings.initialize(fromConfig);
            this.strengthProvider = new CurrencyStrengthRankDeltaHistoryProvider(
                settings.databaseFileName, settings.databaseSplitByYear,
                settings.databaseUseCommonFolder, settings.databaseProfile,
                settings.voteWeightMode, Util::isStrategyTester(),
                fromStrength.baseCurrency, fromStrength.quoteCurrency);
        }
    }

    /**
     * 比較用の直前M5から既知時刻までを取得し、履歴変更分も反映範囲に含める。
     * @param fromApplyStart 観測または通貨強弱のうち先に変更された時刻。0は全件。
     */
    bool refreshHistory(const datetime fromStart, const datetime fromEnd, const datetime fromKnownTime,
            const bool fromForce, M5ObservationHistoryStrength &fromStrength, datetime &fromApplyStart) {
        if (this.strengthProvider == NULL) {
            fromStrength.status = "取得失敗";

            return false;
        }

        datetime startTime = (datetime)MathMax(M5BarTime::seconds(), M5BarTime::getPreviousBarTime(fromStart));
        datetime targetTime = (datetime)MathMin(M5BarTime::getPreviousBarTime(fromEnd), M5BarTime::getBarTime(fromKnownTime));
        if (targetTime < startTime) {
            return false;
        }

        // 通常は末尾を再取得し、過去分の遅延保存・修正は定期全範囲読込で反映する。
        datetime changedStart = startTime;
        bool changed = false;
        ulong nowTick = GetTickCount64();
        bool fullRefresh = fromForce || Util::isStrategyTester()
            || this.lastStrengthFullRefreshTick == 0
            || nowTick - this.lastStrengthFullRefreshTick >= M5_OBSERVATION_STRENGTH_REFRESH_MS;
        if (!this.strengthProvider.refresh(startTime, targetTime, fullRefresh, changedStart, changed, true)) {
            this.handleRefreshFailure(fromStrength);

            return false;
        }

        if (changed) {
            fromApplyStart = (datetime)MathMin((long)fromApplyStart, (long)changedStart);
        }
        if (fullRefresh) {
            this.lastStrengthFullRefreshTick = nowTick;
        }

        return true;
    }

    /**
     * 前回履歴を表示しないため保持の案内を取り除き、次回の全件取得に備える。
     */
    void handleRefreshFailure(M5ObservationHistoryStrength &fromStrength) {
        this.lastStrengthFullRefreshTick = 0;
        fromStrength.status = this.strengthProvider.getStatusText();
        int retainedSuffix = StringFind(fromStrength.status, "（前回履歴を保持）");
        if (retainedSuffix >= 0) {
            fromStrength.status = StringSubstr(fromStrength.status, 0, retainedSuffix);
        }

        this.strengthProvider.reopenDatabase();
    }

    /**
     * 成功時は変更区間だけに反映し、未取得時は全観測の古い順位を消す。
     */
    void applyHistory(M5ObservationHistoryRecord &fromRecords[], const M5ObservationHistoryStrength &fromStrength,
            const bool fromLoaded, const datetime fromApplyStart, const datetime fromEnd) {
        this.lastAppliedStartTime = fromEnd;
        for (int i = 0; i < ArraySize(fromRecords); i++) {
            if (fromLoaded && fromRecords[i].barTime < fromApplyStart) {
                continue;
            }

            this.lastAppliedStartTime = (datetime)MathMin((long)this.lastAppliedStartTime, (long)fromRecords[i].barTime);
            fromRecords[i].strength = fromStrength;
            if (fromLoaded) {
                applyStrengthPoint(this.strengthProvider.points, this.strengthProvider.startIndex,
                    fromRecords[i].barTime, fromRecords[i].strength);
            }
        }
    }

    /**
     * 同時刻の履歴だけを割り当て、300秒前が欠けている場合は比較しない。
     * 通貨強弱の集計IDは観測Run IDと結合せず、そのまま出典として保持する。
     */
    static void applyStrengthPoint(const CurrencyStrengthPairRankPoint &fromPoints[],
            const int fromStartIndex, const datetime fromTime, M5ObservationHistoryStrength &fromStrength) {
        fromStrength.longMedium.clear();
        fromStrength.mediumShort.clear();
        fromStrength.sourceMode = "";
        fromStrength.runId = 0;
        fromStrength.barTime = 0;
        fromStrength.updatedAt = 0;
        fromStrength.status = "未記録";
        if (!M5BarTime::isBarTime(fromTime)) {
            return;
        }

        int currentIndex = CurrencyStrengthRankDeltaEvaluator::findIndex(fromPoints, fromStartIndex, fromTime);
        if (currentIndex < 0 || fromPoints[currentIndex].runId <= 0
                || (fromPoints[currentIndex].sourceMode != "LIVE" && fromPoints[currentIndex].sourceMode != "TESTER")) {
            return;
        }

        int previousIndex = CurrencyStrengthRankDeltaEvaluator::findIndex(fromPoints, fromStartIndex,
            M5BarTime::getPreviousBarTime(fromTime));
        CurrencyStrengthPairRankPoint previous;
        previous.reset();
        if (previousIndex >= 0) {
            previous = fromPoints[previousIndex];
        }

        fillStrengthPeriod(fromPoints[currentIndex], previous, previousIndex >= 0, true, fromStrength.longMedium);
        fillStrengthPeriod(fromPoints[currentIndex], previous, previousIndex >= 0, false, fromStrength.mediumShort);
        fromStrength.sourceMode = fromPoints[currentIndex].sourceMode;
        fromStrength.runId = fromPoints[currentIndex].runId;
        fromStrength.barTime = fromPoints[currentIndex].m5BarTime;
        fromStrength.updatedAt = fromPoints[currentIndex].updatedAt;
        if (fromStrength.longMedium.valid || fromStrength.mediumShort.valid) {
            fromStrength.status = "取得済み";
        }
    }

    /**
     * 順位1～8を検証し、同じ参照元の直前M5に対する順位差の増減を求める。
     * 同順位による差0や前M5比0も、有効な数値として保持する。
     */
    static void fillStrengthPeriod(const CurrencyStrengthPairRankPoint &fromCurrent,
            const CurrencyStrengthPairRankPoint &fromPrevious, const bool fromHasPrevious,
            const bool fromLongMedium, M5ObservationHistoryStrengthPeriod &fromPeriod) {
        fromPeriod.clear();
        if (fromCurrent.runId <= 0 || !M5BarTime::isBarTime(fromCurrent.m5BarTime)
                || (fromCurrent.sourceMode != "LIVE" && fromCurrent.sourceMode != "TESTER")) {
            return;
        }

        int baseRank = fromCurrent.baseMediumShortTermAverageRank;
        int quoteRank = fromCurrent.quoteMediumShortTermAverageRank;
        int previousBaseRank = fromPrevious.baseMediumShortTermAverageRank;
        int previousQuoteRank = fromPrevious.quoteMediumShortTermAverageRank;
        if (fromLongMedium) {
            baseRank = fromCurrent.baseLongMediumTermAverageRank;
            quoteRank = fromCurrent.quoteLongMediumTermAverageRank;
            previousBaseRank = fromPrevious.baseLongMediumTermAverageRank;
            previousQuoteRank = fromPrevious.quoteLongMediumTermAverageRank;
        }
        if (baseRank < 1 || baseRank > 8 || quoteRank < 1 || quoteRank > 8) {
            return;
        }

        fromPeriod.valid = true;
        fromPeriod.baseRank = baseRank;
        fromPeriod.quoteRank = quoteRank;
        fromPeriod.gap = quoteRank - baseRank;
        if (!fromHasPrevious || fromPrevious.runId <= 0 || fromPrevious.sourceMode != fromCurrent.sourceMode
                || fromPrevious.m5BarTime != M5BarTime::getPreviousBarTime(fromCurrent.m5BarTime)
                || previousBaseRank < 1 || previousBaseRank > 8 || previousQuoteRank < 1 || previousQuoteRank > 8) {
            return;
        }

        fromPeriod.comparable = true;
        fromPeriod.delta = fromPeriod.gap - (previousQuoteRank - previousBaseRank);
    }
};

#endif // MSTNG_INDICATOR_M5_OBSERVATION_STRENGTH_LOADER_MQH

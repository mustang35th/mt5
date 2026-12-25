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
        datetime applyStart = this.resolveApplyStart(fromForce, fromRecordsChangedStart);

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
     * 初回・取得失敗後・強制更新・テスターは全件に反映し、通常は観測の変更位置から反映する。
     */
    datetime resolveApplyStart(const bool fromForce, const datetime fromRecordsChangedStart) {
        if (!this.strengthApplied || fromForce || Util::isStrategyTester()) {
            return 0;
        }

        return fromRecordsChangedStart;
    }

    /**
     * 遅延保存や過去の修正を拾うため定期的に全範囲を取得する。反映範囲は変更内容で決める。
     */
    bool needsFullRefresh(const ulong fromNowTick, const bool fromForce) {
        return fromForce || Util::isStrategyTester()
            || this.lastStrengthFullRefreshTick == 0
            || fromNowTick - this.lastStrengthFullRefreshTick >= M5_OBSERVATION_STRENGTH_REFRESH_MS;
    }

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

        datetime changedStart = startTime;
        bool changed = false;
        ulong nowTick = GetTickCount64();
        bool fullRefresh = this.needsFullRefresh(nowTick, fromForce);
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
     * 保存観測では取得結果だけを表示し、次回の全件取得に備える。
     */
    void handleRefreshFailure(M5ObservationHistoryStrength &fromStrength) {
        this.lastStrengthFullRefreshTick = 0;
        fromStrength.status = this.strengthProvider.getBaseStatusText();

        this.strengthProvider.reopenDatabase();
    }

    /**
     * 時刻昇順の観測を末尾からたどり、成功時は変更区間だけに反映する。
     * 未取得時は全観測の古い順位を消す。
     */
    void applyHistory(M5ObservationHistoryRecord &fromRecords[], const M5ObservationHistoryStrength &fromStrength,
            const bool fromLoaded, const datetime fromApplyStart, const datetime fromEnd) {
        int hintIndex = -1;
        this.lastAppliedStartTime = fromEnd;
        for (int i = ArraySize(fromRecords) - 1; i >= 0; i--) {
            datetime barTime = fromRecords[i].barTime;
            if (fromLoaded && barTime < fromApplyStart) {
                break;
            }

            this.lastAppliedStartTime = (datetime)MathMin((long)this.lastAppliedStartTime, (long)barTime);
            fromRecords[i].strength = fromStrength;
            if (fromLoaded) {
                hintIndex = applyStrengthPoint(this.strengthProvider.points, this.strengthProvider.startIndex,
                    barTime, fromRecords[i].strength, hintIndex);
            }
        }
    }

    /**
     * 同時刻の履歴だけを割り当て、300秒前が欠けている場合は比較しない。
     * 通貨強弱の集計IDは観測Run IDと結合せず、そのまま出典として保持する。
     *
     * @return 次の観測の検索に使う直前M5の位置。未取得時は-1。
     */
    static int applyStrengthPoint(const CurrencyStrengthPairRankPoint &fromPoints[],
            const int fromStartIndex, const datetime fromTime, M5ObservationHistoryStrength &fromStrength,
            const int fromHintIndex = -1) {
        fromStrength.longMedium.clear();
        fromStrength.mediumShort.clear();
        fromStrength.sourceMode = "";
        fromStrength.runId = 0;
        fromStrength.barTime = 0;
        fromStrength.updatedAt = 0;
        fromStrength.status = "未記録";
        if (!M5BarTime::isBarTime(fromTime)) {
            return -1;
        }

        int currentIndex = CurrencyStrengthRankDeltaEvaluator::findIndex(fromPoints, fromStartIndex,
            fromTime, fromHintIndex);
        if (currentIndex < 0 || fromPoints[currentIndex].runId <= 0
                || (fromPoints[currentIndex].sourceMode != "LIVE" && fromPoints[currentIndex].sourceMode != "TESTER")) {
            return -1;
        }

        int previousIndex = CurrencyStrengthRankDeltaEvaluator::findIndex(fromPoints, fromStartIndex,
            M5BarTime::getPreviousBarTime(fromTime), currentIndex);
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

        return previousIndex;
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

        if (!CurrencyStrengthRankDeltaEvaluator::evaluatePointGap(fromCurrent, fromCurrent.m5BarTime,
                fromLongMedium, fromPeriod.baseRank, fromPeriod.quoteRank, fromPeriod.gap)) {
            return;
        }

        fromPeriod.valid = true;
        int previousGap = 0;
        if (!fromHasPrevious || fromPrevious.sourceMode != fromCurrent.sourceMode
                || !CurrencyStrengthRankDeltaEvaluator::getGap(fromPrevious,
                    M5BarTime::getPreviousBarTime(fromCurrent.m5BarTime), fromLongMedium, previousGap)) {
            return;
        }

        fromPeriod.comparable = true;
        fromPeriod.delta = CurrencyStrengthRankDeltaEvaluator::calculateDelta(fromPeriod.gap, previousGap);
    }
};

#endif // MSTNG_INDICATOR_M5_OBSERVATION_STRENGTH_LOADER_MQH

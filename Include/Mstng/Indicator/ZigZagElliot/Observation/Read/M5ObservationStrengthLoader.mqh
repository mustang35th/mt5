//+------------------------------------------------------------------+
//|                                  M5ObservationStrengthLoader.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_M5_OBSERVATION_STRENGTH_LOADER_MQH
#define MSTNG_INDICATOR_M5_OBSERVATION_STRENGTH_LOADER_MQH

#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\M5BarTime.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Read\M5ObservationStrengthMapper.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationRefreshInterval.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthPairInfo.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthPanelText.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthReadSettings.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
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
        this.inactiveCount = 0;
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
        this.inactiveCount = 0;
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
        bool inactive = false;
        datetime applyStart = this.resolveApplyStart(fromForce, fromRecordsChangedStart);

        if (this.prepareStrength(fromConfig, fromSymbolName, strength, inactive)) {
            this.ensureProvider(fromConfig, strength);
            loaded = this.refreshHistory(fromStart, fromEnd, fromKnownTime, fromForce, strength, applyStart);
        } else if (inactive && this.canReuseInactive(fromRecords, strength, fromForce, fromEnd, fromRecordsChangedStart)) {
            this.lastAppliedStartTime = fromEnd;

            return;
        }

        this.applyHistory(fromRecords, strength, loaded, applyStart, fromEnd);
        this.strengthApplied = loaded;
        this.inactiveCount = 0;
        if (inactive) {
            this.inactiveCount = ArraySize(fromRecords);
        }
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

    /** 直前に無効・対象外の同じ表示値を全件へ反映した観測数。 */
    int inactiveCount;

    /**
     * 観測の置換がなく、全件に反映済みの無効・対象外の表示値が変わっていないか確認する。
     * 前回一律に設定した値は、再利用する配列の先頭で照合する。
     */
    bool canReuseInactive(const M5ObservationHistoryRecord &fromRecords[], const M5ObservationHistoryStrength &fromStrength,
            const bool fromForce, const datetime fromEnd, const datetime fromRecordsChangedStart) {
        if (this.inactiveCount == 0 || this.inactiveCount != ArraySize(fromRecords) || fromEnd <= 0
                || fromRecordsChangedStart < fromEnd || fromForce || Util::isStrategyTester()) {
            return false;
        }

        return fromRecords[0].strength.enabled == fromStrength.enabled
            && fromRecords[0].strength.status == fromStrength.status
            && fromRecords[0].strength.baseCurrency == fromStrength.baseCurrency
            && fromRecords[0].strength.quoteCurrency == fromStrength.quoteCurrency
            && fromRecords[0].strength.weightLabel == fromStrength.weightLabel;
    }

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
     * @param fromInactive 無効または対象外で、履歴を取得せずに表示値が決まる場合true。
     */
    bool prepareStrength(const ZigZagElliotConfig &fromConfig, const string fromSymbolName,
            M5ObservationHistoryStrength &fromStrength, bool &fromInactive) {
        fromStrength.clear();
        CurrencyStrengthPairInfo pair;
        pair.load(fromSymbolName);

        fromStrength.enabled = fromConfig.currencyStrengthEnabled;
        fromStrength.baseCurrency = pair.baseCurrency;
        fromStrength.quoteCurrency = pair.quoteCurrency;
        fromStrength.weightLabel = CurrencyStrengthPanelText::getWeightLabel(fromConfig.currencyStrengthVoteWeightMode);

        fromInactive = !fromStrength.enabled || !pair.isDistinctPair();
        if (!fromStrength.enabled) {
            fromStrength.status = "無効";
        } else if (fromInactive) {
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
        if (!this.strengthProvider.refreshForObservation(startTime, targetTime, fullRefresh, changedStart, changed)) {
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
                hintIndex = M5ObservationStrengthMapper::applyStrengthPoint(this.strengthProvider.points,
                    this.strengthProvider.startIndex, barTime, fromRecords[i].strength, hintIndex);
            }
        }
    }
};

#endif // MSTNG_INDICATOR_M5_OBSERVATION_STRENGTH_LOADER_MQH

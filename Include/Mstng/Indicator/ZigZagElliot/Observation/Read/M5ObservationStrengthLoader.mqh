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
        if (this.strengthProvider != NULL) {
            delete this.strengthProvider;
            this.strengthProvider = NULL;
        }
    }

    /**
     * 選択したM5と比較用の直前M5だけを読み、失敗時は以前の順位を残さない。
     * @return 同じ足を再選択した場合にもパネルを組み直す必要があればtrue。
     */
    bool update(const ZigZagElliotConfig &fromConfig, const string fromSymbolName,
            M5ObservationSummary &fromRecord, const datetime fromKnownTime) {
        if (!this.prepareStrength(fromConfig, fromSymbolName, fromRecord.strength)) {
            return true;
        }

        datetime bar = fromRecord.barTime;
        if (bar <= 0 || bar > fromKnownTime) {
            fromRecord.strength.status = "未記録";

            return true;
        }

        this.ensureProvider(fromConfig, fromRecord.strength);
        if (this.strengthProvider == NULL) {
            fromRecord.strength.status = "取得失敗";

            return true;
        }

        ulong nowTick = GetTickCount64();
        bool fullRefresh = this.needsFullRefresh(nowTick);
        datetime start = (datetime)MathMax(M5BarTime::seconds(), M5BarTime::getPreviousBarTime(bar));
        datetime changedStart = start;
        bool changed = false;
        if (!this.strengthProvider.refreshForObservation(start, bar, fullRefresh, changedStart, changed)) {
            this.handleRefreshFailure(fromRecord.strength);

            return true;
        }

        if (fullRefresh) {
            this.lastStrengthFullRefreshTick = nowTick;
        }

        M5ObservationStrengthMapper::applyStrengthPoint(this.strengthProvider.points,
            this.strengthProvider.startIndex, bar, fromRecord.strength, -1);

        return changed || fullRefresh;
    }

private:
    /** 保持する順位履歴の参照先。 */
    CurrencyStrengthRankDeltaHistoryProvider *strengthProvider;

    /** 直近の全件再照合時刻。 */
    ulong lastStrengthFullRefreshTick;

    /**
     * 同じ時刻の再選択でも期限到達時はDBに再照会する。
     */
    bool needsFullRefresh(const ulong fromNowTick) {
        return Util::isStrategyTester()
            || this.lastStrengthFullRefreshTick == 0
            || fromNowTick < this.lastStrengthFullRefreshTick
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
     * 保存観測では取得結果だけを表示し、次回の全件取得に備える。
     */
    void handleRefreshFailure(M5ObservationHistoryStrength &fromStrength) {
        this.lastStrengthFullRefreshTick = 0;
        fromStrength.status = this.strengthProvider.getBaseStatusText();

        this.strengthProvider.reopenDatabase();
    }
};

#endif // MSTNG_INDICATOR_M5_OBSERVATION_STRENGTH_LOADER_MQH

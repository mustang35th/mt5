//+------------------------------------------------------------------+
//|                          ZigZagElliotRankDeltaBandController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_ZIG_ZAG_ELLIOT_RANK_DELTA_BAND_CONTROLLER_MQH
#define MSTNG_INDICATOR_ZIG_ZAG_ELLIOT_RANK_DELTA_BAND_CONTROLLER_MQH

#include <Mstng\Draw\ChartMouseMoveSubscription.mqh>
#include <Mstng\Draw\DrawCurrencyStrengthRankDeltaRibbon.mqh>
#include <Mstng\Indicator\ZigZagElliot\AuxiliaryUpdateSchedule.mqh>
#include <Mstng\Indicator\ZigZagElliot\CurrencyStrengthReadSettings.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotRankDeltaBandHistory.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 順位差増減帯の履歴・描画とマウス移動通知の寿命を管理する。
 */
class ZigZagElliotRankDeltaBandController {
public:
    /**
     * 非表示のときは履歴と描画を生成しない。
     */
    ZigZagElliotRankDeltaBandController() {
        this.rankDeltaBandHistory = NULL;
        this.rankDeltaRibbon = NULL;
        this.lastRankDeltaBandCheck = 0;
    }

    /**
     * 通常チャートとビジュアルテスターの表示に限り、順位差帯の履歴と描画を用意する。
     */
    bool initialize(const string fromSymbolName, const ZigZagElliotConfig &fromConfig, const bool fromTimerMode) {
        if (!fromConfig.currencyStrengthEnabled || !fromConfig.currencyStrengthRankDeltaBandVisible
                || (!fromTimerMode && !MQLInfoInteger(MQL_VISUAL_MODE))) {
            return true;
        }

        string baseCurrency = SymbolInfoString(fromSymbolName, SYMBOL_CURRENCY_BASE);
        string quoteCurrency = SymbolInfoString(fromSymbolName, SYMBOL_CURRENCY_PROFIT);
        if (baseCurrency == "" || quoteCurrency == "" || baseCurrency == quoteCurrency) {
            return true;
        }

        CurrencyStrengthReadSettings settings;
        settings.initialize(fromConfig);
        this.rankDeltaBandHistory = new ZigZagElliotRankDeltaBandHistory(
            settings.databaseFileName, settings.databaseSplitByYear,
            settings.databaseUseCommonFolder, settings.databaseProfile,
            settings.voteWeightMode, !fromTimerMode, baseCurrency, quoteCurrency,
            settings.refreshSeconds);
        string suffix = StringFormat("%I64u", GetMicrosecondCount());
        this.rankDeltaRibbon = new DrawCurrencyStrengthRankDeltaRibbon(ChartID(), suffix, baseCurrency, quoteCurrency);

        return this.rankDeltaBandHistory != NULL && this.rankDeltaRibbon != NULL;
    }

    /**
     * チャート足の履歴を更新し、内容変更時または定期確認時だけ描画する。
     */
    void update(const int fromRatesTotal, const int fromPrevCalculated, const datetime &fromTime[],
            const bool fromPending) {
        if (this.rankDeltaBandHistory == NULL || this.rankDeltaRibbon == NULL) {
            return;
        }

        int revision = this.rankDeltaBandHistory.getRevision();
        if (!this.rankDeltaBandHistory.update(fromRatesTotal, fromPrevCalculated, fromTime, TimeCurrent())) {
            return;
        }

        if (revision != this.rankDeltaBandHistory.getRevision()
                || this.isDue(GetTickCount64())) {
            this.draw(fromPending);
        }
    }

    /**
     * タイマーでは履歴を再取得せず表示だけを定期確認する。
     */
    void onTimer(const ulong fromEntryTick, const bool fromPending) {
        if (this.rankDeltaRibbon != NULL && this.isDue(fromEntryTick)) {
            this.draw(fromPending);
        }
    }

    /**
     * 表示範囲の変更や描画失敗を確認する。履歴のDB取得は行わない。
     */
    void draw(const bool fromPending) {
        if (fromPending) {
            return;
        }

        if (this.rankDeltaRibbon == NULL || this.rankDeltaBandHistory == NULL) {
            return;
        }

        this.lastRankDeltaBandCheck = GetTickCount64();
        this.rankDeltaBandMouseMove.acquire(ChartID());
        this.rankDeltaRibbon.draw(this.rankDeltaBandHistory);
    }

    /**
     * 表示中の帯へマウス位置を渡す。
     */
    void onMouseMove(const int fromMouseX, const int fromMouseY) {
        if (this.rankDeltaRibbon != NULL) {
            this.rankDeltaRibbon.handleMouseMove(fromMouseX, fromMouseY, this.rankDeltaBandHistory);
        }
    }

    /**
     * マウス通知、描画、履歴の順に解放する。
     */
    void destroy() {
        this.rankDeltaBandMouseMove.release();
        if (this.rankDeltaRibbon != NULL) {
            delete this.rankDeltaRibbon;
            this.rankDeltaRibbon = NULL;
        }

        if (this.rankDeltaBandHistory != NULL) {
            delete this.rankDeltaBandHistory;
            this.rankDeltaBandHistory = NULL;
        }

        this.lastRankDeltaBandCheck = 0;
    }

private:
    /** 長中期・中短期をまとめたチャート足ごとの順位差履歴。 */
    ZigZagElliotRankDeltaBandHistory *rankDeltaBandHistory;

    /** メインチャートの2段の順位差増減帯。 */
    DrawCurrencyStrengthRankDeltaRibbon *rankDeltaRibbon;

    /** 同一チャート内で共有するツールチップ用のマウス移動通知。 */
    ChartMouseMoveSubscription rankDeltaBandMouseMove;

    /** 最後に帯の表示位置とマウス通知を確認した時刻（ミリ秒）。 */
    ulong lastRankDeltaBandCheck;

    /**
     * チャートごとに定期確認の時刻をずらす。
     */
    bool isDue(const ulong fromTick) {
        return AuxiliaryUpdateSchedule::isDue(fromTick, this.lastRankDeltaBandCheck,
            10000, ChartID(), 2, Util::isStrategyTester());
    }
};

#endif // MSTNG_INDICATOR_ZIG_ZAG_ELLIOT_RANK_DELTA_BAND_CONTROLLER_MQH

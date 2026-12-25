//+------------------------------------------------------------------+
//|                                      EaIndicatorWaveAnalyzer.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_EA_INDICATOR_WAVE_ANALYZER_MQH
#define MSTNG_EA_INDICATOR_WAVE_ANALYZER_MQH

#include <MstngEaCommon\Config\EaIndicatorSettings.mqh>
#include <MstngEaCommon\Strategy\EaCurrencyStrengthLoader.mqh>
#include <MstngEaCommon\Strategy\EaWaveAnalyzer.mqh>

/**
 * 統合EAのM15・H1だけに、エントリー時刻と一致する通貨強弱を渡す。
 */
class EaIndicatorWaveAnalyzer : public EaWaveAnalyzer {
public:
    /**
     * 単体版では無効のままにし、初期化前に統合EAから設定を受け取る。
     */
    void setIndicatorSettings(const EaIndicatorSettings &fromSettings) {
        this.indicator = fromSettings;
    }

protected:
    /** 時間足ごとの判定設定。 */
    EaIndicatorSettings indicator;

    /** 判定時のM5順位を取得する。 */
    EaCurrencyStrengthLoader strengthLoader;

    /**
     * 未取得の場合は準備完了を取り消し、回数未消費のまま同じ足での再試行を許可する。
     */
    bool prepareEntryStrength(const datetime fromBarTime, string &fromReason) {
        if (!this.indicator.enabled || !this.indicator.currencyStrengthEnabled) {
            return true;
        }

        CurrencyStrengthExecutionInfo info;
        this.lastError = "CURRENCY_STRENGTH_WAITING";
        if (!this.strengthLoader.isEnabled()
                || !this.strengthLoader.load(this.marketContext, this.lastError, fromBarTime, info)) {
            fromReason = this.lastError;

            return this.finishPreparation(false, fromReason);
        }

        this.elliotAll.isCurrencyStrengthEntryFilterEnabled = true;
        this.elliotAll.setCurrencyStrengthExecutionInfo(info);

        return true;
    }
};

#endif // MSTNG_EA_INDICATOR_WAVE_ANALYZER_MQH

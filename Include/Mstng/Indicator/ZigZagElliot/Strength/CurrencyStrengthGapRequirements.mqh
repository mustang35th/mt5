//+------------------------------------------------------------------+
//|                              CurrencyStrengthGapRequirements.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_GAP_REQUIREMENTS_MQH
#define MSTNG_CURRENCY_STRENGTH_GAP_REQUIREMENTS_MQH

#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>

/**
 * 通貨強弱の順位差増減について、履歴を取得する期間と判定時に待機する期間を区別する。
 * 時間足別の判定条件は設定側で解決し、メール表示だけでは判定を待たせない。
 */
struct CurrencyStrengthGapRequirements {
    /** 長中期の増減を判定に使う場合true。 */
    bool longMediumEnabled;

    /** 中短期の増減を判定に使う場合true。 */
    bool mediumShortEnabled;

    /** メール用に両期間の増減を取得する場合true。 */
    bool mailEnabled;

    /**
     * 初期化前と解放時は全期間の取得と待機を解除する。
     */
    void reset() {
        this.longMediumEnabled = false;
        this.mediumShortEnabled = false;
        this.mailEnabled = false;
    }

    /**
     * 通常版の時間足別設定を取得処理と待機処理で共有する。
     */
    void initialize(const ZigZagElliotConfig &fromConfig, const ENUM_TIMEFRAMES fromTimeFrame) {
        this.longMediumEnabled = fromConfig.isLongMediumGapDirectionEnabled(fromTimeFrame);
        this.mediumShortEnabled = fromConfig.isMediumShortGapDirectionEnabled(fromTimeFrame);
        this.mailEnabled = fromConfig.currencyStrengthEnabled && fromConfig.currencyStrengthGapMailEnabled;
    }

    /**
     * 判定に必要な期間があり、対象M5を固定する場合true。
     */
    bool needsWait() const {
        return this.longMediumEnabled || this.mediumShortEnabled;
    }

    /**
     * 判定またはメールのために順位差の履歴を取得する場合true。
     */
    bool needsHistory() const {
        return this.needsWait() || this.mailEnabled;
    }

    /**
     * 履歴取得時に長中期に加えて中短期も取得する場合true。
     */
    bool needsMediumShortHistory() const {
        return this.mediumShortEnabled || this.mailEnabled;
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_GAP_REQUIREMENTS_MQH

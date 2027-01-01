//+------------------------------------------------------------------+
//|                               CurrencyStrengthAllRankContext.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_ALL_RANK_CONTEXT_MQH
#define MSTNG_CURRENCY_STRENGTH_ALL_RANK_CONTEXT_MQH

#include <Mstng\Constant\ConstantCurrency.mqh>
#include <Mstng\Indicator\CurrencyStrengthAllRankHistory\CurrencyStrengthAllRankTiming.mqh>
#include <Mstng\Strength\CurrencyStrengthCalculationProfile.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthHistoryTime.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankDatabaseProfile.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankPeriodUtil.mqh>

/**
 * 全通貨順位履歴に表示する集計期間。
 */
enum CurrencyStrengthAllRankPeriod {
    /** 長中期平均順位を表示する。 */
    CURRENCY_STRENGTH_ALL_RANK_PERIOD_LONG_MEDIUM = 0,

    /** 中短期平均順位を表示する。 */
    CURRENCY_STRENGTH_ALL_RANK_PERIOD_MEDIUM_SHORT = 1
};

/**
 * インスタンスごとの設定・計測先と、表示と検索に共通する通貨・時刻変換。
 */
class CurrencyStrengthAllRankContext {
public:
    /** 表示する順位の集計期間。 */
    CurrencyStrengthAllRankPeriod periodMode;

    /** 履歴の表示日数。 */
    int displayDays;

    /** 通常のDB再確認間隔。 */
    int intervalSeconds;

    /** 参照するDBの種別。 */
    CurrencyStrengthRankDatabaseProfile profile;

    /** 順位計算の重み付け方式。 */
    CurrencyStrengthVoteWeightMode weightMode;

    /** ストラテジーテスターで実行中の場合true。 */
    bool tester;

    /** インスタンスのログ出力先。 */
    Logger logger;

    /** 履歴・バッファ・描画の処理時間。 */
    CurrencyStrengthAllRankTiming timing;

    /**
     * 固定順序に対応する通貨コードを取得する。
     *
     * @param fromCurrencyIndex 通貨番号。
     * @return 通貨コード。範囲外の場合は空文字。
     */
    string getCurrencyName(const int fromCurrencyIndex) {
        switch (fromCurrencyIndex) {
            case 0:
                return ConstantCurrency::USD;
            case 1:
                return ConstantCurrency::JPY;
            case 2:
                return ConstantCurrency::EUR;
            case 3:
                return ConstantCurrency::GBP;
            case 4:
                return ConstantCurrency::AUD;
            case 5:
                return ConstantCurrency::NZD;
            case 6:
                return ConstantCurrency::CAD;
            case 7:
                return ConstantCurrency::CHF;
        }

        return "";
    }

    /**
     * 選択中の順位期間を英語表示名へ変換する。
     *
     * @return Long-MediumまたはMedium-Short。
     */
    string getRankPeriodLabel() {
        return CurrencyStrengthRankPeriodUtil::label(periodMode == CURRENCY_STRENGTH_ALL_RANK_PERIOD_MEDIUM_SHORT);
    }

    /**
     * 選択中の順位期間をパネル表示名へ変換する。
     *
     * @return 長中期または中短期。
     */
    string getRankPeriodDisplayLabel() {
        return CurrencyStrengthRankPeriodUtil::displayLabel(periodMode == CURRENCY_STRENGTH_ALL_RANK_PERIOD_MEDIUM_SHORT);
    }

    /**
     * 現在時刻を超えないDB検索上限M5時刻を取得する。
     *
     * @param fromCurrentBarTime 現在チャートバーの開始時刻。
     * @return DB検索上限となるM5バー開始時刻。
     */
    datetime getTargetM5BarTime(const datetime fromCurrentBarTime) {
        return CurrencyStrengthHistoryTime::target(fromCurrentBarTime);
    }

    /**
     * 表示開始M5時刻を取得する。
     *
     * @param fromTargetM5BarTime 表示終端となるM5バー時刻。
     * @return 表示開始M5時刻。
     */
    datetime getDisplayStartM5BarTime(
        const datetime fromTargetM5BarTime
    ) {
        return CurrencyStrengthHistoryTime::displayStart(fromTargetM5BarTime, displayDays);
    }

    /**
     * 日時をM5バー開始時刻へ切り下げる。
     *
     * @param fromTime 切り下げ対象時刻。
     * @return M5バー開始時刻。
     */
    datetime floorToM5(const datetime fromTime) {
        return CurrencyStrengthHistoryTime::floorToM5(fromTime);
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_ALL_RANK_CONTEXT_MQH

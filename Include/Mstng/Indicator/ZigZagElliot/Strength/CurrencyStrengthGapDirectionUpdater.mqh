//+------------------------------------------------------------------+
//|                          CurrencyStrengthGapDirectionUpdater.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_CURRENCY_STRENGTH_GAP_DIRECTION_UPDATER_MQH
#define MSTNG_ZZE_CURRENCY_STRENGTH_GAP_DIRECTION_UPDATER_MQH

#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthGapRequirements.mqh>
#include <Mstng\Strength\CurrencyStrengthExecutionInfo.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankGapDirectionProvider.mqh>

/**
 * 判定・メールで必要な期間の順位差の増減方向を取得する。
 * 現在順位の取得結果と対象M5時刻を保ち、取得先の生成・解放は呼び出し側に任せる。
 */
class CurrencyStrengthGapDirectionUpdater {
public:
    /**
     * 現在の分析順位を変更せず、必要な場合だけ過去M5から増減方向を付加する。
     */
    static void apply(CurrencyStrengthExecutionInfo &fromInfo, const CurrencyStrengthGapRequirements &fromRequirements,
            CurrencyStrengthRankGapDirectionProvider *fromProvider) {
        fromInfo.longMediumGapDirectionFilterEnabled = fromRequirements.longMediumEnabled;
        fromInfo.mediumShortGapDirectionFilterEnabled = fromRequirements.mediumShortEnabled;
        fromInfo.gapDirectionMailEnabled = fromRequirements.mailEnabled;

        if (!fromRequirements.needsHistory()) {
            return;
        }

        loadDirections(fromInfo, fromProvider, fromRequirements.needsMediumShortHistory());
    }

    /**
     * 判定用とMonitor表示用で順位差の取得と結果反映を共通化する。
     */
    static void loadDirections(CurrencyStrengthExecutionInfo &fromInfo,
            CurrencyStrengthRankGapDirectionProvider *fromProvider, const bool fromMediumShortRequired) {
        CurrencyStrengthRankGapDirectionInfo result;
        CurrencyStrengthRankGapDirectionInfo mediumShortResult;
        prepareGapDirection(result, true, fromInfo.targetM5BarTime);
        prepareGapDirection(mediumShortResult, fromMediumShortRequired, fromInfo.targetM5BarTime);

        if (fromProvider != NULL) {
            if (fromMediumShortRequired) {
                fromProvider.load(fromInfo, result, mediumShortResult);
            } else {
                fromProvider.load(fromInfo, result);
            }
        }

        fromInfo.longMediumGapDirection = result;
        fromInfo.mediumShortGapDirection = mediumShortResult;
    }

private:
    /**
     * 取得先が未準備でも必要な期間は対象M5時刻で待機させる。
     */
    static void prepareGapDirection(CurrencyStrengthRankGapDirectionInfo &fromResult, const bool fromRequired,
            const datetime fromTargetM5BarTime) {
        fromResult.reset();
        if (fromRequired) {
            fromResult.enabled = true;
            fromResult.waiting = true;
            fromResult.targetM5BarTime = fromTargetM5BarTime;
        }
    }
};

#endif // MSTNG_ZZE_CURRENCY_STRENGTH_GAP_DIRECTION_UPDATER_MQH

//+------------------------------------------------------------------+
//|                   CurrencyStrengthEntryGapDirectionEvaluator.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_ENTRY_GAP_DIRECTION_EVALUATOR_MQH
#define MSTNG_CURRENCY_STRENGTH_ENTRY_GAP_DIRECTION_EVALUATOR_MQH

#include <Mstng\Strength\Entry\CurrencyStrengthEntryCandidate.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthAllRankPoint.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthGapChangeSearch.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthHistoryTime.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankDeltaEvaluator.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankGapDirectionInfo.mqh>

/**
 * 現在候補と共通の全通貨M5履歴から、選択集計期間の順位差の直近増減方向を復元する。
 * 対象ペアの選択期間の順位だけを参照し、現在・未来のDB順位を使用しない。
 */
class CurrencyStrengthEntryGapDirectionEvaluator {
public:
    /**
     * 現在から古いM5へ遡り、最初の増減または履歴の途切れで方向を決定する。
     * 直前M5の欠損は取得待ち、それ以前の欠損や30日間の横ばいは方向不明とする。
     *
     * @param fromPoints 時刻昇順の全通貨順位履歴。
     * @param fromTargetM5BarTime 現在候補のM5足開始時刻。
     * @param fromCandidate 現在の両集計期間の順位を持つ候補。
     * @param fromResult 判定結果の格納先。
     * @param fromLongMedium 長中期を評価する場合true、中短期の場合false。
     */
    static void evaluate(const CurrencyStrengthAllRankPoint &fromPoints[],
            const datetime fromTargetM5BarTime, const CurrencyStrengthEntryCandidate &fromCandidate,
            CurrencyStrengthRankGapDirectionInfo &fromResult, const bool fromLongMedium = true) {
        fromResult.reset();
        fromResult.enabled = true;
        fromResult.waiting = true;
        fromResult.targetM5BarTime = fromTargetM5BarTime;
        int baseRank = fromCandidate.baseLongMediumRank;
        int quoteRank = fromCandidate.quoteLongMediumRank;
        if (!fromLongMedium) {
            baseRank = fromCandidate.baseMediumShortRank;
            quoteRank = fromCandidate.quoteMediumShortRank;
        }

        if (fromTargetM5BarTime <= M5_BAR_SECONDS || !CurrencyStrengthHistoryTime::isM5Start(fromTargetM5BarTime)
                || StringLen(fromCandidate.symbolName) != 6
                || !CurrencyStrengthRankDeltaEvaluator::validRanks(baseRank, quoteRank)) {
            return;
        }

        string baseCurrency = StringSubstr(fromCandidate.symbolName, 0, 3);
        string quoteCurrency = StringSubstr(fromCandidate.symbolName, 3, 3);
        if (baseCurrency == quoteCurrency) {
            return;
        }

        fromResult.currentAvailable = true;
        fromResult.currentGap = CurrencyStrengthRankDeltaEvaluator::calculateGap(baseRank, quoteRank);

        CurrencyStrengthGapChangeSearch::resolve(fromPoints, 0, fromLongMedium,
            baseCurrency, quoteCurrency, false, fromResult);
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_ENTRY_GAP_DIRECTION_EVALUATOR_MQH

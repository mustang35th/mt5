//+------------------------------------------------------------------+
//|                            ZigZagElliotH1StudyConditionRules.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_H1STUDY_CONDITION_RULES_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_H1STUDY_CONDITION_RULES_MQH

#include <Mstng\Analysis\ZigZagElliotH1StudyOutcomeCalculator.mqh>
#include <Mstng\Analysis\ZigZagElliotH1StudyReportAxis.mqh>

/** 累積条件ルールのバージョン。 */
const string conditionRuleVersion =
    "CUMULATIVE_ALIGNMENT_RULES_V1";

/** ルール固有Episode判定のバージョン。 */
const string conditionEpisodeRuleVersion =
    "RULE_SPECIFIC_SIDE_EPISODE_V1";

/** 必須時間足完全性ポリシー。 */
const string conditionRequiredTimeFramesPolicy =
    "W1_D1_H4_H1_COMPLETE";

/** 研究用エントリー価格モデル。 */
const string conditionEntryPriceModel = "NEXT_H1_OPEN_V1";

/** H1価格評価モデル。 */
const string conditionOutcomePriceModel = "H1_BID_OHLC_V1";

/** Spread控除モデル。 */
const string conditionSpreadModel = "ENTRY_SPREAD_ONCE_V1";

/** 将来成績計算ロジックバージョン。 */
const string conditionEvaluationVersion = "H1_FIXED_HORIZONS_V1";

/** 損益を同値とみなす許容誤差pips。 */
const double conditionProfitZeroEpsilonPips = 0.00000001;

/** 累積条件ルール数。 */
const int conditionRuleCount = 6;

/** Outcome生成と累積条件の全方向一致に共通のルール位置。 */
const int studyFullAlignmentRule = 5;

/** 連続確認本数の種類数。 */
const int conditionConfirmationCount = 3;

/** 1分類の集計行数。 */
const int conditionRowsPerDimension = conditionRuleCount * conditionConfirmationCount
    * studyHorizonCount * studySideScopeCount;

/**
 * 配列位置に対応する条件名を取得する。
 *
 * @param fromRuleIndex 条件配列位置。
 * @return 条件名。範囲外の場合は空文字。
 */
string getConditionRuleName(const int fromRuleIndex) {
    if (fromRuleIndex == 0) {
        return "H1_DIRECTION";
    }

    if (fromRuleIndex == 1) {
        return "H4_H1_DIRECTION";
    }

    if (fromRuleIndex == 2) {
        return "D1_H4_H1_DIRECTION";
    }

    if (fromRuleIndex == 3) {
        return "W1_D1_H4_H1_DIRECTION";
    }

    if (fromRuleIndex == 4) {
        return "W1_D1_H4_H1_DIRECTION_H1_EMA200";
    }

    if (fromRuleIndex == studyFullAlignmentRule) {
        return "FULL_ALIGNMENT";
    }

    return "";
}

/**
 * 配列位置に対応する条件式を取得する。
 *
 * @param fromRuleIndex 条件配列位置。
 * @return 条件式。範囲外の場合は空文字。
 */
string getConditionExpression(const int fromRuleIndex) {
    if (fromRuleIndex == 0) {
        return "H1";
    }

    if (fromRuleIndex == 1) {
        return "H4=H1";
    }

    if (fromRuleIndex == 2) {
        return "D1=H4=H1";
    }

    if (fromRuleIndex == 3) {
        return "W1=D1=H4=H1";
    }

    if (fromRuleIndex == 4) {
        return "W1=D1=H4=H1=H1_EMA200";
    }

    if (fromRuleIndex == studyFullAlignmentRule) {
        return "W1=D1=H4=H1=H4_EMA200=H1_EMA200";
    }

    return "";
}

/**
 * 集計軸から行配列位置を取得する。
 *
 * @param fromRuleIndex 条件配列位置。
 * @param fromConfirmationIndex 確認本数配列位置。
 * @param fromHorizonIndex 評価期間配列位置。
 * @param fromSideScopeIndex 方向配列位置。
 * @return 集計行配列位置。
 */
int getConditionRowIndex(
    const int fromRuleIndex,
    const int fromConfirmationIndex,
    const int fromHorizonIndex,
    const int fromSideScopeIndex
) {
    int index = fromRuleIndex * conditionConfirmationCount;
    index += fromConfirmationIndex;
    index *= studyHorizonCount;
    index += fromHorizonIndex;
    index *= studySideScopeCount;
    index += fromSideScopeIndex;

    return index;
}

/**
 * 正の有限値か判定する。
 *
 * @param fromValue 判定値。
 * @return 正の有限値の場合true。
 */
bool isPositiveConditionNumber(const double fromValue) {
    return MathIsValidNumber(fromValue)
        && fromValue != EMPTY_VALUE
        && fromValue > 0.0;
}

/**
 * 0以上の有限値か判定する。
 *
 * @param fromValue 判定値。
 * @return 0以上の有限値の場合true。
 */
bool isNonNegativeConditionNumber(const double fromValue) {
    return MathIsValidNumber(fromValue)
        && fromValue != EMPTY_VALUE
        && fromValue >= 0.0;
}

/**
 * 全required時間足が取得済みか判定する。
 *
 * @param fromRow Observation行。
 * @return W1、D1、H4、H1がすべて利用可能な場合true。
 */
bool isConditionRequiredTimeFramesComplete(
    const ZigZagElliotH1StudyObservationRow &fromRow
) {
    return fromRow.isRequiredTimeFramesComplete == 1
        && fromRow.isW1Available == 1
        && fromRow.isD1Available == 1
        && fromRow.isH4Available == 1
        && fromRow.isH1Available == 1;
}

/**
 * EMA200のBUY・SELLフラグが指定方向へ厳密一致するか判定する。
 *
 * (0,0)は方向なしとしてSELLへ分類しない。
 *
 * @param fromSide BUYまたはSELL。
 * @param fromIsBuy EMA200 BUYフラグ。
 * @param fromIsSell EMA200 SELLフラグ。
 * @return 指定方向へone-hot一致する場合true。
 */
bool isConditionEmaAligned(
    const string fromSide,
    const int fromIsBuy,
    const int fromIsSell
) {
    if (fromSide == "BUY") {
        return fromIsBuy == 1 && fromIsSell == 0;
    }

    if (fromSide == "SELL") {
        return fromIsBuy == 0 && fromIsSell == 1;
    }

    return false;
}

/**
 * 指定した累積条件に一致する方向を取得する。
 *
 * @param fromRow Observation行。
 * @param fromRuleIndex 条件配列位置。
 * @return BUY、SELLまたは不一致時の空文字。
 */
string classifyConditionSide(
    const ZigZagElliotH1StudyObservationRow &fromRow,
    const int fromRuleIndex
) {
    if (fromRuleIndex == studyFullAlignmentRule) {
        return ZigZagElliotH1StudyOutcomeCalculator::classifyFullAlignmentSide(fromRow);
    }

    if (!isConditionRequiredTimeFramesComplete(fromRow)) {
        return "";
    }

    string side = "";

    if (fromRow.h1IsBuy == 1) {
        side = "BUY";
    } else if (fromRow.h1IsBuy == 0) {
        side = "SELL";
    } else {
        return "";
    }

    int sideValue = 0;

    if (side == "BUY") {
        sideValue = 1;
    }

    if (fromRuleIndex >= 1 && fromRow.h4IsBuy != sideValue) {
        return "";
    }

    if (fromRuleIndex >= 2 && fromRow.d1IsBuy != sideValue) {
        return "";
    }

    if (fromRuleIndex >= 3 && fromRow.w1IsBuy != sideValue) {
        return "";
    }

    if (fromRuleIndex >= 4
            && !isConditionEmaAligned(
                side,
                fromRow.h1IsEma200Buy,
                fromRow.h1IsEma200Sell
            )) {
        return "";
    }

    return side;
}

/**
 * 開始行と同方向で、市場のH1足が連続する区間の末尾を返す。
 * @param fromSide 開始行の方向。判定できない場合は空文字。
 * @return 区間の最終行。方向がない場合は開始行のみを消費する。
 */
int findStudyEpisodeEnd(const ZigZagElliotH1StudyObservationRow &fromRows[], const int fromStart,
        const int fromRuleIndex, string &fromSide) {
    int count = ArraySize(fromRows);
    fromSide = "";
    if (fromStart < 0 || fromStart >= count || fromRuleIndex < 0
            || fromRuleIndex >= conditionRuleCount) {
        return fromStart;
    }

    fromSide = classifyConditionSide(fromRows[fromStart], fromRuleIndex);
    if (fromSide == "") {
        return fromStart;
    }

    int endIndex = fromStart;
    while (endIndex + 1 < count) {
        int nextIndex = endIndex + 1;
        if (classifyConditionSide(fromRows[nextIndex], fromRuleIndex) != fromSide
                || !ZigZagElliotH1StudyOutcomeCalculator::isConsecutiveMarketH1(
                    fromRows[endIndex].anchorBarTime, fromRows[nextIndex].anchorBarTime)) {
            break;
        }

        endIndex = nextIndex;
    }

    return endIndex;
}

/**
 * Episode直前のObservationにデータGapがあるか判定する。
 *
 * @param fromRows 同一Streamの時系列昇順行。
 * @param fromEpisodeStartIndex Episode開始位置。
 * @return 非連続またはrequired時間足欠損の場合true。
 */
bool hasConditionDataGapBefore(
    const ZigZagElliotH1StudyObservationRow &fromRows[],
    const int fromEpisodeStartIndex
) {
    if (fromEpisodeStartIndex <= 0) {
        return false;
    }

    ZigZagElliotH1StudyObservationRow previousRow =
        fromRows[fromEpisodeStartIndex - 1];
    ZigZagElliotH1StudyObservationRow startRow =
        fromRows[fromEpisodeStartIndex];

    return !ZigZagElliotH1StudyOutcomeCalculator::isConsecutiveMarketH1(
            previousRow.anchorBarTime,
            startRow.anchorBarTime
        ) || previousRow.isRequiredTimeFramesComplete != 1;
}

/**
 * 研究用Entry行が計算可能な観測値を持つか判定する。
 *
 * @param fromRow Entry行。
 * @return Entry価格、Spread、pip size、ATRが利用可能な場合true。
 */
bool isConditionEntryRowReady(
    const ZigZagElliotH1StudyObservationRow &fromRow
) {
    return fromRow.isH1Available == 1
        && isPositiveConditionNumber(fromRow.currentOpen)
        && fromRow.isSpreadAvailable == 1
        && isNonNegativeConditionNumber(fromRow.spreadPips)
        && isPositiveConditionNumber(fromRow.pipSize)
        && fromRow.pipSizeSource != ""
        && fromRow.isAtr14Available == 1
        && isPositiveConditionNumber(fromRow.atr14Pips);
}

/**
 * 確認位置から次H1始値Entryの研究対象可否を判定する。
 *
 * @param fromRows 同一Streamの時系列昇順行。
 * @param fromEpisodeStartIndex Episode開始位置。
 * @param fromConfirmationIndex 確認Observation位置。
 * @param fromEntryIndex Entry行位置。利用不能時は-1。
 * @return Step 5と同じ研究対象条件を満たす場合true。
 */
bool findConditionEligibleEntryIndex(
    const ZigZagElliotH1StudyObservationRow &fromRows[],
    const int fromEpisodeStartIndex,
    const int fromConfirmationIndex,
    int &fromEntryIndex
) {
    fromEntryIndex = -1;

    if (fromEpisodeStartIndex == 0
            || hasConditionDataGapBefore(
                fromRows,
                fromEpisodeStartIndex
            )) {
        return false;
    }

    int nextIndex = fromConfirmationIndex + 1;
    int rowCount = ArraySize(fromRows);

    if (nextIndex >= rowCount) {
        return false;
    }

    ZigZagElliotH1StudyObservationRow confirmationRow =
        fromRows[fromConfirmationIndex];
    ZigZagElliotH1StudyObservationRow entryRow = fromRows[nextIndex];

    if (!ZigZagElliotH1StudyOutcomeCalculator::isConsecutiveMarketH1(
            confirmationRow.anchorBarTime,
            entryRow.anchorBarTime
        ) || !isConditionEntryRowReady(entryRow)) {
        return false;
    }

    fromEntryIndex = nextIndex;

    return true;
}

#endif // MSTNG_ZIG_ZAG_ELLIOT_H1STUDY_CONDITION_RULES_MQH

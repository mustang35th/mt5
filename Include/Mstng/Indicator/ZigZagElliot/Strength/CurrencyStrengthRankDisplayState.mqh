//+------------------------------------------------------------------+
//|                             CurrencyStrengthRankDisplayState.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_CURRENCY_STRENGTH_RANK_DISPLAY_STATE_MQH
#define MSTNG_ZIGZAG_CURRENCY_STRENGTH_RANK_DISPLAY_STATE_MQH

#include <Mstng\Strength\CurrencyStrengthExecutionInfo.mqh>

/**
 * 順位パネルの差分判定に使う前回値。順位配列は保持せず、表示に関わる項目だけを記録する。
 */
struct CurrencyStrengthRankDisplaySnapshot {
    /** 前回表示した実行ID。 */
    long lastRunId;

    /** 前回表示した対象M5バー時刻。 */
    datetime lastTargetM5BarTime;

    /** 前回表示したM5バー時刻。 */
    datetime lastM5BarTime;

    /** 前回表示した更新時刻。 */
    datetime lastUpdatedAt;

    /** 前回表示したデータソース。 */
    string lastSourceMode;

    /** 前回表示した基軸通貨の長中期順位。 */
    int baseLongMediumRank;

    /** 前回表示した基軸通貨の中短期順位。 */
    int baseMediumShortRank;

    /** 前回表示した決済通貨の長中期順位。 */
    int quoteLongMediumRank;

    /** 前回表示した決済通貨の中短期順位。 */
    int quoteMediumShortRank;

    /** 前回表示した長中期増減状態。 */
    CurrencyStrengthRankGapDirectionInfo lastGapDirection;

    /** 前回表示した中短期増減状態。 */
    CurrencyStrengthRankGapDirectionInfo lastMediumShortGapDirection;

    /**
     * 取得した順位の再描画が必要か判定する。
     */
    bool hasChanged(const CurrencyStrengthExecutionInfo &fromInfo) const {
        return this.isGapDirectionChanged(fromInfo)
            || fromInfo.pairRankInfo.runId != this.lastRunId
            || fromInfo.targetM5BarTime != this.lastTargetM5BarTime
            || fromInfo.pairRankInfo.m5BarTime != this.lastM5BarTime
            || fromInfo.pairRankInfo.updatedAt != this.lastUpdatedAt
            || fromInfo.sourceMode != this.lastSourceMode
            || fromInfo.pairRankInfo.baseLongMediumTermAverageRank != this.baseLongMediumRank
            || fromInfo.pairRankInfo.baseMediumShortTermAverageRank != this.baseMediumShortRank
            || fromInfo.pairRankInfo.quoteLongMediumTermAverageRank != this.quoteLongMediumRank
            || fromInfo.pairRankInfo.quoteMediumShortTermAverageRank != this.quoteMediumShortRank;
    }

    /**
     * 表示に反映できた順位と増減状態を記録する。
     */
    void accept(const CurrencyStrengthExecutionInfo &fromInfo) {
        this.lastRunId = fromInfo.pairRankInfo.runId;
        this.lastTargetM5BarTime = fromInfo.targetM5BarTime;
        this.lastM5BarTime = fromInfo.pairRankInfo.m5BarTime;
        this.lastUpdatedAt = fromInfo.pairRankInfo.updatedAt;
        this.lastSourceMode = fromInfo.sourceMode;
        this.baseLongMediumRank =
            fromInfo.pairRankInfo.baseLongMediumTermAverageRank;
        this.baseMediumShortRank =
            fromInfo.pairRankInfo.baseMediumShortTermAverageRank;
        this.quoteLongMediumRank =
            fromInfo.pairRankInfo.quoteLongMediumTermAverageRank;
        this.quoteMediumShortRank =
            fromInfo.pairRankInfo.quoteMediumShortTermAverageRank;
        this.lastGapDirection = fromInfo.longMediumGapDirection;
        this.lastMediumShortGapDirection = fromInfo.mediumShortGapDirection;
    }

private:
    /**
     * 順位自体が同じでも、過去データの到着による増減状態の変化を検知する。
     */
    bool isGapDirectionChanged(const CurrencyStrengthExecutionInfo &fromInfo) const {
        return (fromInfo.longMediumGapDirectionFilterEnabled && this.isGapDirectionInfoChanged(
                fromInfo.longMediumGapDirection, this.lastGapDirection))
            || (fromInfo.mediumShortGapDirectionFilterEnabled && this.isGapDirectionInfoChanged(
                fromInfo.mediumShortGapDirection, this.lastMediumShortGapDirection));
    }

    /**
     * 1期間の増減状態が前回表示時から変化したか判定する。
     *
     * @param fromCurrent 今回の増減状態。
     * @param fromPrevious 前回表示した増減状態。
     * @return 表示に使用する項目が変化した場合true。
     */
    bool isGapDirectionInfoChanged(const CurrencyStrengthRankGapDirectionInfo &fromCurrent,
            const CurrencyStrengthRankGapDirectionInfo &fromPrevious) const {
        return fromCurrent.enabled != fromPrevious.enabled
            || fromCurrent.waiting != fromPrevious.waiting
            || fromCurrent.currentAvailable != fromPrevious.currentAvailable
            || fromCurrent.hasPrevious != fromPrevious.hasPrevious
            || fromCurrent.direction != fromPrevious.direction
            || fromCurrent.currentGap != fromPrevious.currentGap
            || fromCurrent.previousGap != fromPrevious.previousGap
            || fromCurrent.lastChangeAvailable != fromPrevious.lastChangeAvailable
            || fromCurrent.lastChangeBeforeGap != fromPrevious.lastChangeBeforeGap
            || fromCurrent.lastChangeAfterGap != fromPrevious.lastChangeAfterGap
            || fromCurrent.targetM5BarTime != fromPrevious.targetM5BarTime
            || fromCurrent.directionChangedAt != fromPrevious.directionChangedAt;
    }
};

/**
 * 通貨強弱順位パネルの変更検知に必要な前回表示値を保持する。
 */
class CurrencyStrengthRankDisplayState {
public:
    /**
     * 未照会または順位未取得の表示状態へ戻す。
     */
    void reset(ENUM_CURRENCY_STRENGTH_EXECUTION_STATUS fromStatus = CURRENCY_STRENGTH_EXECUTION_STATUS_NOT_QUERIED) {
        ZeroMemory(this.snapshot);
        this.rankAvailable = false;
        this.lastDisplayStatus = fromStatus;
        this.redrawRequired = false;
    }

    /**
     * 部分更新の失敗や個別削除の後は、前回と同じ値でも描画をやり直す。
     */
    void invalidate() {
        this.redrawRequired = true;
    }

    /**
     * 直前の順位を保持したままエラー表示を記録する。
     */
    void markError() {
        this.lastDisplayStatus = CURRENCY_STRENGTH_EXECUTION_STATUS_ERROR;
        this.redrawRequired = false;
    }

    /**
     * エラーを表示済みか判定する。
     */
    bool isErrorDisplayed() const {
        return !this.redrawRequired && this.lastDisplayStatus == CURRENCY_STRENGTH_EXECUTION_STATUS_ERROR;
    }

    /**
     * 同じ未取得状態を表示済みか判定する。
     */
    bool isUnavailableDisplayed(ENUM_CURRENCY_STRENGTH_EXECUTION_STATUS fromStatus) const {
        return !this.redrawRequired && !this.rankAvailable && this.lastDisplayStatus == fromStatus;
    }

    /**
     * 状態の復帰時、または表示対象の値が変化したときに再描画する。
     */
    bool hasChanged(const CurrencyStrengthExecutionInfo &fromInfo) const {
        return this.redrawRequired || !this.rankAvailable
            || this.lastDisplayStatus != CURRENCY_STRENGTH_EXECUTION_STATUS_FOUND
            || this.snapshot.hasChanged(fromInfo);
    }

    /**
     * 描画に失敗したときは呼び出さず、次回の再試行に備えて前回値を維持する。
     */
    void accept(const CurrencyStrengthExecutionInfo &fromInfo) {
        this.snapshot.accept(fromInfo);
        this.rankAvailable = true;
        this.lastDisplayStatus = CURRENCY_STRENGTH_EXECUTION_STATUS_FOUND;
        this.redrawRequired = false;
    }

private:
    /** 最後に表示できた順位と増減方向。 */
    CurrencyStrengthRankDisplaySnapshot snapshot;

    /** 有効な順位を表示済みの場合true。 */
    bool rankAvailable;

    /** 前回値では描画を省略できない場合true。 */
    bool redrawRequired;

    /** 前回表示した実行状態。 */
    ENUM_CURRENCY_STRENGTH_EXECUTION_STATUS lastDisplayStatus;
};

#endif // MSTNG_ZIGZAG_CURRENCY_STRENGTH_RANK_DISPLAY_STATE_MQH

//+------------------------------------------------------------------+
//|                                   ElliotPanelBackgroundCheck.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PANEL_BACKGROUND_CHECK_MQH
#define MSTNG_ELLIOT_PANEL_BACKGROUND_CHECK_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Draw\Panel\ElliotPanelData.mqh>
#include <Mstng\Draw\Panel\ElliotPanelObjectName.mqh>
#include <Mstng\Draw\Panel\ElliotPanelStatistics.mqh>

/**
 * 波動パネルの背景を確認し、旧表示を維持したまま新しい世代を作る必要があるかを判定する。
 */
class ElliotPanelBackgroundCheck {
public:
    /**
     * 全行照合から開始する。
     */
    void initialize() {
        this.distributed = false;
        this.auditRow = 0;
        this.invalidate();
    }

    /**
     * 通常版で同じ配置を再描画する場合だけ巡回を許可する。
     */
    void setDistributed(const bool fromEnabled) {
        this.distributed = fromEnabled;
        this.invalidate();
    }

    /**
     * 表示モード・配置の切替後は固定背景と行の全件確認から再開する。
     */
    void invalidate() {
        this.auditRows = "";
        this.fixedTick = 0;
        this.rowTick = 0;
        this.statisticsTick = 0;
        this.checkHeader = false;
    }

    /**
     * 安定した通常表示では枠と見出しを交互に、行と統計表は従来の順で巡回する。
     */
    bool needsReplacement(const long fromChartId, const string fromPrefix, const ElliotPanelData &fromData,
            const int fromRowCount, const bool fromShowTable, const bool fromFront, const bool fromStable,
            const bool fromExpanded, ElliotPanelStatistics &fromStatistics) {
        if (fromFront || !fromShowTable) {
            this.invalidate();

            return fromFront || DrawSyncTiming::findObject(fromChartId, fromPrefix + "Background") < 0;
        }

        string rows = fromPrefix;
        if (fromExpanded) {
            rows += "/statistics";
        }

        for (int i = 0; i < fromRowCount; i++) {
            rows += "/" + IntegerToString(fromData.frames[i].timeFrame);
        }

        bool distribute = this.distributed && fromStable && rows == this.auditRows;
        ulong now = GetTickCount64();
        if (!distribute || this.due(now, this.fixedTick, 500)) {
            this.fixedTick = now;
            if (this.fixedBackgroundMissing(fromChartId, fromPrefix, distribute)) {
                this.invalidate();

                return true;
            }

            this.checkHeader = distribute && !this.checkHeader;
        }

        this.auditRows = rows;
        if (!distribute || this.due(now, this.rowTick, 1000)) {
            this.rowTick = now;
            if (this.rowBackgroundMissing(fromChartId, fromPrefix, fromData, fromRowCount, distribute)) {
                this.invalidate();

                return true;
            }
        }

        if (fromExpanded && (!distribute || this.due(now, this.statisticsTick, 2000))) {
            this.statisticsTick = now;
            if (fromStatistics.backgroundsMissing(fromChartId, fromPrefix, distribute)) {
                this.invalidate();

                return true;
            }
        }

        return false;
    }

private:
    /** 巡回を許可する場合true。 */
    bool distributed;

    /** 安定した次回描画で枠の代わりに見出しを確認する場合true。 */
    bool checkHeader;

    /** 次回照合する時間足行。 */
    int auditRow;

    /** 前回照合した時間足の並び。 */
    string auditRows;

    /** 背景と見出しの最終確認時刻。 */
    ulong fixedTick;

    /** 行の最終確認時刻。 */
    ulong rowTick;

    /** 統計表の最終確認時刻。 */
    ulong statisticsTick;

    /**
     * 描画が集中する間だけ照合を抑え、時刻が戻ったら直ちに確認する。
     */
    bool due(const ulong fromNow, const ulong fromLast, const ulong fromInterval) {
        return fromNow < fromLast || fromNow - fromLast >= fromInterval;
    }

    /**
     * 表示が安定したら背景と見出しを交互に照合する。
     */
    bool fixedBackgroundMissing(const long fromChartId, const string fromPrefix, const bool fromDistributed) {
        bool missing = (!fromDistributed || !this.checkHeader)
            && DrawSyncTiming::findObject(fromChartId, fromPrefix + "Background") < 0;
        if (!missing && (!fromDistributed || this.checkHeader)) {
            missing = DrawSyncTiming::findObject(fromChartId, fromPrefix + "HeaderBackground") < 0;
        }

        return missing;
    }

    /**
     * 同じ並びなら2行ずつ巡回し、配置変更・再作成時には全行を確認する。
     */
    bool rowBackgroundMissing(const long fromChartId, const string fromPrefix,
            const ElliotPanelData &fromData, const int fromRowCount, const bool fromDistributed) {
        int limit = fromRowCount;
        if (fromDistributed) {
            limit = MathMin(2, fromRowCount);
        } else {
            this.auditRow = 0;
        }

        for (int i = 0; i < limit; i++) {
            if (this.auditRow >= fromRowCount) {
                this.auditRow = 0;
            }

            string name = ElliotPanelObjectName::rowPrefix(fromPrefix,
                fromData.frames[this.auditRow].timeFrame) + "Background";
            this.auditRow++;
            if (DrawSyncTiming::findObject(fromChartId, name) < 0) {
                return true;
            }
        }

        return false;
    }
};

#endif // MSTNG_ELLIOT_PANEL_BACKGROUND_CHECK_MQH

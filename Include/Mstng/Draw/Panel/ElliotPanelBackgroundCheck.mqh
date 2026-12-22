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
        this.auditRows = "";
    }

    /**
     * 通常版で同じ配置を再描画する場合だけ巡回を許可する。
     */
    void setDistributed(const bool fromEnabled) {
        this.distributed = fromEnabled;
    }

    /**
     * 枠と見出しは毎回、行と統計表は配置と前回の成否に応じて確認する。
     */
    bool needsReplacement(const long fromChartId, const string fromPrefix, const ElliotPanelData &fromData,
            const int fromRowCount, const bool fromShowTable, const bool fromFront, const bool fromStable,
            const bool fromExpanded, ElliotPanelStatistics &fromStatistics) {
        bool replace = fromFront || DrawSyncTiming::findObject(fromChartId, fromPrefix + "Background") < 0;
        if (replace || !fromShowTable) {
            this.auditRows = "";

            return replace;
        }

        replace = DrawSyncTiming::findObject(fromChartId, fromPrefix + "HeaderBackground") < 0;
        string rows = "";
        for (int i = 0; i < fromRowCount; i++) {
            rows += "/" + IntegerToString(fromData.frames[i].timeFrame);
        }

        bool distribute = this.distributed && fromStable && rows == this.auditRows;
        this.auditRows = rows;
        if (replace || this.rowBackgroundMissing(fromChartId, fromPrefix, fromData, fromRowCount, distribute)) {
            return true;
        }

        return fromExpanded && fromStatistics.backgroundsMissing(fromChartId, fromPrefix, distribute);
    }

private:
    /** 巡回を許可する場合true。 */
    bool distributed;

    /** 次回照合する時間足行。 */
    int auditRow;

    /** 前回照合した時間足の並び。 */
    string auditRows;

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

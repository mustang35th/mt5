//+------------------------------------------------------------------+
//|                                   ElliotPanelBackgroundCheck.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PANEL_BACKGROUND_CHECK_MQH
#define MSTNG_ELLIOT_PANEL_BACKGROUND_CHECK_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Draw\Cache\DrawAuditBudget.mqh>
#include <Mstng\Draw\Cache\DrawObjectAuditSchedule.mqh>
#include <Mstng\Draw\Panel\ElliotPanelCheckSchedule.mqh>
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
        this.schedule.initialize();
    }

    /**
     * 通常版で同じ配置を再描画する場合だけ巡回を許可する。
     */
    void setDistributed(const bool fromEnabled) {
        this.schedule.setDistributed(fromEnabled);
    }

    /**
     * 表示モード・配置の切替後は固定背景と行の全件確認から再開する。
     */
    void invalidate() {
        this.schedule.invalidate();
    }

    /**
     * 安定した通常表示では枠と見出しを交互に、行と統計表は従来の順で巡回する。
     */
    bool needsReplacement(const long fromChartId, const string fromPrefix, const ElliotPanelData &fromData,
            const int fromRowCount, const bool fromShowTable, const bool fromFront, const bool fromStable,
            const bool fromExpanded, ElliotPanelStatistics &fromStatistics, const bool fromQuiet = false) {
        if (fromFront) {
            this.invalidate();

            return true;
        }

        bool quiet = fromQuiet && DrawObjectAuditSchedule::hasDeleteEvents();
        if (!fromShowTable) {
            bool periodic = this.schedule.begin(fromPrefix + "/message", fromStable, quiet);

            return this.schedule.fixedDue(periodic) && (!periodic || this.fixedBudget.allow(GetTickCount64()))
                && DrawAuditBudget::find(fromChartId, fromPrefix + "Background", periodic) < 0;
        }

        string rows = fromPrefix;
        if (fromExpanded) {
            rows += "/statistics";
        }

        for (int i = 0; i < fromRowCount; i++) {
            rows += "/" + IntegerToString(fromData.frames[i].timeFrame);
        }

        bool distribute = this.schedule.begin(rows, fromStable, quiet);
        if (this.schedule.fixedDue(distribute) && (!distribute || this.fixedBudget.allow(GetTickCount64()))) {
            if (this.fixedBackgroundMissing(fromChartId, fromPrefix, distribute)) {
                this.invalidate();

                return true;
            }

            this.schedule.advanceFixed(distribute);
        }

        int limit = this.schedule.rowLimit(fromRowCount, distribute);
        if (this.rowBackgroundMissing(fromChartId, fromPrefix, fromData, fromRowCount, limit, distribute)
                || (fromExpanded && this.schedule.statisticsDue(distribute)
                    && fromStatistics.backgroundsMissing(fromChartId, fromPrefix, distribute))) {
            this.invalidate();

            return true;
        }

        return false;
    }

private:
    /** 配置変更と巡回確認の進行状態。 */
    ElliotPanelCheckSchedule schedule;

    /** 固定背景の延期状態。 */
    DrawAuditBudget fixedBudget;

    /** 行背景の延期状態。枠の巡回とは独立させる。 */
    DrawAuditBudget rowBudget;

    /**
     * 表示が安定したら背景と見出しを交互に照合する。
     */
    bool fixedBackgroundMissing(const long fromChartId, const string fromPrefix, const bool fromDistributed) {
        bool missing = (!fromDistributed || !this.schedule.isHeader())
            && DrawAuditBudget::find(fromChartId, fromPrefix + "Background", fromDistributed) < 0;
        if (!missing && (!fromDistributed || this.schedule.isHeader())) {
            missing = DrawAuditBudget::find(fromChartId, fromPrefix + "HeaderBackground", fromDistributed) < 0;
        }

        return missing;
    }

    /**
     * 同じ並びなら2行ずつ巡回し、配置変更・再作成時には全行を確認する。
     */
    bool rowBackgroundMissing(const long fromChartId, const string fromPrefix,
            const ElliotPanelData &fromData, const int fromRowCount, const int fromLimit, const bool fromDistributed) {
        for (int i = 0; i < fromLimit; i++) {
            if (fromDistributed && !this.rowBudget.allow(GetTickCount64())) {
                break;
            }

            int index = this.schedule.nextRow(fromRowCount);
            string name = ElliotPanelObjectName::rowPrefix(fromPrefix,
                fromData.frames[index].timeFrame) + "Background";
            if (DrawAuditBudget::find(fromChartId, name, fromDistributed) < 0) {
                return true;
            }
        }

        return false;
    }
};

#endif // MSTNG_ELLIOT_PANEL_BACKGROUND_CHECK_MQH

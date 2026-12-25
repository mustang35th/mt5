//+------------------------------------------------------------------+
//|                              ElliotStatisticsBackgroundCheck.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_STATISTICS_BACKGROUND_CHECK_MQH
#define MSTNG_ELLIOT_STATISTICS_BACKGROUND_CHECK_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Draw\Cache\DrawAuditBudget.mqh>
#include <Mstng\Draw\Cache\DrawObjectAuditSchedule.mqh>
#include <Mstng\Draw\Panel\Table\ElliotStatisticsTableLayout.mqh>

/**
 * 統計表の背景を一括または列ごとに照合し、時間制限で中断した位置を保持する。
 */
class ElliotStatisticsBackgroundCheck {
public:
    /**
     * 親波の先頭列から確認を始める。
     */
    void initialize() {
        this.auditColumn = 0;
        this.auditStep = 0;
        this.invalidateHeaders();
    }

    /**
     * 表の再構成時は、巡回中の親波・副次波の先頭見出しを再確認する。
     */
    void invalidateHeaders() {
        this.headerVerified[0] = false;
        this.headerVerified[1] = false;
    }

    /**
     * セル背景の再作成で既存文字を覆わないよう、破損した表は次世代へまとめて復旧する。
     */
    bool backgroundsMissing(const long fromChartId, const string fromPrefix,
            const ElliotStatisticsTableLayout &fromColumns, const bool fromDistributed) {
        DrawSyncScope syncScope(syncStatistics);
        if (fromDistributed) {
            return this.checkNextColumn(fromChartId, fromPrefix, fromColumns);
        }

        this.auditStep = 0;
        this.invalidateHeaders();
        for (int i = 0; i < 2; i++) {
            string group = fromPrefix + fromColumns.groupName(i == 0);
            if (DrawSyncTiming::findObject(fromChartId, fromColumns.headerName(group, 0)) < 0) {
                continue;
            }

            int rowCount = fromColumns.rowCount(i == 0);
            for (int j = 0; j < statisticsColumns; j++) {
                if (!fromColumns.isColumnVisible(j)) {
                    continue;
                }

                string header = fromColumns.backgroundName(fromColumns.headerName(group, j));
                if (DrawSyncTiming::findObject(fromChartId, header) < 0) {
                    return true;
                }

                for (int k = 0; k < rowCount; k++) {
                    string cell = fromColumns.backgroundName(fromColumns.cellName(group, k, j));
                    if (DrawSyncTiming::findObject(fromChartId, cell) < 0) {
                        return true;
                    }
                }
            }
        }

        return false;
    }

private:
    /** 親波・副次波の両方で次に照合する列。 */
    int auditColumn;

    /** 確認中の列で次に調べる要素。親波5件、副次波6件。 */
    int auditStep;

    /** 削除通知を受け取れる巡回で親波・副次波の先頭見出しを確認済みの場合true。 */
    bool headerVerified[2];

    /** 統計背景の確認の延期状態。 */
    DrawAuditBudget auditBudget;

    /**
     * 各表の表示有無、列見出し、行背景を順に確認し、時間切れなら同じ要素から再開する。
     */
    bool checkNextColumn(const long fromChartId, const string fromPrefix,
            const ElliotStatisticsTableLayout &fromColumns) {
        int column = this.auditColumn;
        if (!fromColumns.isColumnVisible(column)) {
            this.advanceColumn();

            return false;
        }

        ulong now = GetTickCount64();
        bool subscribed = DrawObjectAuditSchedule::hasDeleteEvents();
        // 各表の先頭ラベル、見出し背景、行背景を順に確認する。
        int parentEnd = fromColumns.rowCount(true) + 2;
        int total = parentEnd + fromColumns.rowCount(false) + 2;
        while (this.auditStep < total) {
            bool parent = this.auditStep < parentEnd;
            int groupIndex = 0;
            int part = this.auditStep;
            int end = parentEnd;
            if (!parent) {
                groupIndex = 1;
                part -= parentEnd;
                end = total;
            }

            // 同じ表の先頭見出しだけ一巡内で再利用し、背景は各列とも従来どおり照合する。
            if (part == 0 && subscribed && this.headerVerified[groupIndex]) {
                this.auditStep++;
                continue;
            }

            if (!this.auditBudget.allow(now)) {
                return false;
            }

            string group = fromPrefix + fromColumns.groupName(parent);
            if (part == 0) {
                if (DrawAuditBudget::find(fromChartId, fromColumns.headerName(group, 0), true) < 0) {
                    this.headerVerified[groupIndex] = false;
                    this.auditStep = end;
                } else {
                    this.headerVerified[groupIndex] = subscribed;
                    this.auditStep++;
                }
                continue;
            }

            string key;
            if (part == 1) {
                key = fromColumns.headerName(group, column);
            } else {
                key = fromColumns.cellName(group, part - 2, column);
            }

            if (DrawAuditBudget::find(fromChartId, fromColumns.backgroundName(key), true) < 0) {
                this.advanceColumn();

                return true;
            }

            this.auditStep++;
        }

        this.advanceColumn();

        return false;
    }

    /**
     * 確認した列の次に進め、親波の先頭から巡回する。
     */
    void advanceColumn() {
        this.auditColumn = (this.auditColumn + 1) % statisticsColumns;
        this.auditStep = 0;
        if (this.auditColumn == 0) {
            this.invalidateHeaders();
        }
    }
};

#endif // MSTNG_ELLIOT_STATISTICS_BACKGROUND_CHECK_MQH

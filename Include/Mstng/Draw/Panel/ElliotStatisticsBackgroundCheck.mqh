//+------------------------------------------------------------------+
//|                              ElliotStatisticsBackgroundCheck.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_STATISTICS_BACKGROUND_CHECK_MQH
#define MSTNG_ELLIOT_STATISTICS_BACKGROUND_CHECK_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Draw\Cache\DrawAuditBudget.mqh>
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
        string groups[] = {"StatisticsMain", "StatisticsSub"};
        for (int i = 0; i < 2; i++) {
            string group = groups[i];
            if (DrawSyncTiming::findObject(fromChartId, fromPrefix + group + "Header0") < 0) {
                continue;
            }

            int rowCount = 3 + i;
            for (int j = 0; j < 6; j++) {
                if (!fromColumns.isColumnVisible(j)) {
                    continue;
                }

                string header = fromPrefix + group + "Header" + IntegerToString(j) + "Background";
                if (DrawSyncTiming::findObject(fromChartId, header) < 0) {
                    return true;
                }

                for (int k = 0; k < rowCount; k++) {
                    string cell = fromPrefix + group + "Row" + IntegerToString(k)
                        + "Cell" + IntegerToString(j) + "Background";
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
        while (this.auditStep < 11) {
            if (!this.auditBudget.allow(now)) {
                return false;
            }

            string group = fromPrefix + "StatisticsMain";
            int part = this.auditStep;
            int end = 5;
            if (this.auditStep >= 5) {
                group = fromPrefix + "StatisticsSub";
                part -= 5;
                end = 11;
            }

            if (part == 0) {
                if (DrawAuditBudget::find(fromChartId, group + "Header0", true) < 0) {
                    this.auditStep = end;
                } else {
                    this.auditStep++;
                }
                continue;
            }

            string name = group + "Header" + IntegerToString(column) + "Background";
            if (part >= 2) {
                name = group + "Row" + IntegerToString(part - 2) + "Cell" + IntegerToString(column) + "Background";
            }

            if (DrawAuditBudget::find(fromChartId, name, true) < 0) {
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
        this.auditColumn = (this.auditColumn + 1) % 6;
        this.auditStep = 0;
    }
};

#endif // MSTNG_ELLIOT_STATISTICS_BACKGROUND_CHECK_MQH

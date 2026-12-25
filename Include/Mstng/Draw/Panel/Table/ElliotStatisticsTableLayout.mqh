//+------------------------------------------------------------------+
//|                                  ElliotStatisticsTableLayout.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_STATISTICS_TABLE_LAYOUT_MQH
#define MSTNG_ELLIOT_STATISTICS_TABLE_LAYOUT_MQH

/** 親波・副次波の表と背景確認に共通の配列サイズ。 */
enum ENUM_ELLIOT_STATISTICS_SIZE {
    statisticsColumns = 6,
    statisticsParentRows = 3,
    statisticsSubRows = 4,
    statisticsEdges = statisticsColumns + 1,
    statisticsValues = (statisticsParentRows + statisticsSubRows) * statisticsColumns,
    statisticsObjects = (statisticsValues + 2 * statisticsColumns) * 2 + 2
};

/**
 * 親波・副次波の統計表で列の境界を共有し、幅ゼロの列を描画・背景確認から外す。
 */
class ElliotStatisticsTableLayout {
public:
    /**
     * 表の左端を基準に境界を求める。コンパクト幅では件数と平均の領域を詰める。
     */
    void prepare(const bool fromCompact, const int fromWidth) {
        int positions[] = {0, 20, 32, 49, 66, 83, 100};
        if (fromCompact) {
            positions[1] = 28;
            positions[2] = 28;
            positions[3] = 52;
            positions[4] = 52;
            positions[5] = 76;
        }

        for (int i = 0; i < statisticsEdges; i++) {
            this.edges[i] = fromWidth * positions[i] / 100;
        }
    }

    /**
     * 表示対象の波動数を返す。
     */
    int rowCount(const bool fromParent) const {
        if (fromParent) {
            return statisticsParentRows;
        }

        return statisticsSubRows;
    }

    /**
     * 親波に続けて副次波を格納したときの行の先頭位置を返す。
     */
    int rowOffset(const bool fromParent, const int fromRow) const {
        int row = fromRow;
        if (!fromParent) {
            row += statisticsParentRows;
        }

        return row * statisticsColumns;
    }

    /**
     * パネルの接頭辞を除いた表名を返す。
     */
    string groupName(const bool fromParent) const {
        if (fromParent) {
            return "StatisticsMain";
        }

        return "StatisticsSub";
    }

    /**
     * 描画と欠落確認で同じ見出し名を使う。
     */
    string headerName(const string fromGroup, const int fromColumn) const {
        return fromGroup + "Header" + IntegerToString(fromColumn);
    }

    /**
     * 描画と欠落確認で同じセル名を使う。
     */
    string cellName(const string fromGroup, const int fromRow, const int fromColumn) const {
        return fromGroup + "Row" + IntegerToString(fromRow) + "Cell" + IntegerToString(fromColumn);
    }

    /**
     * 見出しまたはセルに対応する背景名を返す。
     */
    string backgroundName(const string fromName) const {
        return fromName + "Background";
    }

    /**
     * 全件確認と列ごとの巡回で同じ順序の背景名を返す。
     * @param fromPosition 列内の位置。0は見出し、1以降は先頭からのデータ行。
     */
    string columnBackgroundName(const string fromGroup, const int fromColumn, const int fromPosition) const {
        if (fromPosition == 0) {
            return this.backgroundName(this.headerName(fromGroup, fromColumn));
        }

        return this.backgroundName(this.cellName(fromGroup, fromPosition - 1, fromColumn));
    }

    /**
     * 表示列だけを描画と欠落確認の対象にする。
     */
    bool isColumnVisible(const int fromColumn) const {
        return this.edges[fromColumn + 1] > this.edges[fromColumn];
    }

    /**
     * 列の左端を返す。
     */
    int left(const int fromColumn) const {
        return this.edges[fromColumn];
    }

    /**
     * 隣接する境界の差から丸め後の幅を返す。
     */
    int width(const int fromColumn) const {
        return this.edges[fromColumn + 1] - this.edges[fromColumn];
    }

private:
    /** 波動・件数・中央値・平均・P75・P90の左端と表の右端。 */
    int edges[statisticsEdges];
};

#endif // MSTNG_ELLIOT_STATISTICS_TABLE_LAYOUT_MQH

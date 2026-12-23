//+------------------------------------------------------------------+
//|                                  ElliotStatisticsTableLayout.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_STATISTICS_TABLE_LAYOUT_MQH
#define MSTNG_ELLIOT_STATISTICS_TABLE_LAYOUT_MQH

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

        for (int i = 0; i < 7; i++) {
            this.edges[i] = fromWidth * positions[i] / 100;
        }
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
    int edges[7];
};

#endif // MSTNG_ELLIOT_STATISTICS_TABLE_LAYOUT_MQH

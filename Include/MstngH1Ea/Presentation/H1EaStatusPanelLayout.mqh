//+------------------------------------------------------------------+
//|                                        H1EaStatusPanelLayout.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGH1EA_PRESENTATION_H1EASTATUSPANELLAYOUT_MQH
#define MSTNGH1EA_PRESENTATION_H1EASTATUSPANELLAYOUT_MQH

/**
 * チャート寸法からH1全銘柄パネルの行列・ページ数・表示位置を決める。
 */
class H1EaStatusPanelLayout {
public:
    /**
     * 初期描画は先頭ページから開始する。
     */
    H1EaStatusPanelLayout() {
        this.page = 0;
        this.pageCount = 1;
        this.columns = 0;
        this.rows = 0;
        this.compact = false;
    }

    /**
     * 寸法を再計算し、オブジェクトの作り直しが必要な場合だけtrueを返す。
     */
    bool update(const int fromWidth, const int fromHeight, const int fromSymbols) {
        int columnCount = 1;
        if (fromWidth >= 1196) {
            columnCount = 2;
        }
        int rowCount = (fromHeight - 220) / 18;
        rowCount = MathMax(1, MathMin(14, rowCount));
        bool smallChart = fromWidth < 596 || fromHeight < 240;
        bool changed = this.columns != columnCount || this.rows != rowCount || this.compact != smallChart;
        if (changed) {
            this.columns = columnCount;
            this.rows = rowCount;
            this.compact = smallChart;
        }
        this.pageCount = MathMax(1, (fromSymbols + columnCount * rowCount - 1) / (columnCount * rowCount));
        if (this.page >= this.pageCount) {
            this.page = this.pageCount - 1;
        }

        return changed;
    }

    /**
     * 列の左端を返す。
     */
    int left(const int fromColumn) const { return 16 + fromColumn * 584; }

    /**
     * ページ内の位置から行の上端を返す。
     */
    int top(const int fromSlot) const { return 166 + (fromSlot % this.rows) * 18; }

    /**
     * ナビゲーションの位置を返す。
     */
    int footer() const { return 174 + this.rows * 18; }

    /**
     * 背景の幅を返す。
     */
    int width() const { return 584 * this.columns; }

    /** 表示中ページ。 */
    int page;

    /** ページ数。 */
    int pageCount;

    /** 表示ブロック数。 */
    int columns;

    /** 1ブロックの行数。 */
    int rows;

    /** 小さすぎるチャートは要約だけにする。 */
    bool compact;
};

#endif

//+------------------------------------------------------------------+
//|                                          ElliotGmmaFormatter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_GMMA_FORMATTER_MQH
#define MSTNG_ELLIOT_GMMA_FORMATTER_MQH

#include <Mstng\Draw\Panel\Table\ElliotTableRowData.mqh>

/**
 * GMMAの傾きと交差後の本数を、未記録とゼロを区別して表示する。
 */
class ElliotGmmaFormatter {
public:
    /**
     * GMMAのTrend・Cross継続本数を符号付きで表示し、取得済みゼロと欠損を区別する。
     *
     * @param fromColumn Trendは0、Crossは1。
     * @param fromCompact コンパクト表示では符号付きの本数を4文字以内に収める。
     */
    static string gmmaCellText(const ElliotTableRowData &fromRow, const int fromColumn,
            const bool fromCompact = false) {
        if (fromColumn < 0 || fromColumn > 1) {
            return "";
        }

        int count = 0;
        if (!readGmmaCount(fromRow, fromColumn, count)) {
            return "?";
        }

        if (count == 0) {
            return "0";
        }

        if (fromCompact && (count == 1000 || count == -1000)) {
            return StringFormat("%+d", count / 1000) + "K";
        }

        // 集計上限を超える保存値も、1,000本と区別して表示する。
        if (fromCompact && count > 1000) {
            return ">+1K";
        }

        if (fromCompact && count < -1000) {
            return "<-1K";
        }

        return StringFormat("%+d", count);
    }

    /**
     * GMMA継続本数の符号を、Elliotの方向とは独立した色へ変換する。
     */
    static color gmmaCellColor(const ElliotTableRowData &fromRow, const int fromColumn,
            const ElliotTablePalette &fromPalette) {
        int count = 0;
        if (!readGmmaCount(fromRow, fromColumn, count)) {
            return fromPalette.unknownColor;
        }

        if (count > 0) {
            return fromPalette.upColor;
        }

        if (count < 0) {
            return fromPalette.downColor;
        }

        return fromPalette.neutralColor;
    }

    /**
     * GMMAの項目名・省略前の本数と、符号が表す継続条件を説明する。
     */
    static string gmmaCellTooltip(const ElliotTableRowData &fromRow, const int fromColumn) {
        if (fromColumn < 0 || fromColumn > 1) {
            return "";
        }

        string name = "GMMA Trend";
        string definition = "EMA30・EMA60の傾きが同方向に続いた本数。\n正：両方上昇 / 負：両方下降 / 0：同方向なし";
        if (fromColumn == 1) {
            name = "GMMA Cross";
            definition = "EMA30・EMA60の交差後の継続本数（上下関係の切替足を1本目）。\n正：EMA30 >= EMA60 / 負：EMA30 < EMA60 / 0：継続なし\n取得範囲内に交差がなければ集計上限まで。";
        }

        string value = gmmaCellText(fromRow, fromColumn);
        string text = name + "：" + value;
        if (value == "?") {
            text += "（未記録・不明）";
        }

        return text + "\n" + definition;
    }

private:
    /**
     * 指定したGMMA項目の取得状態を確認し、本数を返す。
     */
    static bool readGmmaCount(const ElliotTableRowData &fromRow, const int fromColumn, int &fromCount) {
        fromCount = 0;
        if (!fromRow.hasData) {
            return false;
        }

        if (fromColumn == 0 && fromRow.hasGmmaTrendCount) {
            fromCount = fromRow.gmmaTrendCount;

            return true;
        }

        if (fromColumn == 1 && fromRow.hasGmmaCrossCount) {
            fromCount = fromRow.gmmaCrossCount;

            return true;
        }

        return false;
    }
};

#endif // MSTNG_ELLIOT_GMMA_FORMATTER_MQH

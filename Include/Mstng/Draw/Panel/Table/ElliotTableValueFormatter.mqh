//+------------------------------------------------------------------+
//|                                    ElliotTableValueFormatter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_TABLE_VALUE_FORMATTER_MQH
#define MSTNG_ELLIOT_TABLE_VALUE_FORMATTER_MQH

#include <Mstng\Draw\Panel\Table\ElliotTableRowData.mqh>

/**
 * 波動と指標のセルで共用する数値・状態・省略表記と売買方向の配色を扱う。
 */
class ElliotTableValueFormatter {
public:
    /**
     * 上限を超えたラベルを省略記号付きで短縮する。0以下は全文を保持する。
     */
    static string shorten(const string fromText, const int fromLimit) {
        if (fromLimit <= 0 || StringLen(fromText) <= fromLimit) {
            return fromText;
        }

        return StringSubstr(fromText, 0, fromLimit - 1) + "…";
    }

    /**
     * 取得済みのゼロを保ち、欠損した数値は未記録として表示する。
     */
    static string numberText(const double fromValue, const bool fromHasValue,
            const int fromDigits, const string fromSuffix = "") {
        return numberWithDigits(fromValue, fromHasValue, MathMax(0, MathMin(8, fromDigits)), fromSuffix);
    }

    /**
     * 詳細表示で指定された桁数を維持し、未取得の値には単位を付けない。
     */
    static string numberWithDigits(const double fromValue, const bool fromHasValue,
            const int fromDigits, const string fromSuffix) {
        if (!fromHasValue) {
            return "未記録";
        }

        return DoubleToString(fromValue, fromDigits) + fromSuffix;
    }

    /**
     * 0・1・未記録の状態を表示文字列へ変換する。
     */
    static string stateText(const int fromState, const string fromTrue, const string fromFalse) {
        if (fromState == 1) {
            return fromTrue;
        }

        if (fromState == 0) {
            return fromFalse;
        }

        return "未記録";
    }

    /**
     * 分析方向の表示色を返す。
     */
    static color analysisColor(const int fromIsBuy, const ElliotTablePalette &fromPalette) {
        if (fromIsBuy == 1) {
            return fromPalette.upColor;
        }

        if (fromIsBuy == 0) {
            return fromPalette.downColor;
        }

        return fromPalette.unknownColor;
    }
};

#endif // MSTNG_ELLIOT_TABLE_VALUE_FORMATTER_MQH

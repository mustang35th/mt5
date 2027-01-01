//+------------------------------------------------------------------+
//|                                    ElliotParentWaveFormatter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PARENT_WAVE_FORMATTER_MQH
#define MSTNG_ELLIOT_PARENT_WAVE_FORMATTER_MQH

#include <Mstng\Draw\Panel\Table\ElliotTableRowData.mqh>
#include <Mstng\Elliot\Parent\ElliotParentWavePolicy.mqh>

/**
 * 同一時間足の親波の比率・値幅と一覧・詳細用の説明を組み立てる。
 */
class ElliotParentWaveFormatter {
public:
    /**
     * 同じ時間足の親波に属するF/FE。親1は対象外、基準不足は不明とする。
     */
    static string parentRatioText(const ElliotTableRowData &fromRow) {
        if (!fromRow.hasParentWave) {
            return "?";
        }

        string prefix = ElliotParentWavePolicy::ratioType(fromRow.parentWaveIndex);
        if (prefix == "") {
            return "—";
        }

        if (!fromRow.hasParentRatio) {
            return "?";
        }

        return prefix + DoubleToString(fromRow.parentRatio, 1) + "%";
    }

    /**
     * 親波グループの方向・波番号、F/FE、値幅を返す。
     * 副次波なし、未記録、取得不可、有効なゼロを区別する。
     */
    static string parentGroupText(const ElliotTableRowData &fromRow, const int fromColumn) {
        if (!fromRow.hasData) {
            return "未記録";
        }

        if (StringLen(fromRow.subWave) == 0) {
            return "—";
        }

        if (!fromRow.hasParentWave) {
            if (fromRow.parentInfoStatus == "") {
                return "未記録";
            }

            return "取得不可";
        }

        if (fromColumn == 1) {
            return parentRatioText(fromRow);
        }

        if (fromColumn == 2) {
            return DoubleToString(fromRow.parentPipsDiff, 1) + "p";
        }

        string direction = "";
        if (fromRow.parentIsUptrend == 1) {
            direction = "▲";
        } else if (fromRow.parentIsUptrend == 0) {
            direction = "▼";
        }

        return direction + fromRow.parentWaveLabel;
    }

    /**
     * チャート・メール共通の親FEと値幅を返す。
     * 親1・戻り波はFE対象外、比較基準不足はFE?とする。
     *
     * @return 親区間を取得できない場合は空文字列。
     */
    static string parentFePipsText(const ElliotTableRowData &fromRow) {
        if (!fromRow.hasParentWave) {
            return "";
        }

        string ratio = "FE?";
        if (ElliotParentWavePolicy::referenceOffset(fromRow.parentWaveIndex) != 2) {
            ratio = "FE—";
        } else if (fromRow.hasParentRatio) {
            ratio = "FE" + DoubleToString(fromRow.parentRatio, 1) + "%";
        }

        return ratio + " / " + DoubleToString(fromRow.parentPipsDiff, 1) + "p";
    }

    /**
     * 親波の方向・ラベル・比率・区間値幅を一行にまとめる。
     */
    static string parentSummaryText(const ElliotTableRowData &fromRow) {
        if (!fromRow.hasParentWave) {
            return "親区間を取得できません";
        }

        string direction = "?";
        if (fromRow.parentIsUptrend == 1) {
            direction = "▲";
        } else if (fromRow.parentIsUptrend == 0) {
            direction = "▼";
        }

        return direction + fromRow.parentWaveLabel + "  " + parentRatioText(fromRow)
            + "  /  " + DoubleToString(fromRow.parentPipsDiff, 1) + " pips";
    }

    /**
     * 親の比率の比較基準と、親区間の起点・終点価格を説明する。
     */
    static string parentTooltip(const ElliotTableRowData &fromRow, const int fromDigits) {
        string text = "同じ時間足の親波：" + parentSummaryText(fromRow);
        if (!fromRow.hasParentWave) {
            return text;
        }

        text += "\n起点 " + DoubleToString(fromRow.parentStartRate, fromDigits)
            + " → 終点 " + DoubleToString(fromRow.parentEndRate, fromDigits);

        int offset = ElliotParentWavePolicy::referenceOffset(fromRow.parentWaveIndex);
        if (offset == 0) {
            text += "\n第1波はF/FEの比較対象なし";
        } else if (offset == 1) {
            text += "\nF：直前の親区間の値幅との比率";
        } else {
            text += "\nFE：二つ前の親区間の値幅との比率";
        }
        if (offset > 0 && !fromRow.hasParentRatio) {
            text += "\n比較元の区間が不足、または値幅がゼロ";
        }

        return text;
    }
};

#endif // MSTNG_ELLIOT_PARENT_WAVE_FORMATTER_MQH

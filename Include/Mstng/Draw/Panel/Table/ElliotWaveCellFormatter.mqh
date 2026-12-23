//+------------------------------------------------------------------+
//|                                      ElliotWaveCellFormatter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_WAVE_CELL_FORMATTER_MQH
#define MSTNG_ELLIOT_WAVE_CELL_FORMATTER_MQH

#include <Mstng\Draw\Panel\Table\ElliotTableColumnDefinition.mqh>
#include <Mstng\Draw\Panel\Table\ElliotTableRowData.mqh>
#include <Mstng\Draw\Panel\Table\ElliotTableValueFormatter.mqh>

/**
 * 波動の個別列・複合表示・コンパクト表示の文字列と配色を組み立てる。
 */
class ElliotWaveCellFormatter {
public:
    /**
     * 波動情報を一項目ずつ返し、未知の「?」と該当なしの「—」を区別する。
     * F・FEの選択と数値の精度は、既存のElliot複合表示と同じ規則を使用する。
     *
     * @param fromRow 表示元の波動情報。
     * @param fromColumn 方向から価格までの列番号。0から9。
     * @param fromDigits ポイント価格の小数桁数。
     * @return 省略前のセル文字列。範囲外は空文字列。
     */
    static string elliotCellText(const ElliotTableRowData &fromRow, const int fromColumn,
            const int fromDigits) {
        if (fromColumn < 0 || fromColumn > ELLIOT_COL_PRICE) {
            return "";
        }

        if (!fromRow.hasData) {
            return "?";
        }

        if (fromColumn == ELLIOT_COL_DIRECTION) {
            return compactText(ElliotTableValueFormatter::stateText(fromRow.isUptrend, "▲", "▼"));
        }

        if (fromColumn == ELLIOT_COL_MAIN) {
            if (StringLen(fromRow.mainWave) == 0) {
                return "?";
            }

            return fromRow.mainWave;
        }

        if (fromColumn == ELLIOT_COL_SUB) {
            if (StringLen(fromRow.subWave) == 0) {
                return "—";
            }

            return fromRow.subWave;
        }

        if (fromColumn == ELLIOT_COL_ORIGINAL) {
            if (StringLen(fromRow.originalWave) == 0) {
                return "?";
            }

            return fromRow.originalWave;
        }

        if (fromColumn == ELLIOT_COL_CONFIRMED) {
            return compactText(ElliotTableValueFormatter::stateText(fromRow.isConfirmed, "確定", "未確定"));
        }

        if (fromColumn == ELLIOT_COL_ADDED) {
            return compactText(ElliotTableValueFormatter::stateText(fromRow.isAdded, "★", "—"));
        }

        if (fromColumn == ELLIOT_COL_PREVIOUS_SUB) {
            if (fromRow.previousMotiveSubElliotIndex < 0) {
                return "?";
            }

            if (fromRow.previousMotiveSubElliotIndex == 0) {
                return "—";
            }

            return IntegerToString(fromRow.previousMotiveSubElliotIndex);
        }

        if (fromColumn == ELLIOT_COL_FIBONACCI) {
            if (fromRow.originalWaveIndex < 0) {
                return "?";
            }

            if (fromRow.originalWaveIndex <= 1) {
                return "—";
            }

            if (fromRow.originalWaveIndex % 2 == 0) {
                return "F " + compactText(ElliotTableValueFormatter::numberText(fromRow.pointFibonacciPercent,
                    fromRow.hasPointFibonacciPercent, 1, "%"));
            }

            return "FE " + compactText(ElliotTableValueFormatter::numberText(fromRow.pointFibonacciExpansionPercent,
                fromRow.hasPointFibonacciExpansionPercent, 1, "%"));
        }

        if (fromColumn == ELLIOT_COL_PIPS) {
            return compactText(ElliotTableValueFormatter::numberText(fromRow.pointPipsDiff, fromRow.hasPointPipsDiff, 1, "p"));
        }

        return compactText(ElliotTableValueFormatter::numberText(fromRow.pointRate, fromRow.hasPointRate, fromDigits));
    }

    /**
     * 正式項目名と省略前の値、短縮記号の意味をセルの補足として返す。
     */
    static string elliotCellTooltip(const ElliotTableRowData &fromRow, const int fromColumn,
            const int fromDigits) {
        string label = ElliotTableColumnDefinition::cellName(fromColumn);
        if (label == "") {
            return "";
        }

        string value = elliotCellText(fromRow, fromColumn, fromDigits);
        string text = label + "：" + value;
        if (value == "?" || StringFind(value, " ?") >= 0) {
            text += "（未記録・不明）";
        } else if (value == "—") {
            text += "（該当なし）";
        } else if (fromColumn == ELLIOT_COL_DIRECTION && value == "▲") {
            text += "（上昇）";
        } else if (fromColumn == ELLIOT_COL_DIRECTION && value == "▼") {
            text += "（下降）";
        } else if (fromColumn == ELLIOT_COL_ADDED && value == "★") {
            text += "（補完ポイント）";
        }

        if (fromColumn == ELLIOT_COL_FIBONACCI) {
            text += "\nF：リトレースメント / FE：エクスパンション";
        }

        return text;
    }

    /**
     * 波動方向・主波・副次波をまとめ、確定状態と補完ポイントを記号で示す。
     */
    static string compactWaveText(const ElliotTableRowData &fromRow) {
        if (!fromRow.hasData) {
            return "未記録";
        }

        string text = waveText(fromRow, 0) + compactText(ElliotTableValueFormatter::stateText(fromRow.isConfirmed, "○", "△"));
        if (fromRow.isAdded == 1) {
            text += "★";
        }

        return text;
    }

    /**
     * コンパクト幅で一覧から省いた元波・前副・価格も表示する。
     */
    static string compactWaveTooltip(const ElliotTableRowData &fromRow, const int fromDigits) {
        string text = "○ 確定 / △ 未確定 / ★ 補完";
        if (!fromRow.hasData) {
            return "未記録";
        }

        text += "\n波動 " + waveText(fromRow, 0);
        text += "\n" + elliotCellTooltip(fromRow, ELLIOT_COL_ORIGINAL, fromDigits);
        text += "\n" + elliotCellTooltip(fromRow, ELLIOT_COL_PREVIOUS_SUB, fromDigits);
        text += "\n" + elliotCellTooltip(fromRow, ELLIOT_COL_PRICE, fromDigits);

        return text;
    }

    /**
     * 主波・副次波を省略上限に収め、波動方向を前へ付ける。
     *
     * @param fromLimit 波動ラベルの文字数上限。0以下は全文を表示する。
     */
    static string waveText(const ElliotTableRowData &fromRow, const int fromLimit) {
        if (!fromRow.hasData) {
            return "未記録";
        }

        string direction = "?";
        if (fromRow.isUptrend == 1) {
            direction = "▲";
        } else if (fromRow.isUptrend == 0) {
            direction = "▼";
        }

        string wave = fromRow.mainWave;
        if (StringLen(wave) == 0) {
            wave = "—";
        }

        if (StringLen(fromRow.subWave) > 0) {
            wave += "." + fromRow.subWave;
        }

        return direction + ElliotTableValueFormatter::shorten(wave, fromLimit);
    }

    /**
     * ホバー用の波動方向色を返す。表の分析方向色とは独立して扱う。
     */
    static color waveColor(const ElliotTableRowData &fromRow, const ElliotTablePalette &fromPalette) {
        if (fromRow.hasData && fromRow.isUptrend == 1) {
            return fromPalette.waveUpColor;
        }

        if (fromRow.hasData && fromRow.isUptrend == 0) {
            return fromPalette.waveDownColor;
        }

        return fromPalette.unknownColor;
    }

    /**
     * 前推進波の副次波・確定状態・波動・F／FE・値幅・価格を同じ順序で整形する。
     */
    static string tableElliotText(const ElliotTableRowData &fromRow, const int fromDigits) {
        if (!fromRow.hasData) {
            return "未記録";
        }

        string text = "";
        if (fromRow.previousMotiveSubElliotIndex > 0) {
            text += "[" + IntegerToString(fromRow.previousMotiveSubElliotIndex) + "副] ";
        }

        if (fromRow.isConfirmed == 0) {
            text += "【未】";
        }

        if (fromRow.isAdded == 1) {
            text += "★";
        }

        text += waveText(fromRow, 0);
        if (StringLen(fromRow.originalWave) > 0 && fromRow.originalWave != fromRow.mainWave) {
            text += "[" + fromRow.originalWave + "]";
        }

        if (fromRow.originalWaveIndex > 1) {
            if (fromRow.originalWaveIndex % 2 == 0) {
                text += "[F" + ElliotTableValueFormatter::numberText(fromRow.pointFibonacciPercent,
                    fromRow.hasPointFibonacciPercent, 1, "%") + "]";
            } else {
                text += "[FE" + ElliotTableValueFormatter::numberText(fromRow.pointFibonacciExpansionPercent,
                    fromRow.hasPointFibonacciExpansionPercent, 1, "%") + "]";
            }
        } else if (fromRow.originalWaveIndex < 0) {
            text += "[F/FE未記録]";
        }

        text += "<" + ElliotTableValueFormatter::numberText(fromRow.pointPipsDiff, fromRow.hasPointPipsDiff, 1, "p") + ">";
        text += ElliotTableValueFormatter::numberText(fromRow.pointRate, fromRow.hasPointRate, fromDigits);

        return text;
    }

    /**
     * 補完・未確定・分析方向の優先順でElliot列の色を選ぶ。
     */
    static color elliotColor(const ElliotTableRowData &fromRow, const ElliotTablePalette &fromPalette) {
        if (fromRow.isAdded == 1) {
            return fromPalette.addedColor;
        }

        if (fromRow.isAdded < 0 || fromRow.isConfirmed < 0 || fromRow.isBuy < 0) {
            return fromPalette.unknownColor;
        }

        if (fromRow.isConfirmed == 0) {
            if (fromRow.isBuy == 1) {
                return fromPalette.unconfirmedUpColor;
            }

            return fromPalette.unconfirmedDownColor;
        }

        return ElliotTableValueFormatter::analysisColor(fromRow.isBuy, fromPalette);
    }

private:
    /**
     * 既存の数値・状態整形を再利用し、未記録表示だけを狭いセル向けに短縮する。
     */
    static string compactText(const string fromText) {
        if (fromText == "未記録") {
            return "?";
        }

        return fromText;
    }
};

#endif // MSTNG_ELLIOT_WAVE_CELL_FORMATTER_MQH

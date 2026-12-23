//+------------------------------------------------------------------+
//|                                         ElliotTableFormatter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_TABLE_FORMATTER_MQH
#define MSTNG_DRAW_ELLIOT_TABLE_FORMATTER_MQH

#include <Mstng\Draw\Panel\Table\ElliotTableColumnDefinition.mqh>
#include <Mstng\Draw\Panel\Table\ElliotTableRowData.mqh>

/**
 * 現在値の表と保存波動パネルで共有する、5列と項目別Elliotの文字列・配色規則。
 * 表示元の取得・再分析やオブジェクト描画は行わない。
 */
class ElliotTableFormatter {
public:
    /**
     * 共通5列の見出しを返す。
     *
     * @param fromColumn 時間足からElliotまでの列番号。0から4。
     * @return 列見出し。範囲外は空文字列。
     */
    static string columnName(const int fromColumn) {
        string names[] = {"時間足", "売買", "EMA200", "値動き", "Elliot"};
        if (fromColumn < 0 || fromColumn >= ArraySize(names)) {
            return "";
        }

        return names[fromColumn];
    }

    /**
     * 表示文字に依存しない列のオブジェクト名用キーを返す。
     */
    static string columnKey(const int fromColumn) {
        string keys[] = {"TimeFrame", "BuySell", "EMA200", "PriceMovement", "Elliot"};
        if (fromColumn < 0 || fromColumn >= ArraySize(keys)) {
            return "";
        }

        return keys[fromColumn];
    }

    /**
     * 共通列の正式名称と判定内容を見出しの補足として返す。
     */
    static string columnTooltip(const int fromColumn) {
        string descriptions[] = {"分析対象の時間足", "売買方向：BUY／SELL（エントリー成立とは別の方向判定）",
            "EMA200による方向判定", "値動きの判定と活動度", "エリオット波動の分析情報"};
        if (fromColumn < 0 || fromColumn >= ArraySize(descriptions)) {
            return "";
        }

        return descriptions[fromColumn];
    }

    /**
     * 現在と保存観測の比較パネルで、補正前後の売買方向を同じ形式で表示する。
     */
    static string directionChangeText(const bool fromOriginalBuy, const bool fromCorrectedBuy) {
        return directionText(fromOriginalBuy) + " → " + directionText(fromCorrectedBuy);
    }

    /**
     * 指定列の表示文字列を生成し、未記録と取得済みのゼロを区別する。
     */
    static string cellText(const ElliotTableRowData &fromRow, const int fromColumn,
            const int fromDigits) {
        if (fromColumn == 0) {
            return fromRow.timeFrameLabel;
        }

        if (fromColumn == 1) {
            if (!fromRow.hasData) {
                return "未記録";
            }

            return stateText(fromRow.isBuy, "BUY", "SELL");
        }

        if (fromColumn == 2) {
            return emaText(fromRow);
        }

        if (fromColumn == 3) {
            return movementText(fromRow);
        }

        if (fromColumn == 4) {
            return tableElliotText(fromRow, fromDigits);
        }

        return "";
    }

    /**
     * GMMAのTrend・Cross継続本数を符号付きで表示し、取得済みゼロと欠損を区別する。
     *
     * @param fromColumn Trendは0、Crossは1。
     */
    static string gmmaCellText(const ElliotTableRowData &fromRow, const int fromColumn) {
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

    /**
     * 同じ時間足の親波に属するF/FE。親1は対象外、基準不足は不明とする。
     */
    static string parentRatioText(const ElliotTableRowData &fromRow) {
        if (!fromRow.hasParentWave) {
            return "?";
        }

        if (fromRow.parentWaveIndex == 1) {
            return "—";
        }

        if (!fromRow.hasParentRatio) {
            return "?";
        }

        string prefix = "FE";
        if (fromRow.parentWaveIndex % 2 == 0) {
            prefix = "F";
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
        if (fromRow.parentWaveIndex == 1 || fromRow.parentWaveIndex % 2 == 0) {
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
        if (fromRow.parentWaveIndex == 1) {
            text += "\n第1波はF/FEの比較対象なし";
        } else if (fromRow.parentWaveIndex % 2 == 0) {
            text += "\nF：直前の親区間の値幅との比率";
        } else {
            text += "\nFE：二つ前の親区間の値幅との比率";
        }
        if (fromRow.parentWaveIndex > 1 && !fromRow.hasParentRatio) {
            text += "\n比較元の区間が不足、または値幅がゼロ";
        }

        return text;
    }

    /**
     * 波動の基本列と任意表示列の短い見出しを返す。
     *
     * @param fromColumn 方向から円換算までの列番号。
     * @return 列見出し。範囲外は空文字列。
     */
    static string elliotColumnName(const int fromColumn) {
        return ElliotTableColumnDefinition::elliotColumnName(fromColumn);
    }

    /**
     * 短縮した波動見出しの正式名称と記号の意味を返す。
     */
    static string elliotColumnTooltip(const int fromColumn) {
        return ElliotTableColumnDefinition::elliotColumnTooltip(fromColumn);
    }

    /**
     * 分割したElliot列の、表示文字に依存しないオブジェクト名用キーを返す。
     */
    static string elliotColumnKey(const int fromColumn) {
        return ElliotTableColumnDefinition::elliotColumnKey(fromColumn);
    }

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
            return compactText(stateText(fromRow.isUptrend, "▲", "▼"));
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
            return compactText(stateText(fromRow.isConfirmed, "確定", "未確定"));
        }

        if (fromColumn == ELLIOT_COL_ADDED) {
            return compactText(stateText(fromRow.isAdded, "★", "—"));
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
                return "F " + compactText(numberText(fromRow.pointFibonacciPercent,
                    fromRow.hasPointFibonacciPercent, 1, "%"));
            }

            return "FE " + compactText(numberText(fromRow.pointFibonacciExpansionPercent,
                fromRow.hasPointFibonacciExpansionPercent, 1, "%"));
        }

        if (fromColumn == ELLIOT_COL_PIPS) {
            return compactText(numberText(fromRow.pointPipsDiff, fromRow.hasPointPipsDiff, 1, "p"));
        }

        return compactText(numberText(fromRow.pointRate, fromRow.hasPointRate, fromDigits));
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
     * 指定列の判定結果と表示先の配色から文字色を返す。
     */
    static color cellColor(const ElliotTableRowData &fromRow, const int fromColumn,
            const ElliotTablePalette &fromPalette) {
        if (!fromRow.hasData) {
            return fromPalette.unknownColor;
        }

        if (fromColumn == 0 || fromColumn == 1) {
            return analysisColor(fromRow.isBuy, fromPalette);
        }

        if (fromColumn == 2) {
            return emaColor(fromRow, fromPalette);
        }

        if (fromColumn == 3) {
            return movementColor(fromRow, fromPalette);
        }

        if (fromColumn == 4) {
            return elliotColor(fromRow, fromPalette);
        }

        return fromPalette.unknownColor;
    }

    /**
     * 波動方向・主波・副次波をまとめ、確定状態と補完ポイントを記号で示す。
     */
    static string compactWaveText(const ElliotTableRowData &fromRow) {
        if (!fromRow.hasData) {
            return "未記録";
        }

        string text = waveText(fromRow, 0) + compactText(stateText(fromRow.isConfirmed, "○", "△"));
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

        return direction + shorten(wave, fromLimit);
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
     * 値動きの取得状態とレベルを表示名へ変換する。
     */
    static string movementLevelText(const ElliotTableRowData &fromRow) {
        if (!fromRow.hasData || fromRow.isPriceMovementValid < 0) {
            return "未記録";
        }

        if (fromRow.isPriceMovementValid == 0) {
            return "判定不能";
        }

        if (fromRow.priceMovementLevel < 0) {
            return "未記録";
        }

        if (fromRow.priceMovementLevel == 1) {
            return "静か";
        }

        if (fromRow.priceMovementLevel == 2) {
            return "通常";
        }

        if (fromRow.priceMovementLevel == 3) {
            return "活発";
        }

        return "判定不能";
    }

    /**
     * 上限を超えたラベルを省略記号付きで短縮する。0以下は全文を保持する。
     */
    static string shorten(const string fromText, const int fromLimit) {
        if (fromLimit <= 0 || StringLen(fromText) <= fromLimit) {
            return fromText;
        }

        return StringSubstr(fromText, 0, fromLimit - 1) + "…";
    }

private:
    /**
     * 補正前後の売買方向を同じ表記にする。
     */
    static string directionText(const bool fromIsBuy) {
        if (fromIsBuy) {
            return "BUY";
        }

        return "SELL";
    }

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

    /**
     * 既存の数値・状態整形を再利用し、未記録表示だけを狭いセル向けに短縮する。
     */
    static string compactText(const string fromText) {
        if (fromText == "未記録") {
            return "?";
        }

        return fromText;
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
                text += "[F" + numberText(fromRow.pointFibonacciPercent,
                    fromRow.hasPointFibonacciPercent, 1, "%") + "]";
            } else {
                text += "[FE" + numberText(fromRow.pointFibonacciExpansionPercent,
                    fromRow.hasPointFibonacciExpansionPercent, 1, "%") + "]";
            }
        } else if (fromRow.originalWaveIndex < 0) {
            text += "[F/FE未記録]";
        }

        text += "<" + numberText(fromRow.pointPipsDiff, fromRow.hasPointPipsDiff, 1, "p") + ">";
        text += numberText(fromRow.pointRate, fromRow.hasPointRate, fromDigits);

        return text;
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

        return analysisColor(fromRow.isBuy, fromPalette);
    }

    /**
     * EMA200のフラグをBUY・SELL・NONEへ変換する。
     */
    static string emaText(const ElliotTableRowData &fromRow) {
        if (!fromRow.hasData || fromRow.isEma200Buy < 0 || fromRow.isEma200Sell < 0) {
            return "未記録";
        }

        if (fromRow.isEma200Buy == 1 && fromRow.isEma200Sell == 0) {
            return "BUY";
        }

        if (fromRow.isEma200Sell == 1 && fromRow.isEma200Buy == 0) {
            return "SELL";
        }

        if (fromRow.isEma200Buy == 0 && fromRow.isEma200Sell == 0) {
            return "NONE";
        }

        return "判定不能";
    }

    /**
     * EMA200独自の方向に対応する色を返す。
     */
    static color emaColor(const ElliotTableRowData &fromRow, const ElliotTablePalette &fromPalette) {
        string direction = emaText(fromRow);
        if (direction == "BUY") {
            return fromPalette.upColor;
        }

        if (direction == "SELL") {
            return fromPalette.downColor;
        }

        if (direction == "NONE") {
            return fromPalette.neutralColor;
        }

        return fromPalette.unknownColor;
    }

    /**
     * 値動きの状態と活動度を共通書式へ変換する。
     */
    static string movementText(const ElliotTableRowData &fromRow) {
        string text = movementLevelText(fromRow);
        if (!fromRow.hasData || fromRow.isPriceMovementValid <= 0 || fromRow.priceMovementLevel < 0) {
            return text;
        }

        return text + " " + numberText(fromRow.priceMovementActivityRatio,
            fromRow.hasPriceMovementActivityRatio, 2);
    }

    /**
     * 値動きの静か・通常・活発に対応する色を返す。
     */
    static color movementColor(const ElliotTableRowData &fromRow, const ElliotTablePalette &fromPalette) {
        if (fromRow.isPriceMovementValid == 1) {
            if (fromRow.priceMovementLevel == 2) {
                return fromPalette.neutralColor;
            }

            if (fromRow.priceMovementLevel == 3) {
                return fromPalette.movementActiveColor;
            }
        }

        return fromPalette.unknownColor;
    }

    /**
     * 取得済みのゼロを保ち、欠損した数値は未記録として表示する。
     */
    static string numberText(const double fromValue, const bool fromHasValue,
            const int fromDigits, const string fromSuffix = "") {
        if (!fromHasValue) {
            return "未記録";
        }

        return DoubleToString(fromValue, MathMax(0, MathMin(8, fromDigits))) + fromSuffix;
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
};

#endif // MSTNG_DRAW_ELLIOT_TABLE_FORMATTER_MQH

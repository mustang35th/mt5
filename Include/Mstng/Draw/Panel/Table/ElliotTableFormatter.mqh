//+------------------------------------------------------------------+
//|                                         ElliotTableFormatter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_TABLE_FORMATTER_MQH
#define MSTNG_DRAW_ELLIOT_TABLE_FORMATTER_MQH

#include <Mstng\Draw\Panel\Table\ElliotGmmaFormatter.mqh>
#include <Mstng\Draw\Panel\Table\ElliotParentWaveFormatter.mqh>
#include <Mstng\Draw\Panel\Table\ElliotTableColumnDefinition.mqh>
#include <Mstng\Draw\Panel\Table\ElliotTableRowData.mqh>
#include <Mstng\Draw\Panel\Table\ElliotTableValueFormatter.mqh>
#include <Mstng\Draw\Panel\Table\ElliotWaveCellFormatter.mqh>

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

            return ElliotTableValueFormatter::stateText(fromRow.isBuy, "BUY", "SELL");
        }

        if (fromColumn == 2) {
            return emaText(fromRow);
        }

        if (fromColumn == 3) {
            return movementText(fromRow);
        }

        if (fromColumn == 4) {
            return ElliotWaveCellFormatter::tableElliotText(fromRow, fromDigits);
        }

        return "";
    }

    /**
     * GMMAのTrend・Cross継続本数を符号付きで表示し、取得済みゼロと欠損を区別する。
     *
     * @param fromColumn Trendは0、Crossは1。
     */
    static string gmmaCellText(const ElliotTableRowData &fromRow, const int fromColumn) {
        return ElliotGmmaFormatter::gmmaCellText(fromRow, fromColumn);
    }

    /**
     * GMMA継続本数の符号を、Elliotの方向とは独立した色へ変換する。
     */
    static color gmmaCellColor(const ElliotTableRowData &fromRow, const int fromColumn,
            const ElliotTablePalette &fromPalette) {
        return ElliotGmmaFormatter::gmmaCellColor(fromRow, fromColumn, fromPalette);
    }

    /**
     * GMMAの項目名・省略前の本数と、符号が表す継続条件を説明する。
     */
    static string gmmaCellTooltip(const ElliotTableRowData &fromRow, const int fromColumn) {
        return ElliotGmmaFormatter::gmmaCellTooltip(fromRow, fromColumn);
    }

    /**
     * 同じ時間足の親波に属するF/FE。親1は対象外、基準不足は不明とする。
     */
    static string parentRatioText(const ElliotTableRowData &fromRow) {
        return ElliotParentWaveFormatter::parentRatioText(fromRow);
    }

    /**
     * 親波グループの方向・波番号、F/FE、値幅を返す。
     * 副次波なし、未記録、取得不可、有効なゼロを区別する。
     */
    static string parentGroupText(const ElliotTableRowData &fromRow, const int fromColumn) {
        return ElliotParentWaveFormatter::parentGroupText(fromRow, fromColumn);
    }

    /**
     * チャート・メール共通の親FEと値幅を返す。
     * 親1・戻り波はFE対象外、比較基準不足はFE?とする。
     *
     * @return 親区間を取得できない場合は空文字列。
     */
    static string parentFePipsText(const ElliotTableRowData &fromRow) {
        return ElliotParentWaveFormatter::parentFePipsText(fromRow);
    }

    /**
     * 親波の方向・ラベル・比率・区間値幅を一行にまとめる。
     */
    static string parentSummaryText(const ElliotTableRowData &fromRow) {
        return ElliotParentWaveFormatter::parentSummaryText(fromRow);
    }

    /**
     * 親の比率の比較基準と、親区間の起点・終点価格を説明する。
     */
    static string parentTooltip(const ElliotTableRowData &fromRow, const int fromDigits) {
        return ElliotParentWaveFormatter::parentTooltip(fromRow, fromDigits);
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
        return ElliotWaveCellFormatter::elliotCellText(fromRow, fromColumn, fromDigits);
    }

    /**
     * 正式項目名と省略前の値、短縮記号の意味をセルの補足として返す。
     */
    static string elliotCellTooltip(const ElliotTableRowData &fromRow, const int fromColumn,
            const int fromDigits) {
        return ElliotWaveCellFormatter::elliotCellTooltip(fromRow, fromColumn, fromDigits);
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
            return ElliotTableValueFormatter::analysisColor(fromRow.isBuy, fromPalette);
        }

        if (fromColumn == 2) {
            return emaColor(fromRow, fromPalette);
        }

        if (fromColumn == 3) {
            return movementColor(fromRow, fromPalette);
        }

        if (fromColumn == 4) {
            return ElliotWaveCellFormatter::elliotColor(fromRow, fromPalette);
        }

        return fromPalette.unknownColor;
    }

    /**
     * 波動方向・主波・副次波をまとめ、確定状態と補完ポイントを記号で示す。
     */
    static string compactWaveText(const ElliotTableRowData &fromRow) {
        return ElliotWaveCellFormatter::compactWaveText(fromRow);
    }

    /**
     * コンパクト幅で一覧から省いた元波・前副・価格も表示する。
     */
    static string compactWaveTooltip(const ElliotTableRowData &fromRow, const int fromDigits) {
        return ElliotWaveCellFormatter::compactWaveTooltip(fromRow, fromDigits);
    }

    /**
     * 主波・副次波を省略上限に収め、波動方向を前へ付ける。
     *
     * @param fromLimit 波動ラベルの文字数上限。0以下は全文を表示する。
     */
    static string waveText(const ElliotTableRowData &fromRow, const int fromLimit) {
        return ElliotWaveCellFormatter::waveText(fromRow, fromLimit);
    }

    /**
     * ホバー用の波動方向色を返す。表の分析方向色とは独立して扱う。
     */
    static color waveColor(const ElliotTableRowData &fromRow, const ElliotTablePalette &fromPalette) {
        return ElliotWaveCellFormatter::waveColor(fromRow, fromPalette);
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
        return ElliotTableValueFormatter::shorten(fromText, fromLimit);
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

        return text + " " + ElliotTableValueFormatter::numberText(fromRow.priceMovementActivityRatio,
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
};

#endif // MSTNG_DRAW_ELLIOT_TABLE_FORMATTER_MQH

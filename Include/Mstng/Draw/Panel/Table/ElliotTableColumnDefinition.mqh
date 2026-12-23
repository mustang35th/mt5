//+------------------------------------------------------------------+
//|                                  ElliotTableColumnDefinition.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_TABLE_COLUMN_DEFINITION_MQH
#define MSTNG_ELLIOT_TABLE_COLUMN_DEFINITION_MQH

/**
 * 波動の分割列。基本列に続けて任意表示の親F/FE・円換算を定義する。
 */
enum ENUM_ELLIOT_TABLE_COLUMN {
    ELLIOT_COL_DIRECTION = 0,
    ELLIOT_COL_MAIN = 1,
    ELLIOT_COL_SUB = 2,
    ELLIOT_COL_ORIGINAL = 3,
    ELLIOT_COL_CONFIRMED = 4,
    ELLIOT_COL_ADDED = 5,
    ELLIOT_COL_PREVIOUS_SUB = 6,
    ELLIOT_COL_FIBONACCI = 7,
    ELLIOT_COL_PIPS = 8,
    ELLIOT_COL_PRICE = 9,
    ELLIOT_COL_PARENT_FIBONACCI = 10,
    ELLIOT_COL_JPY_PIPS = 11,
    ELLIOT_COL_COUNT = 12
};

/**
 * 波動の分割列の表示順・相対幅・オブジェクトキーと見出しを管理する。
 */
class ElliotTableColumnDefinition {
public:
    /**
     * 表示順と列番号別の相対幅を設定し、表示列数を返す。
     * @param fromColumns 表示順の列番号。ELLIOT_COL_COUNT要素を確保済み
     * @param fromWidths 列番号別の相対幅。ELLIOT_COL_COUNT要素を確保済み
     */
    static int prepare(const bool fromShowGmma, const bool fromShowParent, const bool fromShowJpy,
            int &fromColumns[], int &fromWidths[], const bool fromCompact = false) {
        if (fromCompact) {
            fromColumns[0] = ELLIOT_COL_MAIN;
            fromColumns[1] = ELLIOT_COL_FIBONACCI;
            fromColumns[2] = ELLIOT_COL_PIPS;
            fromWidths[ELLIOT_COL_MAIN] = 104;
            fromWidths[ELLIOT_COL_FIBONACCI] = 100;
            fromWidths[ELLIOT_COL_PIPS] = 78;

            return 3;
        }

        int widths[] = {36, 36, 44, 36, 60, 36, 52, 102, 86, 88, 98, 68};
        int count = 0;
        for (int i = 0; i < ELLIOT_COL_COUNT; i++) {
            fromWidths[i] = widths[i];
            if (i > ELLIOT_COL_PRICE) {
                continue;
            }

            if (fromShowGmma) {
                fromWidths[i] -= 4;
            }

            fromColumns[count++] = i;
            if (i == ELLIOT_COL_FIBONACCI && fromShowParent) {
                fromColumns[count++] = ELLIOT_COL_PARENT_FIBONACCI;
            }

            if (i == ELLIOT_COL_PIPS && fromShowJpy) {
                fromColumns[count++] = ELLIOT_COL_JPY_PIPS;
            }
        }

        return count;
    }

    /**
     * 波動の基本列と任意表示列の短い見出しを返す。
     *
     * @param fromColumn 方向から円換算までの列番号。
     * @return 列見出し。範囲外は空文字列。
     */
    static string elliotColumnName(const int fromColumn) {
        string names[] = {"向", "主", "副", "元", "確定", "補", "前副", "F／FE", "pips", "価格", "親F/FE", "円換算"};
        if (fromColumn < 0 || fromColumn >= ArraySize(names)) {
            return "";
        }

        return names[fromColumn];
    }

    /**
     * 分割したElliot列の、表示文字に依存しないオブジェクト名用キーを返す。
     */
    static string elliotColumnKey(const int fromColumn) {
        string keys[] = {"Direction", "MainWave", "SubWave", "OriginalWave", "Confirmed",
            "Added", "PreviousSub", "Fibonacci", "Pips", "Price", "ParentFibonacci", "JpyPips"};
        if (fromColumn < 0 || fromColumn >= ArraySize(keys)) {
            return "";
        }

        return keys[fromColumn];
    }

    /**
     * 短縮した波動見出しの正式名称と記号の意味を返す。
     */
    static string elliotColumnTooltip(const int fromColumn) {
        string descriptions[] = {"波動方向：▲ 上昇／▼ 下降", "主波", "副次波", "元波：再分析前の主波",
            "確定状態：確定／未確定", "補完状態：★ 補完ポイント", "前推進波の副次波",
            "F：リトレースメント／FE：エクスパンション", "値幅（pips）", "ポイント価格",
            "同じ時間足の親区間のF/FE。親1は対象外、基準不足は?。",
            "JPY換算pips（1pip=0.01円）。換算レート・取得時刻は各値のツールチップに表示。"};
        if (fromColumn < 0 || fromColumn >= ArraySize(descriptions)) {
            return "";
        }

        return descriptions[fromColumn];
    }

    /**
     * 基本列のセル説明に使う項目名を取得する。
     */
    static string cellName(const int fromColumn) {
        string names[] = {"波動方向", "主波", "副次波", "元波（再分析前の主波）", "確定状態",
            "補完状態", "前推進波の副次波", "F／FE", "値幅（pips）", "ポイント価格"};
        if (fromColumn < 0 || fromColumn >= ArraySize(names)) {
            return "";
        }

        return names[fromColumn];
    }
};

#endif

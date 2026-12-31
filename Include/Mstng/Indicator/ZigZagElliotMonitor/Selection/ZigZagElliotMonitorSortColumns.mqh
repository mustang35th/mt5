//+------------------------------------------------------------------+
//|                               ZigZagElliotMonitorSortColumns.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_MONITOR_SORT_COLUMNS_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_MONITOR_SORT_COLUMNS_MQH

/**
 * 監視一覧の列位置とコンボの選択値。方向列の2はソート対象外。
 */
enum ZigZagElliotMonitorSortColumn {
    monitorSortSymbol = 0,
    monitorSortJudgment = 1,
    monitorSortLongMedium = 3,
    monitorSortMediumShort = 4,
    monitorSortLastEntry = 5
};

/**
 * 一覧と判定内訳で共有する並び順の選択肢と初期方向。
 */
class ZigZagElliotMonitorSortColumns {
public:
    /**
     * 並び順コンボの表示名を返す。未対応の列は空文字を返す。
     */
    static string label(const int fromColumn) {
        switch (fromColumn) {
            case monitorSortSymbol: return "通貨名";
            case monitorSortJudgment: return "判定";
            case monitorSortLongMedium: return "長中期順位差";
            case monitorSortMediumShort: return "中短期順位差";
            case monitorSortLastEntry: return "直近成立時刻";
        }

        return "";
    }

    /**
     * 内訳のSP列は直近成立時刻の列位置を使うためクリック対象から除く。
     */
    static bool isSelectable(const int fromColumn, const bool fromDetailView = false) {
        return (!fromDetailView || fromColumn != monitorSortLastEntry) && label(fromColumn) != "";
    }

    /**
     * 通貨名と判定は昇順、順位差と直近成立時刻は降順で開始する。
     */
    static bool initialAscending(const int fromColumn) {
        return fromColumn == monitorSortSymbol || fromColumn == monitorSortJudgment;
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_MONITOR_SORT_COLUMNS_MQH

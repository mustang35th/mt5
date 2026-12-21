//+------------------------------------------------------------------+
//|                                        MonitorRowUpdateState.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_MONITOR_ROW_UPDATE_STATE_MQH
#define MSTNG_MONITOR_ROW_UPDATE_STATE_MQH

#include <Mstng\Draw\Monitor\ZigZagElliotMonitorLayout.mqh>

/**
 * 対象M1・レイアウト・各行の通貨と確認状態から一覧の再描画範囲を決める。
 */
class MonitorRowUpdateState {
public:
    /**
     * 画面の破棄時に以前の配置と行情報を解放する。
     */
    void reset() {
        ArrayResize(this.rowSymbols, 0);
        ArrayResize(this.rowActive, 0);
        this.rowTargetBarTime = 0;
        this.rowLayoutKey = "";
        this.previousCount = 0;
        this.cacheReady = false;
        this.forceRows = true;
    }

    /**
     * 更新前の行数を保持し、サイズ変更に失敗した場合は全行を描画する。
     */
    void begin(const ZigZagElliotMonitorLayout &fromLayout, const bool fromDetailView,
            const datetime fromTargetBarTime, const bool fromForceRows) {
        string layoutKey = StringFormat("%d|%d|%d|%d|%d|%d", fromLayout.panelLeft, fromLayout.panelWidth,
            fromLayout.rowsTop, fromLayout.rowHeight, fromLayout.bodyFontSize, (int)fromDetailView);
        layoutKey += "|" + IntegerToString((int)TerminalInfoInteger(TERMINAL_SCREEN_DPI));
        this.forceRows = fromForceRows || this.rowTargetBarTime != fromTargetBarTime
            || this.rowLayoutKey != layoutKey;
        this.previousCount = ArraySize(this.rowSymbols);
        this.cacheReady = ArrayResize(this.rowSymbols, fromLayout.visibleRowCount) == fromLayout.visibleRowCount
            && ArrayResize(this.rowActive, fromLayout.visibleRowCount) == fromLayout.visibleRowCount;

        this.rowTargetBarTime = fromTargetBarTime;
        this.rowLayoutKey = layoutKey;
    }

    /**
     * 通貨の移動や確認状態の切替も再描画対象に含める。
     */
    bool needsDraw(const int fromIndex, const string fromSymbol, const bool fromActive, const bool fromDirty) const {
        return this.forceRows || !this.cacheReady || fromIndex >= this.previousCount || fromDirty
            || this.rowSymbols[fromIndex] != fromSymbol || this.rowActive[fromIndex] != fromActive;
    }

    /**
     * 描画した位置に対応する通貨と確認状態を記録する。
     */
    void remember(const int fromIndex, const string fromSymbol, const bool fromActive) {
        if (this.cacheReady) {
            this.rowSymbols[fromIndex] = fromSymbol;
            this.rowActive[fromIndex] = fromActive;
        }
    }

private:
    /** 各可視行へ最後に描画した通貨名。並べ替えによる移動を検出する。 */
    string rowSymbols[];

    /** 各可視行へ最後に描画した確認中状態。 */
    bool rowActive[];

    /** 最後に行へ反映した対象M1時刻。 */
    datetime rowTargetBarTime;

    /** 最後に行へ反映した位置・幅・文字サイズ・表示モード・DPI。 */
    string rowLayoutKey;

    /** 更新前の行数。 */
    int previousCount;

    /** 行の記録領域を確保できた場合true。 */
    bool cacheReady;

    /** 全行を描画する場合true。 */
    bool forceRows;
};

#endif // MSTNG_MONITOR_ROW_UPDATE_STATE_MQH

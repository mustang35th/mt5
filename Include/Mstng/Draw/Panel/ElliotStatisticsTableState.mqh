//+------------------------------------------------------------------+
//|                                   ElliotStatisticsTableState.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_STATISTICS_TABLE_STATE_MQH
#define MSTNG_ELLIOT_STATISTICS_TABLE_STATE_MQH

#include <Mstng\Draw\Panel\ElliotPanelControls.mqh>
#include <Mstng\Draw\Panel\ElliotPanelData.mqh>
#include <Mstng\Draw\Panel\ElliotPanelLayout.mqh>

/**
 * 親波・副次波の値の更新と、固定セルの再利用を別々に判定する。
 */
class ElliotStatisticsTableState {
public:
    /**
     * 値を残したまま配置だけを無効にする。
     */
    void invalidateLayout() {
        this.cachedDpi = 0;
    }

    /**
     * 銘柄または集計時間足の変更時は両表の値を更新する。
     */
    bool valuesChanged(const string fromSymbol, const ENUM_TIMEFRAMES fromFrame) const {
        return this.cachedSymbol != fromSymbol || this.cachedFrame != fromFrame;
    }

    /**
     * 親番号だけが変わったときは副次波の値だけを更新する。
     */
    bool parentChanged(const int fromParent) const {
        return this.cachedParent != fromParent;
    }

    /**
     * 値の一致を確認した後で配置と描画の成功を照合する。
     */
    bool matchesLayout(const ElliotPanelLayout &fromLayout, const int fromDpi) const {
        return fromDpi > 0 && this.cachedDpi == fromDpi && this.cachedCompact == fromLayout.compact
            && this.cachedLeft == fromLayout.contentLeft && this.cachedTop == fromLayout.statisticsTop
            && this.cachedWidth == fromLayout.contentWidth;
    }

    /**
     * 描画に失敗した場合も作成済みの値は保持し、次回に固定セルを再描画する。
     */
    void remember(const ElliotPanelData &fromData, const ElliotPanelLayout &fromLayout,
            const ElliotPanelControls &fromControls, const int fromDpi, const bool fromSucceeded) {
        this.cachedSymbol = fromData.symbolName;
        this.cachedFrame = fromControls.statisticsTimeFrame;
        this.cachedParent = fromControls.statisticsParent;
        this.cachedLeft = fromLayout.contentLeft;
        this.cachedTop = fromLayout.statisticsTop;
        this.cachedWidth = fromLayout.contentWidth;
        this.cachedCompact = fromLayout.compact;
        this.cachedDpi = 0;
        if (fromSucceeded) {
            this.cachedDpi = fromDpi;
        }
    }

private:
    /** 表示文字列を作成した銘柄。 */
    string cachedSymbol;

    /** 統計の集計時間足。 */
    ENUM_TIMEFRAMES cachedFrame;

    /** 副次波の親番号。 */
    int cachedParent;

    /** 直近の固定表の左端。 */
    int cachedLeft;

    /** 直近の統計領域の上端。 */
    int cachedTop;

    /** 直近の統計領域の幅。 */
    int cachedWidth;

    /** 直近の固定表がコンパクト表示の場合true。 */
    bool cachedCompact;

    /** 直近の固定表を描画したDPI。再利用できない場合は0。 */
    int cachedDpi;
};

#endif // MSTNG_ELLIOT_STATISTICS_TABLE_STATE_MQH

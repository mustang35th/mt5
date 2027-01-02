//+------------------------------------------------------------------+
//|                                      ElliotPanelColumnLayout.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PANEL_COLUMN_LAYOUT_MQH
#define MSTNG_ELLIOT_PANEL_COLUMN_LAYOUT_MQH

/**
 * 波動パネルの幅上限と時間足一覧の列位置を決定する。
 * 値動きの列位置は保持し、表示に使う幅だけをゼロにする。
 */
class ElliotPanelColumnLayout {
public:
    /**
     * 選択した表示モードの最大幅を返す。
     */
    static int maximumWidth(const bool fromCompact) {
        if (fromCompact) {
            return 648;
        }

        return 1044;
    }

    /**
     * GMMAと親波の幅を先に確保し、残りをElliotに割り当てる。
     */
    static void calculate(const int fromContentWidth, const bool fromCompact,
            int &fromXs[], int &fromWidths[], int &fromGmmaXs[], int &fromGmmaWidths[],
            int &fromParentXs[], int &fromParentWidths[]) {
        fromWidths[0] = 32;
        fromWidths[1] = 48;
        fromWidths[2] = 44;
        fromWidths[3] = 0;
        fromGmmaWidths[0] = 56;
        fromGmmaWidths[1] = 56;
        fromParentWidths[0] = 56;
        fromParentWidths[1] = 88;
        fromParentWidths[2] = 72;
        if (fromCompact) {
            fromGmmaWidths[0] = 40;
            fromGmmaWidths[1] = 40;
            fromParentWidths[1] = 0;
            fromParentWidths[2] = 82;
        }

        int left = 0;
        for (int i = 0; i < 4; i++) {
            fromXs[i] = left;
            left += fromWidths[i];
        }

        for (int i = 0; i < 2; i++) {
            fromGmmaXs[i] = left;
            left += fromGmmaWidths[i];
        }

        int right = fromContentWidth;
        for (int i = 2; i >= 0; i--) {
            right -= fromParentWidths[i];
            fromParentXs[i] = right;
        }

        fromXs[4] = left;
        fromWidths[4] = right - left;
    }
};

#endif // MSTNG_ELLIOT_PANEL_COLUMN_LAYOUT_MQH

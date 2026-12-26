//+------------------------------------------------------------------+
//|                                      ElliotPanelRowSelection.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PANEL_ROW_SELECTION_MQH
#define MSTNG_ELLIOT_PANEL_ROW_SELECTION_MQH

#include <Mstng\Draw\Panel\ElliotPanelData.mqh>
#include <Mstng\Draw\Panel\ElliotPanelObjectName.mqh>

/**
 * 波動パネルでクリックされた行と表示切替後の選択行を決める。
 */
class ElliotPanelRowSelection {
public:
    /**
     * 行に属するオブジェクトの時間足を返す。行以外なら未選択とする。
     */
    static int clickedFrame(const ElliotPanelData &fromData, const string fromPrefix, const string fromName,
            const int fromVisibleRows = 8) {
        int count = MathMin(rowCount(fromData), fromVisibleRows);
        for (int i = 0; i < count; i++) {
            string rowPrefix = ElliotPanelObjectName::rowPrefix(fromPrefix, fromData.frames[i].timeFrame);
            if (StringFind(fromName, rowPrefix) == 0) {
                return fromData.frames[i].timeFrame;
            }
        }

        return -1;
    }

    /**
     * 切替先に同じ時間足がなければM5、さらに無ければ最後の行を選択する。
     */
    static int resolveSelectedIndex(const ElliotPanelData &fromData, const int fromSelected,
            const int fromVisibleRows = 8) {
        int count = MathMin(rowCount(fromData), fromVisibleRows);
        int fallbackIndex = count - 1;
        for (int i = 0; i < count; i++) {
            if (fromData.frames[i].timeFrame == fromSelected) {
                return i;
            }

            if (fromData.frames[i].timeFrame == PERIOD_M5) {
                fallbackIndex = i;
            }
        }

        return fallbackIndex;
    }

private:
    /**
     * 表示データの固定配列内に対象行を制限する。
     */
    static int rowCount(const ElliotPanelData &fromData) {
        return MathMax(0, MathMin(8, fromData.rowCount));
    }
};

#endif // MSTNG_ELLIOT_PANEL_ROW_SELECTION_MQH

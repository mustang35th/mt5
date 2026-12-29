//+------------------------------------------------------------------+
//|                                   M5ObservationSelectionLine.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_SELECTION_LINE_MQH
#define MSTNG_M5_OBSERVATION_SELECTION_LINE_MQH

#include <Mstng\Draw\Observation\M5ObservationBarTarget.mqh>

/**
 * 保存波動パネルで選択したローソク足をメインチャートの縦線1本で示す。
 * 所有世代の接頭辞を使い、状態欄とは独立して管理する。
 */
class M5ObservationSelectionLine {
public:
    /**
     * 選択していない状態から開始する。
     */
    M5ObservationSelectionLine() {
        this.drawnBar = 0;
    }

    /**
     * 選択した足が変わったときだけ縦線を作成・移動・削除する。
     * @return チャートの更新が必要な場合true。
     */
    bool sync(const string fromPrefix, const ENUM_TIMEFRAMES fromPeriod, const datetime fromTime) {
        if (fromPrefix == "") {
            return false;
        }

        datetime bar = 0;
        if (fromTime > 0) {
            bar = M5ObservationBarTarget::targetTime(fromPeriod, fromTime);
        }

        if (bar == this.drawnBar) {
            return false;
        }

        string name = fromPrefix + "Selection";
        if (bar == 0) {
            if (!ObjectDelete(0, name)) {
                return false;
            }
        } else if (this.drawnBar == 0) {
            if (!this.createLine(name, bar)) {
                return false;
            }
        } else if (!ObjectMove(0, name, 0, bar, 0.0)) {
            return false;
        }

        this.drawnBar = bar;

        return true;
    }

    /**
     * 日時欄には選択線と同じ足の開始時刻を渡す。
     */
    datetime getDrawnBar() { return this.drawnBar; }

    /**
     * 選択中の手動削除だけを次回の再作成対象にする。
     */
    bool noticeDeletion(const string fromPrefix, const string fromName) {
        if (this.drawnBar <= 0 || fromName != fromPrefix + "Selection") {
            return false;
        }

        this.drawnBar = 0;

        return true;
    }

private:
    /** 縦線を反映した足の開始時刻。未選択は0。 */
    datetime drawnBar;

    /**
     * 背面の黄色い点線として表示し、他のサブウィンドウには延長しない。
     */
    bool createLine(const string fromName, const datetime fromBar) {
        if (!ObjectCreate(0, fromName, OBJ_VLINE, 0, fromBar, 0.0)) {
            return false;
        }

        if (!ObjectSetInteger(0, fromName, OBJPROP_COLOR, clrYellow)
                || !ObjectSetInteger(0, fromName, OBJPROP_STYLE, STYLE_DOT)
                || !ObjectSetInteger(0, fromName, OBJPROP_WIDTH, 1)
                || !ObjectSetInteger(0, fromName, OBJPROP_RAY, false)
                || !ObjectSetInteger(0, fromName, OBJPROP_BACK, true)
                || !ObjectSetInteger(0, fromName, OBJPROP_SELECTABLE, false)
                || !ObjectSetInteger(0, fromName, OBJPROP_HIDDEN, true)
                || !ObjectSetString(0, fromName, OBJPROP_TOOLTIP, "\n")) {
            ObjectDelete(0, fromName);

            return false;
        }

        return true;
    }
};

#endif // MSTNG_M5_OBSERVATION_SELECTION_LINE_MQH

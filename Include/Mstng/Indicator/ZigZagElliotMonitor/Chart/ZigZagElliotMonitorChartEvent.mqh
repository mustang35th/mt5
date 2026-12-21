//+------------------------------------------------------------------+
//|                                ZigZagElliotMonitorChartEvent.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_MONITOR_CHART_EVENT_MQH
#define MSTNG_ZIGZAG_ELLIOT_MONITOR_CHART_EVENT_MQH

#include <Mstng\Draw\Monitor\DrawZigZagElliotMonitor.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Scan\ZigZagElliotMonitorTarget.mqh>

/**
 * チャートイベントを受けて監視側で実行する操作。
 */
enum ZigZagElliotMonitorChartAction {
    ZIGZAG_MONITOR_ACTION_NONE = 0,
    ZIGZAG_MONITOR_ACTION_TARGET = 1,
    ZIGZAG_MONITOR_ACTION_REFRESH = 2,
    ZIGZAG_MONITOR_ACTION_RESIZE = 3,
    ZIGZAG_MONITOR_ACTION_MONITOR = 4,
    ZIGZAG_MONITOR_ACTION_AUTO = 5,
    ZIGZAG_MONITOR_ACTION_MANUAL = 6
};

/**
 * コンボボックスを優先してイベントを振り分け、背面のボタンへの伝播を防ぐ。
 */
class ZigZagElliotMonitorChartEvent {
public:
    /**
     * 表示側のイベントを処理し、監視側で必要な操作を1つ返す。
     * @param fromSelectedTarget 現在の監視対象。選択変更時は新しい対象を受け取る。
     */
    static ZigZagElliotMonitorChartAction resolve(DrawZigZagElliotMonitor &fromView, const int fromId,
            const string fromObjectName, const long fromLongParam, const double fromDoubleParam,
            ENUM_ZIGZAG_MONITOR_TARGET &fromSelectedTarget) {
        bool sortChanged = false;
        bool targetChanged = false;
        if (fromView.handleControlEvent(fromId, fromLongParam, fromDoubleParam,
                fromObjectName, sortChanged, targetChanged, fromSelectedTarget)) {
            if (targetChanged) {
                return ZIGZAG_MONITOR_ACTION_TARGET;
            }

            if (sortChanged) {
                return ZIGZAG_MONITOR_ACTION_REFRESH;
            }

            return ZIGZAG_MONITOR_ACTION_NONE;
        }

        if (fromId == CHARTEVENT_CHART_CHANGE) {
            return ZIGZAG_MONITOR_ACTION_RESIZE;
        }

        if (fromId != CHARTEVENT_OBJECT_CLICK) {
            return ZIGZAG_MONITOR_ACTION_NONE;
        }

        if (fromObjectName == fromView.getMonitorButtonName()) {
            return ZIGZAG_MONITOR_ACTION_MONITOR;
        }

        if (fromObjectName == fromView.getAutoButtonName()) {
            return ZIGZAG_MONITOR_ACTION_AUTO;
        }

        if (fromView.handleViewClick(fromObjectName) || fromView.handleSortClick(fromObjectName)) {
            return ZIGZAG_MONITOR_ACTION_REFRESH;
        }

        return ZIGZAG_MONITOR_ACTION_MANUAL;
    }
};

#endif // MSTNG_ZIGZAG_ELLIOT_MONITOR_CHART_EVENT_MQH

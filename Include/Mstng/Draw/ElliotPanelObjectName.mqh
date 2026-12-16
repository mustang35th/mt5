//+------------------------------------------------------------------+
//|                                        ElliotPanelObjectName.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PANEL_OBJECT_NAME_MQH
#define MSTNG_ELLIOT_PANEL_OBJECT_NAME_MQH

/**
 * 波動パネルの描画・クリック判定・欠落確認で使用するオブジェクト名を生成する。
 */
class ElliotPanelObjectName {
public:
    /**
     * 表示世代の接頭辞と時間足から行の接頭辞を生成する。
     */
    static string rowPrefix(const string fromPrefix, const int fromTimeFrame) {
        return fromPrefix + "Row" + IntegerToString(fromTimeFrame) + "-";
    }
};

#endif

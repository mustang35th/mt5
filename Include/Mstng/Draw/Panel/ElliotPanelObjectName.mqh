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
     * 通常版のインスタンスごとに、描画と削除で共有する接頭辞を生成する。
     */
    static string createPrefix(const long fromInstanceId) {
        return ownerPrefix() + IntegerToString(fromInstanceId) + "-";
    }

    /**
     * 通常版のパネル名（ZzePanel-数値-要素名）だけを識別する。
     */
    static bool isPanelObjectName(const string fromName) {
        string prefix = ownerPrefix();
        if (StringFind(fromName, prefix) != 0) {
            return false;
        }

        int start = StringLen(prefix);
        int separator = StringFind(fromName, "-", start);
        if (separator <= start || separator >= StringLen(fromName) - 1) {
            return false;
        }

        for (int i = start; i < separator; i++) {
            ushort character = StringGetCharacter(fromName, i);
            if (character < '0' || character > '9') {
                return false;
            }
        }

        return true;
    }

    /**
     * 表示世代の接頭辞と時間足から行の接頭辞を生成する。
     */
    static string rowPrefix(const string fromPrefix, const int fromTimeFrame) {
        return fromPrefix + "Row" + IntegerToString(fromTimeFrame) + "-";
    }

private:
    /**
     * 通常版の波動パネルに共通する接頭辞を返す。
     */
    static string ownerPrefix() {
        return "ZzePanel-";
    }
};

#endif

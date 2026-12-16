//+------------------------------------------------------------------+
//|                                  ElliotPanelCorrectionFilter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_PANEL_CORRECTION_FILTER_MQH
#define MSTNG_DRAW_ELLIOT_PANEL_CORRECTION_FILTER_MQH

#include <Mstng\Common\ElliotCorrectionState.mqh>

/** 全件、補正成功、対象時間足別の補正成功の順に並ぶ移動条件。 */
const int ELLIOT_PANEL_CORRECTION_FILTERS[] = {0, -1, PERIOD_D1, PERIOD_H4, PERIOD_H1, PERIOD_M15};

/**
 * 保存観測の移動条件と表示名を、ボタン操作・描画・前後検索で共有する。
 */
class ElliotPanelCorrectionFilter {
public:
    /**
     * 選択肢の件数を返す。
     */
    static int count() {
        return ArraySize(ELLIOT_PANEL_CORRECTION_FILTERS);
    }

    /**
     * 選択位置から移動条件を取得する。範囲外は全件に戻す。
     */
    static int valueAt(const int fromIndex) {
        if (fromIndex < 0 || fromIndex >= count()) {
            return 0;
        }

        return ELLIOT_PANEL_CORRECTION_FILTERS[fromIndex];
    }

    /**
     * 狭いパネルでは一覧を開かず順送りする。
     */
    static bool isCompact(const int fromWidth) {
        return fromWidth < 320;
    }

    /**
     * 移動条件に対応する通常名または短縮名を返す。
     */
    static string label(const int fromIndex, const bool fromShort) {
        int filter = valueAt(fromIndex);
        if (filter == 0) {
            return "全件";
        }

        if (filter == -1) {
            if (fromShort) {
                return "成功";
            }

            return "補正成功";
        }

        string name = StringSubstr(EnumToString((ENUM_TIMEFRAMES)filter), StringLen("PERIOD_"));
        if (!fromShort) {
            name += "補正";
        }

        return name;
    }

    /**
     * 順送りの説明に使う選択順を返す。
     */
    static string orderText() {
        string result = "";
        for (int i = 0; i < count(); i++) {
            if (i > 0) {
                result += "、";
            }

            result += label(i, valueAt(i) > 0);
        }

        return result;
    }

    /**
     * 補正条件に該当する保存観測か判定する。
     */
    static bool matches(const int fromFilter, const string fromState, const int fromTimeFrame) {
        return fromFilter == 0 || (fromState == ElliotCorrectionState::APPLIED && (fromFilter < 0 || fromTimeFrame == fromFilter));
    }
};

#endif // MSTNG_DRAW_ELLIOT_PANEL_CORRECTION_FILTER_MQH

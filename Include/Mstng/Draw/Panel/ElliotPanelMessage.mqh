//+------------------------------------------------------------------+
//|                                           ElliotPanelMessage.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_PANEL_MESSAGE_MQH
#define MSTNG_DRAW_ELLIOT_PANEL_MESSAGE_MQH

#include <Mstng\Draw\Panel\ElliotPanelControls.mqh>
#include <Mstng\Draw\Panel\ElliotPanelLayout.mqh>

/**
 * 波動パネルの表示状態と操作条件に応じた案内文を作成する。
 */
class ElliotPanelMessage {
public:
    /**
     * 一覧を表示できない場合はデータの状態を優先し、行があるときだけ拡大を案内する。
     */
    static string getMessage(const string fromStatus, const int fromRowCount) {
        if (fromRowCount > 0) {
            return "一覧を見るにはチャートを広げてください。";
        }

        if (StringLen(fromStatus) == 0) {
            return "分析結果を待っています。";
        }

        return fromStatus;
    }

    /**
     * 表示できない統計・詳細の案内を優先し、保存・比較表示中に自動復帰の秒数を付ける。
     */
    static string getHint(const string fromHint, const ElliotPanelLayout &fromLayout,
            const ElliotPanelControls &fromControls, const int fromAutoReturnSeconds) {
        string hint = fromHint;
        if (fromControls.statisticsExpanded && !fromLayout.showStatistics) {
            hint = "値幅統計を見るにはチャートを広げるか、サブウィンドウを縮めてください。";
        } else if (fromControls.expanded && !fromLayout.showDetails) {
            hint = "詳細を見るにはチャートを広げるか、サブウィンドウを縮めてください。";
        } else if (StringLen(hint) == 0) {
            hint = "行をクリックして時間足を選択 / 詳細ボタンで展開・折り畳み";
        }

        if (fromControls.savedMode && fromAutoReturnSeconds > 0) {
            hint += " / " + IntegerToString(fromAutoReturnSeconds) + "秒無操作で現在へ戻ります";
        } else if (fromControls.liveAnalysisMode != ELLIOT_PANEL_ANALYSIS_CURRENT && fromAutoReturnSeconds > 0) {
            hint += " / " + IntegerToString(fromAutoReturnSeconds) + "秒無操作で最新へ戻ります";
        }

        return hint;
    }
};

#endif // MSTNG_DRAW_ELLIOT_PANEL_MESSAGE_MQH

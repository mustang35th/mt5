//+------------------------------------------------------------------+
//|                                           ElliotPanelMessage.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_PANEL_MESSAGE_MQH
#define MSTNG_DRAW_ELLIOT_PANEL_MESSAGE_MQH

#include <Mstng\Draw\Panel\ElliotPanelControls.mqh>
#include <Mstng\Draw\Panel\ElliotPanelData.mqh>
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
     * 元波動と補正後の操作説明に同じ判定理由を使い、比較不可時は利用条件を示す。
     */
    static string getComparisonTooltip(const bool fromOriginal, const ElliotPanelComparisonData &fromLive) {
        if (!fromLive.available) {
            string label = "補正後";
            if (fromOriginal) {
                label = "元";
            }

            return "「" + label + "」は現在使えません。\n" + fromLive.reason
                + "\n補正前後の情報が揃った判定で使えます。";
        }

        if (fromOriginal) {
            return "補正前の波動をパネルとチャートに表示します。\n「補正後」と同じ判定時点の情報です。";
        }

        return "売買方向を補正した波動をパネルとチャートに表示します。\n" + fromLive.reason
            + "\n補正されても、エントリー条件が成立したとは限りません。";
    }

    /**
     * 自動表示と手動比較のどちらにいるかに応じて「最新へ」を説明する。
     */
    static string getLatestTooltip(const bool fromAutomatic) {
        if (fromAutomatic) {
            return "すでに最新の足を表示しています。補正が成立した足は補正後を優先します。\n「元」「補正後」の表示中に戻るためのボタンです。";
        }

        return "比較表示を終了し、現在の足の表示に戻ります。補正が成立した足は補正後を優先します。";
    }

    /**
     * 保存比較が現在の判定に影響しないことと、切替できない場合の理由を伝える。
     */
    static string getSavedComparisonTooltip(const ElliotPanelComparisonData &fromSaved) {
        if (!fromSaved.available) {
            return "切り替えできません。\n" + fromSaved.reason;
        }

        return "保存時の補正後の波動を表示します。現在の判定・チャート線は変更しません。\n" + fromSaved.reason;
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
        } else if (fromControls.isManualComparison() && fromAutoReturnSeconds > 0) {
            hint += " / " + IntegerToString(fromAutoReturnSeconds) + "秒無操作で最新へ戻ります";
        }

        return hint;
    }
};

#endif // MSTNG_DRAW_ELLIOT_PANEL_MESSAGE_MQH

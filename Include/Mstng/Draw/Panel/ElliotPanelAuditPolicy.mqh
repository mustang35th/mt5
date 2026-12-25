//+------------------------------------------------------------------+
//|                                       ElliotPanelAuditPolicy.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PANEL_AUDIT_POLICY_MQH
#define MSTNG_ELLIOT_PANEL_AUDIT_POLICY_MQH

#include <Mstng\Draw\Cache\DrawObjectAuditSettings.mqh>

/**
 * 同じ世代・寸法の波動パネルで、通常の存在確認間隔に加える時間を決める。
 * 背景は描画順を保つ専用の確認処理に任せる。
 */
class ElliotPanelAuditPolicy {
public:
    /**
     * ヘッダーの主要項目だけ通常の文字・表より早く再確認する。
     */
    static int labelDelayMs(const string fromKey) {
        if (fromKey == "Time" || fromKey == "Title" || fromKey == "Metadata") {
            return drawAuditPanelHeaderMs;
        }

        return drawAuditPanelLabelMs;
    }

    /**
     * 操作ボタンの追加間隔を返す。
     */
    static int buttonDelayMs() {
        return drawAuditPanelButtonMs;
    }
};

#endif // MSTNG_ELLIOT_PANEL_AUDIT_POLICY_MQH

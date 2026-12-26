//+------------------------------------------------------------------+
//|                                         ElliotPanelDeletions.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PANEL_DELETIONS_MQH
#define MSTNG_ELLIOT_PANEL_DELETIONS_MQH

#include <Mstng\Draw\Cache\DrawAuditBudget.mqh>
#include <Mstng\Draw\Cache\DrawChartObjectRegistry.mqh>
#include <Mstng\Draw\Cache\DrawObjectAuditSettings.mqh>
#include <Mstng\Draw\Panel\ElliotPanelGeneration.mqh>

/**
 * 通常版の削除通知を名前ごとにまとめ、世代交代で同じ名前を再利用した要素を復旧対象から外す。
 */
class ElliotPanelDeletions {
public:
    /**
     * 同じ名前の通知は一度だけ保留する。確保できない場合は呼出側で復旧する。
     */
    bool add(const string fromName) {
        int count = ArraySize(this.names);
        for (int i = 0; i < count; i++) {
            if (this.names[i] == fromName) {
                return true;
            }
        }

        if (ArrayResize(this.names, count + 1, 32) != count + 1) {
            return false;
        }

        this.names[count] = fromName;

        return true;
    }

    /**
     * 現行世代に未確認の通知がある場合true。
     */
    bool isPending() const { return ArraySize(this.names) > 0; }

    /**
     * 表示終了または世代交代で不要になった通知を破棄する。
     */
    void clear() {
        ArrayFree(this.names);
    }

    /**
     * 実際に欠けた文字・ボタンだけを無効化し、背景の欠落時は表示順ごと復旧する。
     * @return 今回の照合で再描画が必要になった場合true。
     */
    bool checkMissing(const long fromChartId, DrawChartObjectRegistry *fromObjects,
            ElliotPanelGeneration &fromGeneration) {
        if (fromGeneration.needsFront()) {
            this.clear();

            return true;
        }

        bool missing = false;
        ulong started = GetMicrosecondCount();
        int count = ArraySize(this.names);
        int checkedCount = 0;
        while (checkedCount < count) {
            // 最低1件は進め、タイマー外の操作でも同期照会を一度に集中させない。
            if (checkedCount > 0 && (GetMicrosecondCount() - started >= drawAuditBudgetUs
                    || !this.budget.allow(GetTickCount64()))) {
                break;
            }

            string name = this.names[checkedCount++];
            if (!fromObjects.containsName(name) || DrawAuditBudget::find(fromChartId, name, true) >= 0) {
                continue;
            }

            if (StringFind(name, "Background") >= 0) {
                fromGeneration.requestFront();
                this.clear();

                return true;
            }

            fromObjects.invalidateObject(name);
            missing = true;
        }

        ArrayRemove(this.names, 0, checkedCount);

        return missing;
    }

private:
    /** 受信順の未確認オブジェクト名。 */
    string names[];

    /** 同一タイマーの他の照合と共有する確認時間の上限。 */
    DrawAuditBudget budget;
};

#endif // MSTNG_ELLIOT_PANEL_DELETIONS_MQH

//+------------------------------------------------------------------+
//|                                       ZigZagElliotListPanels.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_ZIG_ZAG_ELLIOT_LIST_PANELS_MQH
#define MSTNG_ZZE_ZIG_ZAG_ELLIOT_LIST_PANELS_MQH

#include <Mstng\Draw\Summary\DrawAlignedElliotAllList.mqh>
#include <Mstng\Elliot\ElliotListSortType.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * List版の描画パネルの設定と所有期間を管理する。
 */
class ZigZagElliotListPanels {
public:
    /** BUY、SELL別一覧描画。 */
    DrawAlignedElliotAllList *drawer;

    /** 独立2段表示で使用するH1一覧描画。 */
    DrawAlignedElliotAllList *h1Drawer;

    /** M15の全一致以外の3分類で使用する追加一覧描画。 */
    DrawAlignedElliotAllList *m15Drawers[3];

    /**
     * 部分初期化時にも解放できるように全パネルを未生成にする。
     */
    ZigZagElliotListPanels() {
        this.drawer = NULL;
        this.h1Drawer = NULL;

        for (int i = 0; i < ArraySize(this.m15Drawers); i++) {
            this.m15Drawers[i] = NULL;
        }
    }

    /**
     * 表示モードに応じて標準、独立H1、M15グループのパネルを用意する。
     */
    bool initialize(
        const ElliotListSortType fromSortType,
        const bool fromIndependent,
        const bool fromM15Groups,
        Logger &fromLogger
    ) {
        int drawerInstanceIndex = 0;

        if (fromIndependent) {
            drawerInstanceIndex = 1;
        }

        this.drawer = new DrawAlignedElliotAllList(
            0,
            drawerInstanceIndex,
            fromSortType
        );

        if (this.drawer == NULL) {
            fromLogger.error(__FUNCTION__, "failed to create list drawer");

            return false;
        }

        if (fromIndependent) {
            this.h1Drawer = new DrawAlignedElliotAllList(
                0,
                0,
                ELLIOT_LIST_SORT_H1_D1_ENTRY
            );

            if (this.h1Drawer == NULL) {
                fromLogger.error(
                    __FUNCTION__,
                    "failed to create H1 list drawer"
                );

                return false;
            }

            this.h1Drawer.setMinimumPanelWidth(900);
            this.h1Drawer.setSectionTitle("H1 ENVIRONMENT");
            this.h1Drawer.setEntryLegendEnabled(false);
            this.h1Drawer.setH1RunnerUpEnabled(false);
            this.drawer.setMinimumPanelWidth(900);
            this.drawer.setSectionTitle("M5 INDEPENDENT");
            this.drawer.setEntryLegendEnabled(false);
        }

        if (fromM15Groups) {
            this.drawer.setM15AlignmentGroup(m15ElliotAlignmentAll);

            for (int i = 0; i < ArraySize(this.m15Drawers); i++) {
                this.m15Drawers[i] = new DrawAlignedElliotAllList(
                    0,
                    i + 1,
                    fromSortType
                );

                if (this.m15Drawers[i] == NULL) {
                    fromLogger.error(
                        __FUNCTION__,
                        "failed to create M15 alignment group drawer"
                    );

                    return false;
                }

                this.m15Drawers[i].setM15AlignmentGroup(
                    (M15ElliotAlignmentGroup)(i + 1),
                    false
                );
            }
        }

        return true;
    }

    /**
     * 生成済みパネルと各パネルのチャートオブジェクトを解放する。
     */
    void destroy() {
        if (this.drawer != NULL) {
            this.drawer.clear();
            delete this.drawer;
            this.drawer = NULL;
        }

        if (this.h1Drawer != NULL) {
            this.h1Drawer.clear();
            delete this.h1Drawer;
            this.h1Drawer = NULL;
        }

        for (int i = 0; i < ArraySize(this.m15Drawers); i++) {
            if (this.m15Drawers[i] != NULL) {
                this.m15Drawers[i].clear();
                delete this.m15Drawers[i];
                this.m15Drawers[i] = NULL;
            }
        }
    }
};

#endif // MSTNG_ZZE_ZIG_ZAG_ELLIOT_LIST_PANELS_MQH

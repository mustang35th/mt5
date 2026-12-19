//+------------------------------------------------------------------+
//|                                       ZigZagElliotListPanels.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_ZIG_ZAG_ELLIOT_LIST_PANELS_MQH
#define MSTNG_ZZE_ZIG_ZAG_ELLIOT_LIST_PANELS_MQH

#include <Mstng\Draw\Summary\DrawAlignedElliotAllList.mqh>
#include <Mstng\Elliot\Decision\ElliotDirectionAlignmentDecision.mqh>
#include <Mstng\Elliot\ElliotAllList.mqh>
#include <Mstng\Elliot\ElliotListSortType.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * List版の描画パネルの設定と所有期間を管理する。
 */
class ZigZagElliotListPanels {
public:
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
        this.h1M5IndependentModeEnabled = fromIndependent;
        this.m15AlignmentGroupsEnabled = fromM15Groups;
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
     * 一覧を上段から順に描画し、全パネルの成否を返す。
     */
    bool draw(ElliotAllList *fromList, datetime fromBarTime, ENUM_TIMEFRAMES fromUpdateTimeFrame,
            ENUM_TIMEFRAMES fromTimeFrame, ElliotDirectionAlignmentDecision *fromDecision,
            ElliotDirectionAlignmentDecision *fromH1Decision, Logger &fromLogger) {
        bool succeeded = true;
        int m5PanelYDistance = 12;

        if (this.h1M5IndependentModeEnabled) {
            if (this.h1Drawer != NULL) {
                this.h1Drawer.setUpdateSchedule(
                    fromUpdateTimeFrame,
                    fromBarTime
                );
            }

            bool h1DrawSucceeded = this.h1Drawer != NULL
                && fromH1Decision != NULL
                && this.h1Drawer.draw(
                    fromList,
                    fromH1Decision,
                    PERIOD_H1,
                    fromDecision,
                    PERIOD_M5
                );

            if (!h1DrawSucceeded) {
                fromLogger.error(
                    __FUNCTION__,
                    "failed to draw independent H1 Elliot list"
                );

                succeeded = false;
            } else {
                m5PanelYDistance += this.h1Drawer.getRenderedHeight() + 8;
            }

            this.drawer.setYDistance(m5PanelYDistance);
        }

        ElliotDirectionAlignmentDecision *overlapDecision = NULL;
        ENUM_TIMEFRAMES overlapTimeFrame = PERIOD_CURRENT;

        if (this.h1M5IndependentModeEnabled) {
            overlapDecision = fromH1Decision;
            overlapTimeFrame = PERIOD_H1;
        }

        this.drawer.setUpdateSchedule(fromUpdateTimeFrame, fromBarTime);

        if (this.m15AlignmentGroupsEnabled) {
            this.drawer.setYDistance(12);
        }

        if (!this.drawer.draw(
            fromList,
            fromDecision,
            fromTimeFrame,
            overlapDecision,
            overlapTimeFrame
        )) {
            fromLogger.error(__FUNCTION__, "failed to draw aligned Elliot list");

            succeeded = false;
        }

        if (this.m15AlignmentGroupsEnabled) {
            int groupPanelYDistance =
                12 + this.drawer.getRenderedHeight() + 8;

            for (int i = 0; i < ArraySize(this.m15Drawers); i++) {
                this.m15Drawers[i].setYDistance(groupPanelYDistance);
                this.m15Drawers[i].setUpdateSchedule(
                    fromUpdateTimeFrame,
                    fromBarTime
                );

                if (!this.m15Drawers[i].draw(
                    fromList,
                    fromDecision,
                    PERIOD_M15
                )) {
                    fromLogger.error(
                        __FUNCTION__,
                        "failed to draw M15 alignment group="
                            + IntegerToString(i + 1)
                    );

                    succeeded = false;
                }

                groupPanelYDistance +=
                    this.m15Drawers[i].getRenderedHeight() + 8;
            }
        }

        return succeeded;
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

private:
    /** BUY、SELL別一覧描画。 */
    DrawAlignedElliotAllList *drawer;

    /** 独立2段表示で使用するH1一覧描画。 */
    DrawAlignedElliotAllList *h1Drawer;

    /** M15の全一致以外の3分類で使用する追加一覧描画。 */
    DrawAlignedElliotAllList *m15Drawers[3];

    /** H1・M5を独立した上下2段で表示する場合true。 */
    bool h1M5IndependentModeEnabled;

    /** M15を方向一致状態別の4段で表示する場合true。 */
    bool m15AlignmentGroupsEnabled;
};

#endif // MSTNG_ZZE_ZIG_ZAG_ELLIOT_LIST_PANELS_MQH

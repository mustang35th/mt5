//+------------------------------------------------------------------+
//|                                       ZigZagElliotListPanels.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_ZIG_ZAG_ELLIOT_LIST_PANELS_MQH
#define MSTNG_ZZE_ZIG_ZAG_ELLIOT_LIST_PANELS_MQH

#include <Mstng\Constant\Constant.mqh>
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
        this.initialPanelCleanupAttempted = false;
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

        this.drawer = this.createDrawer(drawerInstanceIndex, fromSortType, "list", fromLogger);
        if (this.drawer == NULL) {
            return false;
        }

        if (fromIndependent) {
            this.h1Drawer = this.createDrawer(0, ELLIOT_LIST_SORT_H1_D1_ENTRY, "H1 list", fromLogger);
            if (this.h1Drawer == NULL) {
                return false;
            }

            this.configureIndependent(this.h1Drawer, "H1 ENVIRONMENT");
            this.h1Drawer.setH1RunnerUpEnabled(false);
            this.configureIndependent(this.drawer, "M5 INDEPENDENT");
        }

        if (fromM15Groups) {
            this.drawer.setM15AlignmentGroup(m15ElliotAlignmentAll);

            for (int i = 0; i < ArraySize(this.m15Drawers); i++) {
                this.m15Drawers[i] = this.createDrawer(i + 1, fromSortType, "M15 alignment group", fromLogger);
                if (this.m15Drawers[i] == NULL) {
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
        this.cleanupOrphanedPanelObjects(fromLogger);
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
        this.initialPanelCleanupAttempted = false;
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
    /** 初回描画前の旧パネル除去を試行済みの場合true。 */
    bool initialPanelCleanupAttempted;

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

    /**
     * 各一覧の描画インスタンスを生成し、失敗した場合は対象名を記録する。
     */
    DrawAlignedElliotAllList *createDrawer(const int fromIndex, const ElliotListSortType fromSortType,
            const string fromName, Logger &fromLogger) {
        DrawAlignedElliotAllList *panel = new DrawAlignedElliotAllList(0, fromIndex, fromSortType);
        if (panel == NULL) {
            fromLogger.error(__FUNCTION__, "failed to create " + fromName + " drawer");
        }

        return panel;
    }

    /**
     * H1・M5独立表示の幅と凡例をそろえる。
     */
    void configureIndependent(DrawAlignedElliotAllList *fromDrawer, const string fromTitle) {
        fromDrawer.setMinimumPanelWidth(900);
        fromDrawer.setSectionTitle(fromTitle);
        fromDrawer.setEntryLegendEnabled(false);
    }

    /**
     * 初回描画前にチャートへ保存された旧インスタンスの一覧を除去する。
     *
     * 同じ一覧が複数稼働している場合や指標の列挙に失敗した場合は、
     * 他インスタンスの描画を保護するため除去しない。
     */
    void cleanupOrphanedPanelObjects(Logger &fromLogger) {
        if (this.initialPanelCleanupAttempted) {
            return;
        }

        this.initialPanelCleanupAttempted = true;
        ResetLastError();
        int indicatorCount = ChartIndicatorsTotal(0, 0);

        if (GetLastError() != 0 || indicatorCount < 1) {
            return;
        }

        int listIndicatorCount = 0;

        for (int i = 0; i < indicatorCount; i++) {
            ResetLastError();
            string indicatorName = ChartIndicatorName(0, 0, i);

            if (GetLastError() != 0 || indicatorName == "") {
                return;
            }

            if (StringFind(indicatorName, "ZigZag Elliott List ALL ") == 0
                    || indicatorName == "ZigZagElliotList") {
                listIndicatorCount++;
            }
        }

        if (listIndicatorCount != 1) {
            return;
        }

        ResetLastError();
        ObjectsDeleteAll(0, Constant::PREFIX_FIXED + "ZzElList_", 0, -1);
        int cleanupError = GetLastError();

        if (cleanupError != 0) {
            fromLogger.error(
                __FUNCTION__,
                "failed to remove orphaned Elliot list panels error="
                    + IntegerToString(cleanupError)
            );
        }
    }
};

#endif // MSTNG_ZZE_ZIG_ZAG_ELLIOT_LIST_PANELS_MQH

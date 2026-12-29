//+------------------------------------------------------------------+
//|                                            DrawWorkloadGroup.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_WORKLOAD_GROUP_MQH
#define MSTNG_DRAW_WORKLOAD_GROUP_MQH

#include <Mstng\Common\DrawSyncStatistics.mqh>

/**
 * 同期取得の内訳。末尾の件数を集計配列と出力名で共有する。
 */
enum ENUM_DRAW_WORKLOAD_GROUP {
    workloadPanelBack,
    workloadPanelRow,
    workloadPanelOther,
    workloadPanelStats,
    workloadRound,
    workloadTimerLabel,
    workloadDay,
    workloadInfo,
    workloadOther,
    workloadPanelButton,
    workloadPanelHeader,
    workloadPanelLabel,
    workloadAlertMarker,
    workloadEntryLine,
    workloadTooltip,
    workloadCorrectionSql,
    workloadCorrectionApply,
    workloadAllFind,
    workloadWaveAnalysis,
    workloadInitialDraw,
    workloadWaveDraw,
    workloadStrengthUpdate,
    workloadObservationUpdate,
    workloadIdleReuse,
    workloadStatusFind,
    workloadWaveFind,
    workloadZigZagFind,
    workloadAxisFind,
    workloadAuditFind,
    workloadRepairFind,
    workloadAuditPanel,
    workloadAuditStatus,
    workloadAuditWave,
    workloadAuditZigZag,
    workloadAuditAxis,
    workloadAuditOther,
    workloadStrengthOpen,
    workloadStrengthLive,
    workloadStrengthTester,
    workloadStrengthGap,
    workloadStrengthPanel,
    workloadAuditInfo,
    workloadAuditTimerLabel,
    workloadAuditRound,
    workloadTimerTop,
    workloadTimerBehind,
    workloadTimerMinimized,
    workloadTimerUnknown,
    workloadAuditAlert,
    workloadAuditEntry,
    workloadAuditDay,
    workloadWaveFront,
    workloadWaveBackground,
    workloadAlertBuild,
    workloadAlertJpy,
    workloadAlertLookup,
    workloadAlertInsert,
    workloadAlertExtra,
    workloadAlertFrames,
    workloadAlertPoints,
    workloadAlertCorrection,
    workloadAlertCorrectedFrames,
    workloadAlertCorrectedPoints,
    workloadAlertCommit,
    workloadGroupCount
};

/**
 * 既存の計測所有者とオブジェクト名から集計区分を決める。
 */
class DrawWorkloadGroup {
public:
    /**
     * 既存の所有者区分を保ったまま内訳の添字を返す。
     */
    static int findGroup(const int fromOwner, const string fromName) {
        if (fromOwner == syncStatistics) {
            return workloadPanelStats;
        }

        if (fromOwner == syncPanel) {
            return panelGroup(fromName);
        }

        if (fromOwner == syncObservationStatus) {
            return workloadStatusFind;
        }

        if (fromOwner == syncAxis) {
            return workloadAxisFind;
        }

        if (fromOwner != syncWave && fromOwner != syncOther) {
            return -1;
        }

        // 波動以外の処理から照合される線も先に識別する。
        if (StringFind(fromName, "ZigZagLine-") >= 0) {
            return workloadZigZagFind;
        }

        if (fromOwner == syncWave || StringFind(fromName, "WaveObject-") >= 0) {
            return workloadWaveFind;
        }

        return auxiliaryGroup(fromName);
    }

    /**
     * 定期巡回の検索対象を集計グループへ変換する。
     */
    static int auditGroup(const int fromTarget) {
        switch (fromTarget) {
            case workloadPanelBack:
            case workloadPanelRow:
            case workloadPanelOther:
            case workloadPanelStats:
            case workloadPanelButton:
            case workloadPanelHeader:
            case workloadPanelLabel:
                return workloadAuditPanel;
            case workloadAlertMarker: return workloadAuditAlert;
            case workloadEntryLine: return workloadAuditEntry;
            case workloadDay: return workloadAuditDay;
            case workloadInfo: return workloadAuditInfo;
            case workloadTimerLabel: return workloadAuditTimerLabel;
            case workloadRound: return workloadAuditRound;
            case workloadStatusFind: return workloadAuditStatus;
            case workloadWaveFind: return workloadAuditWave;
            case workloadZigZagFind: return workloadAuditZigZag;
            case workloadAxisFind: return workloadAuditAxis;
        }

        return workloadAuditOther;
    }

    /**
     * 定期巡回または個別の復旧を表す検索目的か返す。
     */
    static bool isFindPurpose(const ENUM_DRAW_WORKLOAD_GROUP fromPurpose) {
        return fromPurpose == workloadAuditFind || fromPurpose == workloadRepairFind;
    }

    /**
     * 集計区分に対応する既存のログ項目名を返す。
     */
    static string logName(const int fromGroup) {
        switch (fromGroup) {
            // 同期検索の総数と目的別の内訳。目的別の値は対象別にも含まれる。
            case workloadAuditInfo: return "auditInfo";
            case workloadAuditTimerLabel: return "auditTimerLabel";
            case workloadAuditRound: return "auditRound";
            case workloadTimerTop: return "timerTop";
            case workloadTimerBehind: return "timerBehind";
            case workloadTimerMinimized: return "timerMinimized";
            case workloadTimerUnknown: return "timerUnknown";
            case workloadAuditPanel: return "auditPanel";
            case workloadAuditStatus: return "auditStatus";
            case workloadAuditWave: return "auditWave";
            case workloadAuditZigZag: return "auditZigZag";
            case workloadAuditAxis: return "auditAxis";
            case workloadAuditOther: return "auditOther";
            case workloadAuditAlert: return "auditAlert";
            case workloadAuditEntry: return "auditEntry";
            case workloadAuditDay: return "auditDay";
            case workloadAlertBuild: return "alertBuild";
            case workloadAlertJpy: return "alertJpy";
            case workloadAlertLookup: return "alertLookup";
            case workloadAlertInsert: return "alertInsert";
            case workloadAlertExtra: return "alertExtra";
            case workloadAlertFrames: return "alertFrames";
            case workloadAlertPoints: return "alertPoints";
            case workloadAlertCorrection: return "alertCorrection";
            case workloadAlertCorrectedFrames: return "alertCorrectedFrames";
            case workloadAlertCorrectedPoints: return "alertCorrectedPoints";
            case workloadAlertCommit: return "alertCommit";
            case workloadWaveFront: return "waveFront";
            case workloadWaveBackground: return "waveBackground";
            case workloadStrengthOpen: return "strengthOpen";
            case workloadStrengthLive: return "strengthLive";
            case workloadStrengthTester: return "strengthTester";
            case workloadStrengthGap: return "strengthGap";
            case workloadStrengthPanel: return "strengthPanel";
            case workloadAllFind: return "allFind";
            case workloadAuditFind: return "auditFind";
            case workloadRepairFind: return "repairFind";
            // パネルと統計表。
            case workloadPanelBack: return "panelBack";
            case workloadPanelRow: return "panelRow";
            case workloadPanelOther: return "panelOther";
            case workloadPanelStats: return "panelStats";
            case workloadPanelButton: return "panelButton";
            case workloadPanelHeader: return "panelHeader";
            case workloadPanelLabel: return "panelLabel";
            // 波動・保存観測・補助表示。
            case workloadStatusFind: return "statusFind";
            case workloadWaveFind: return "waveFind";
            case workloadZigZagFind: return "zigZagFind";
            case workloadAxisFind: return "axisFind";
            case workloadRound: return "round";
            case workloadTimerLabel: return "timerLabel";
            case workloadDay: return "day";
            case workloadInfo: return "info";
            case workloadOther: return "other";
            case workloadAlertMarker: return "alertMarker";
            case workloadEntryLine: return "entryLine";
            case workloadTooltip: return "tooltip";
            // 補正・分析・更新処理。
            case workloadCorrectionSql: return "correctionSql";
            case workloadCorrectionApply: return "correctionApply";
            case workloadWaveAnalysis: return "waveAnalysis";
            case workloadInitialDraw: return "initialDraw";
            case workloadWaveDraw: return "waveDraw";
            case workloadStrengthUpdate: return "strengthUpdate";
            case workloadObservationUpdate: return "observationUpdate";
            case workloadIdleReuse: return "idleReuse";
        }

        return "";
    }

private:
    /**
     * 補助表示とアラートをオブジェクト名から判別する。
     */
    static int auxiliaryGroup(const string fromName) {
        if (StringFind(fromName, "ZigZagElliotRound") >= 0) {
            return workloadRound;
        }

        if (StringFind(fromName, "ProcessingTime") >= 0) {
            return workloadTimerLabel;
        }

        if (StringFind(fromName, "InfoDayRange") >= 0) {
            return workloadDay;
        }

        if (StringFind(fromName, "ZigZagElliotInfo") >= 0) {
            return workloadInfo;
        }

        return alertGroup(fromName);
    }

    /**
     * 波動パネルの名前を行・背景・見出し・ボタン・文字の順で分類する。
     */
    static int panelGroup(const string fromName) {
        if (StringFind(fromName, "Row") >= 0) {
            return workloadPanelRow;
        }

        if (StringFind(fromName, "Background") >= 0) {
            return workloadPanelBack;
        }

        if (StringFind(fromName, "Header") >= 0 || StringFind(fromName, "-Title") >= 0
                || StringFind(fromName, "-Time") >= 0 || StringFind(fromName, "-Metadata") >= 0) {
            return workloadPanelHeader;
        }

        if (StringFind(fromName, "-Close") >= 0 || StringFind(fromName, "-Width") >= 0
                || StringFind(fromName, "-Expand") >= 0 || StringFind(fromName, "-Previous") >= 0
                || StringFind(fromName, "-Next") >= 0 || StringFind(fromName, "-Live") >= 0
                || StringFind(fromName, "-Comparison") >= 0 || StringFind(fromName, "-Saved") >= 0
                || StringFind(fromName, "-StatisticsToggle") >= 0 || StringFind(fromName, "-StatisticsFrame") >= 0
                || StringFind(fromName, "-StatisticsParent") >= 0) {
            return workloadPanelButton;
        }

        if (StringFind(fromName, "ZzePanel-") == 0) {
            return workloadPanelLabel;
        }

        return workloadPanelOther;
    }

    /**
     * 縦線を先に判別し、保存アラートの共通接頭辞との重複を避ける。
     */
    static int alertGroup(const string fromName) {
        if (StringFind(fromName, "EntryLineMTF3in3") >= 0 || StringFind(fromName, "EntryLine-") >= 0) {
            return workloadEntryLine;
        }

        if (StringFind(fromName, "TextMTF_3in3") >= 0 || StringFind(fromName, "ArrowMTF_3in3") >= 0
                || StringFind(fromName, "ZzeDbAlert-") >= 0) {
            return workloadAlertMarker;
        }

        return workloadOther;
    }
};

#endif // MSTNG_DRAW_WORKLOAD_GROUP_MQH

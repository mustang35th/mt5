//+------------------------------------------------------------------+
//|                                        EaTradeProfileBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_RUNTIME_EATRADEPROFILEBUILDER_MQH
#define MSTNGEACOMMON_RUNTIME_EATRADEPROFILEBUILDER_MQH

#include <Mstng\Util\TimeUtil.mqh>
#include <MstngEaCommon\Runtime\EaProtectionPolicy.mqh>
#include <MstngEaCommon\Runtime\EaTradePolicy.mqh>

/**
 * M5・M15・H1の発注コメントと再起動時の照合に使う識別子を組み立てる。
 * 保存済みの要求・約定と照合できるよう、既存の接頭辞と区切り文字を維持する。
 */
class EaTradeProfileBuilder {
public:
    /**
     * 基準足に対応する取引プロファイルを設定する。
     */
    static void build(EaTradeProfile &fromProfile, const ENUM_TIMEFRAMES fromTimeFrame) {
        string label = TimeUtil::convertTimeFrameToString(fromTimeFrame);
        fromProfile.timeFrame = fromTimeFrame;
        fromProfile.actionUidPrefix = label + "_EA_ACTION_V1|";
        fromProfile.trailEvaluationUidPrefix = label + "_EA_TRAIL_EVALUATION_V1|";
        fromProfile.cancelUidPrefix = label + "_EA_CANCEL_V1|";
        fromProfile.dealAuditUidPrefix = label + "_EA_DEAL_AUDIT_PENDING_V1|";
        fromProfile.recoveryUidPrefix = label + "_EA_RECOVERY_V1|";
        fromProfile.recoverySnapshotPrefix = label + "_EA_RECOVERY_SNAPSHOT_V1";
        fromProfile.pendingMemoryPrefix = label + "_EA_PENDING_MEMORY_V1|db_raw_unavailable=1|";

        fromProfile.entryCommentPrefix = "Mstng" + label + "EaV1:";
        fromProfile.closeCommentPrefix = "Mstng" + label + "C:";
        fromProfile.trailStopLossSource = EaProtectionPolicy::trailStopLossSource(label);
        fromProfile.trailCrossedReason = EaProtectionPolicy::trailCrossedReason(label);

        // H1だけ監査キーに時間足を含む既存形式を使用する。
        string barField = "bar_time";
        if (fromTimeFrame == PERIOD_H1) {
            barField = "h1_bar_time";
        }

        fromProfile.pendingBarField = "pending_stop_loss_" + barField;
        fromProfile.lastAppliedTrailBarField = "last_applied_trail_" + barField;
        fromProfile.lastTrailEvaluatedBarField = "last_trail_evaluated_" + barField;
    }
};

#endif

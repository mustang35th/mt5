//+------------------------------------------------------------------+
//|                                              EaShutdownAudit.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_RUNTIME_EASHUTDOWNAUDIT_MQH
#define MSTNGEACOMMON_RUNTIME_EASHUTDOWNAUDIT_MQH

#include <MstngEaCommon\Runtime\EaTradeExecutor.mqh>

/**
 * 終了時に取引イベントを最終照合し、未保存の監査記録を優先してRunの終了状態を決める。
 */
class EaShutdownAudit {
public:
    /** Runに記録する終了状態。 */
    string status;

    /** Runに記録する失敗理由。 */
    string errorText;

    /** 時間足ごとの従来のエラー出力対象。 */
    bool shouldLog;

    /**
     * 照合の前後で保存を試し、初回の失敗も保持する。H1はここで管理権を変更しない。
     */
    void evaluate(EaTradeExecutor &fromExecutor, const bool fromInitialized,
            const bool fromAuditLost, const int fromReason, const ENUM_TIMEFRAMES fromTimeFrame) {
        bool tradeQueueSaved = true;
        if (fromInitialized) {
            tradeQueueSaved = fromExecutor.flushPendingEvents();
            fromExecutor.reconcile();
            tradeQueueSaved = fromExecutor.flushPendingEvents() && tradeQueueSaved;
            if (fromTimeFrame != PERIOD_H1) {
                fromExecutor.setManagementAuthority(false, 0);
            }
        }

        this.status = "STOPPED";
        this.errorText = "";
        this.shouldLog = false;
        if (fromAuditLost || !tradeQueueSaved) {
            this.status = "FAILED";
            this.errorText = "AUDIT_STATE_LOST: 未保存Decision/Eventを完全復元できません";
            this.shouldLog = true;
        } else if (fromInitialized && fromExecutor.hasPendingDealAudit()) {
            this.status = "FAILED";
            this.errorText = "DEAL_AUDIT_PENDING: 同contextで約定履歴の再照合が必要です";
            if (fromTimeFrame == PERIOD_H1) {
                this.errorText = "DEAL_AUDIT_PENDING: 約定明細の保存確認が未完了です。同contextで履歴再照合が必要です";
            }

            this.shouldLog = true;
        } else if (fromReason == REASON_INITFAILED) {
            this.status = "FAILED";
            this.errorText = "INITIALIZATION_FAILED";
            this.shouldLog = fromTimeFrame != PERIOD_H1;
        }
    }
};

#endif

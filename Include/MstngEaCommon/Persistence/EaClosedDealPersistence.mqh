//+------------------------------------------------------------------+
//|                                      EaClosedDealPersistence.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_EA_CLOSED_DEAL_PERSISTENCE_MQH
#define MSTNG_EA_CLOSED_DEAL_PERSISTENCE_MQH

#include <MstngEaCommon\Persistence\EaTradeEventWriter.mqh>
#include <MstngEaCommon\Persistence\EaTransactionManager.mqh>
#include <MstngEaCommon\Runtime\EaDealScopeKey.mqh>

/**
 * 決済済み取引に遅れて届いた約定と監査完了を保存する。
 * 現在の発注権限は要求せず、所有者と決済済み状態を同じトランザクションで照合する。
 */
template<typename Profile, typename RunEntity, typename TradeEntity, typename EventEntity,
    typename TradeDao, typename EventDao, typename OwnershipGuard>
class EaClosedDealPersistence {
public:
    /**
     * 保存済みの取引本体を更新せず、同一ポジションの約定だけを追記する。
     */
    bool appendClosedDealEvent(const int fromHandle, const long fromRunId, const long fromTradeId,
            EventEntity &fromEvent, string &fromFailure) {
        if (fromEvent.eventType != "DEAL_ADD" || StringLen(fromEvent.dealTicket) == 0
                || (fromEvent.tradeId != 0 && fromEvent.tradeId != fromTradeId)) {
            fromFailure = "CLOSED_DEAL_EVENT_INVALID";

            return false;
        }

        RunEntity run;
        TradeEntity trade;
        if (!OwnershipGuard::beginClosedDealAudit(fromHandle, Profile::runs(), fromRunId, fromTradeId,
                run, trade, fromFailure)) {
            return false;
        }

        string scope = EaDealScopeKey::build(run.sourceMode == "TESTER", run.accountServer,
            run.accountLogin, run.runUid, fromEvent.dealTicket);
        if (StringLen(trade.positionIdentifier) == 0
                || fromEvent.positionIdentifier != trade.positionIdentifier
                || fromEvent.dealScopeKey != scope || fromEvent.eventUid != scope) {
            return EaTransactionManager::complete(fromHandle, false, "CLOSED_DEAL_EVENT_SCOPE_INVALID", fromFailure);
        }

        EventEntity event = fromEvent;
        bool success = EaTradeEventWriter<TradeEntity, EventEntity, TradeDao, EventDao>::appendClosedDeal(
            fromHandle, Profile::tradeEvents(), fromRunId, fromTradeId, scope, trade, event);
        if (!EaTransactionManager::complete(fromHandle, success, "CLOSED_DEAL_EVENT_APPEND_FAILED", fromFailure)) {
            return false;
        }

        fromEvent = event;

        return true;
    }

    /**
     * 全約定の照合が完了した取引の監査待ちだけを解除する。
     */
    bool completeClosedDealAudit(const int fromHandle, const long fromRunId, const long fromTradeId,
            string &fromFailure) {
        RunEntity run;
        TradeEntity trade;
        if (!OwnershipGuard::beginClosedDealAudit(fromHandle, Profile::runs(), fromRunId, fromTradeId,
                run, trade, fromFailure)) {
            return false;
        }

        bool success = EaTradeEventWriter<TradeEntity, EventEntity, TradeDao, EventDao>::clearAuditMarker(
            fromHandle, Profile::trades(), fromTradeId);

        return EaTransactionManager::complete(fromHandle, success, "CLOSED_DEAL_AUDIT_COMPLETE_FAILED", fromFailure);
    }
};

#endif // MSTNG_EA_CLOSED_DEAL_PERSISTENCE_MQH

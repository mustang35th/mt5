//+------------------------------------------------------------------+
//|                                           EaTradePersistence.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_PERSISTENCE_EATRADEPERSISTENCE_MQH
#define MSTNGEACOMMON_PERSISTENCE_EATRADEPERSISTENCE_MQH

#include <MstngEaCommon\Persistence\EaEntryWriter.mqh>
#include <MstngEaCommon\Persistence\EaSql.mqh>
#include <MstngEaCommon\Persistence\EaTradeEventWriter.mqh>
#include <MstngEaCommon\Persistence\EaTransactionManager.mqh>

/**
 * M5・M15・H1のエントリーと取引イベントをRunの所有権確認から確定まで管理する。
 * 書込中の採番や復旧情報はコピーに保持し、コミット後に呼出元へ反映する。
 */
template<typename Profile, typename DecisionEntity, typename TradeEntity, typename EventEntity,
    typename DecisionDao, typename TradeDao, typename EventDao, typename OwnershipGuard>
class EaTradePersistence {
public:
    /**
     * Decision・OPEN_PENDING・ENTRY_REQUESTを同じLease下で一括保存する。
     */
    bool saveEntry(const int fromHandle, const long fromRunId, DecisionEntity &fromDecision,
            TradeEntity &fromTrade, EventEntity &fromEvent, string &fromFailure) {
        if (!EaSql::isHash(fromDecision.snapshotHash)) {
            fromFailure = "DECISION_HASH_INVALID";

            return false;
        }

        if ((fromDecision.decision != "BUY" && fromDecision.decision != "SELL")
                || fromTrade.id != 0 || fromEvent.eventType != "ENTRY_REQUEST"
                || fromTrade.status != "OPEN_PENDING"
                || fromTrade.contextKey != fromDecision.contextKey
                || fromTrade.side != fromDecision.decision) {
            fromFailure = "ENTRY_SNAPSHOT_INVALID";

            return false;
        }

        if (!OwnershipGuard::beginOwned(fromHandle, Profile::runs(), fromRunId, true,
                fromDecision.contextKey, fromFailure)) {
            return false;
        }

        DecisionEntity decision = fromDecision;
        TradeEntity trade = fromTrade;
        EventEntity event = fromEvent;

        bool success = EaEntryWriter<DecisionEntity, TradeEntity, EventEntity, DecisionDao, TradeDao>::prepare(
            fromHandle, fromRunId, decision, trade, event);
        if (success) {
            success = this.insertEvent(fromHandle, event);
        }

        if (!EaTransactionManager::complete(fromHandle, success, "ENTRY_ATOMIC_SAVE_FAILED", fromFailure)) {
            return false;
        }

        fromDecision = decision;
        fromTrade = trade;
        fromEvent = event;

        return true;
    }

    /**
     * 取引snapshotと監査Eventを原子的に保存する。
     * Lease不要経路はbroker事実の監査専用であり、送信許可を与えない。
     */
    bool saveTradeEvent(const int fromHandle, const long fromRunId, TradeEntity &fromTrade,
            EventEntity &fromEvent, const bool fromRequireLease, const bool fromReplayQueuedRequest,
            string &fromFailure) {
        if (!EaTradeEventWriter<TradeEntity, EventEntity, TradeDao, EventDao>::permits(
                fromEvent.eventType, fromRequireLease, fromReplayQueuedRequest)) {
            fromFailure = "REQUEST_REQUIRES_LEASE";

            return false;
        }

        if (!OwnershipGuard::beginOwned(fromHandle, Profile::runs(), fromRunId, fromRequireLease,
                fromTrade.contextKey, fromFailure)) {
            return false;
        }

        TradeEntity trade = fromTrade;
        EventEntity event = fromEvent;
        if (trade.id > 0 && !this.resolveRecoveryUid(trade, event)) {
            return EaTransactionManager::complete(fromHandle, false, "RECOVERY_UID_RESOLUTION_FAILED", fromFailure);
        }

        bool insert = false;
        bool success = EaTradeEventWriter<TradeEntity, EventEntity, TradeDao, EventDao>::prepare(
            fromHandle, fromRunId, fromTrade.contextKey, trade, event, insert);
        if (success && insert) {
            success = this.resolveRecoveryUid(trade, event) && this.insertEvent(fromHandle, event);
        }

        if (!EaTransactionManager::complete(fromHandle, success, "TRADE_EVENT_ATOMIC_SAVE_FAILED", fromFailure)) {
            return false;
        }

        fromTrade = trade;
        fromEvent = event;

        return true;
    }

private:
    /**
     * trade内の連番を同じtransactionで採番する。
     */
    bool insertEvent(const int fromHandle, EventEntity &fromEvent) {
        return EaTradeEventWriter<TradeEntity, EventEntity, TradeDao, EventDao>::insertEvent(
            fromHandle, Profile::tradeEvents(), fromEvent);
    }

    /**
     * 新規回復Tradeの採番をcanonical snapshotとUIDへ同じtransactionで反映する。
     */
    bool resolveRecoveryUid(const TradeEntity &fromTrade, EventEntity &fromEvent) {
        return EaTradeEventWriter<TradeEntity, EventEntity, TradeDao, EventDao>::resolveRecoveryUid(
            Profile::label(), fromTrade, fromEvent);
    }
};

#endif // MSTNGEACOMMON_PERSISTENCE_EATRADEPERSISTENCE_MQH

//+------------------------------------------------------------------+
//|                                           EaDealAuditService.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_RUNTIME_EADEALAUDITSERVICE_MQH
#define MSTNGEACOMMON_RUNTIME_EADEALAUDITSERVICE_MQH

#include <Mstng\Util\Util.mqh>
#include <MstngEaCommon\Runtime\EaClock.mqh>
#include <MstngEaCommon\Runtime\EaDealAggregator.mqh>
#include <MstngEaCommon\Runtime\EaDealHistory.mqh>
#include <MstngEaCommon\Runtime\EaTextUtil.mqh>
#include <MstngEaCommon\Runtime\EaTradeEventQueue.mqh>
#include <MstngEaCommon\Runtime\EaTradePolicy.mqh>
#include <MstngEaCommon\Runtime\IEaTradeStore.mqh>

/**
 * 取引実行部と同じ取引状態・保存先で約定を監査する。履歴不足時は次回へ持ち越す。
 */
class EaDealAuditService {
protected:
    /**
     * 初回は決済済み取引を先頭から監査する。
     */
    EaDealAuditService() {
        this.dealHistoryPending = false;
        this.closedDealAuditChecked = false;
        this.closedDealAuditFull = true;
        this.closedDealAuditAfterId = 0;
        this.nextClosedDealAuditTick = 0;
        this.nextPendingDealAuditTick = 0;
        this.lastDealHistoryFailure = "";
    }

    /**
     * 取得済みの約定からEventを作り、保存時にbroker履歴を再参照しない。
     * 過去CLOSEDを補完する場合も現在Tradeの状態を流用しない。
     */
    bool buildDealEvent(const EaTradeState &fromTrade, const EaDealSnapshot &fromDeal,
            const string fromSource, EaTradeEvent &fromEvent) {
        if (fromTrade.id <= 0 || fromTrade.contextKey != this.contextKey
                || fromDeal.symbol != this.symbolName || fromDeal.ticket == 0
                || fromDeal.timeMsc <= 0 || fromDeal.volume <= 0.0 || fromDeal.price <= 0.0
                || EaTextUtil::ticket(fromDeal.positionIdentifier) != fromTrade.positionIdentifier
                || (fromDeal.type != DEAL_TYPE_BUY && fromDeal.type != DEAL_TYPE_SELL)) {
            return false;
        }

        fromEvent.reset();
        fromEvent.tradeId = fromTrade.id;
        fromEvent.runId = this.runId;
        fromEvent.eventType = "DEAL_ADD";
        fromEvent.eventSource = fromSource;
        fromEvent.serverTime = TimeCurrent();
        fromEvent.recordedAt = TimeLocal();
        fromEvent.positionTicket = fromTrade.positionTicket;
        fromEvent.stopLossSource = fromTrade.stopLossSource;
        fromEvent.transactionType = TRADE_TRANSACTION_DEAL_ADD;
        fromEvent.dealTicket = EaTextUtil::ticket(fromDeal.ticket);
        fromEvent.orderTicket = EaTextUtil::ticket(fromDeal.orderTicket);
        fromEvent.positionIdentifier = fromTrade.positionIdentifier;
        fromEvent.brokerTimeMsc = fromDeal.timeMsc;
        fromEvent.dealScopeKey = "LIVE|" + AccountInfoString(ACCOUNT_SERVER) + "|"
            + IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN)) + "|" + fromEvent.dealTicket;
        if (Util::isStrategyTester()) {
            fromEvent.dealScopeKey = "TESTER|" + this.runUid + "|" + fromEvent.dealTicket;
        }
        fromEvent.eventUid = fromEvent.dealScopeKey;
        fromEvent.side = "SELL";
        if (fromDeal.type == DEAL_TYPE_BUY) {
            fromEvent.side = "BUY";
        }
        fromEvent.volume = fromDeal.volume;
        fromEvent.price = fromDeal.price;
        fromEvent.brokerReason = EaDealAggregator::brokerReason(fromDeal.reason);
        fromEvent.message = EnumToString((ENUM_DEAL_ENTRY)fromDeal.entry);

        if (fromDeal.entry == DEAL_ENTRY_OUT || fromDeal.entry == DEAL_ENTRY_OUT_BY
                || fromDeal.entry == DEAL_ENTRY_INOUT) {
            fromEvent.exitIntentReason = fromTrade.exitIntentReason;
            fromEvent.closeReason = this.policy.closeReason(fromTrade.exitIntentReason,
                fromTrade.stopLossSource, fromEvent.brokerReason);
            if (fromTrade.exitIntentReason == "" && fromEvent.brokerReason == "EXPERT"
                    && fromDeal.magic != this.magicNumber) {
                fromEvent.closeReason = "EXTERNAL_CLOSE";
            }
        }

        return true;
    }

    /**
     * 履歴の取得失敗をDBと独立したログへ残し、同じ失敗の連続出力を抑制する。
     */
    void logDealHistoryFailure(const string fromFailure) {
        if (StringFind(fromFailure, "SNAPSHOT_OWNER_SUPERSEDED") >= 0
                || StringFind(fromFailure, "RUN_SCOPE_OR_LEASE_LOST") >= 0
                || StringFind(fromFailure, "LEASE_NOT_OWNED") >= 0) {
            this.ownershipLost = true;
            this.knownLeaseExpires = 0;
        }

        if (fromFailure != this.lastDealHistoryFailure) {
            this.writeLog("ERROR", fromFailure);
            this.lastDealHistoryFailure = fromFailure;
        }
    }

    /**
     * 通知ticketは有限キューで保持する。重複通知は追加せず、上限超過ではEntryを停止する。
     */
    void enqueueDealAudit(const ulong fromTicket) {
        this.nextPendingDealAuditTick = 0;
        int size = ArraySize(this.pendingDealTickets);
        for (int i = 0; i < size; i++) {
            if (this.pendingDealTickets[i] == fromTicket) {
                return;
            }
        }

        if (size >= 256 || ArrayResize(this.pendingDealTickets, size + 1) != size + 1) {
            this.saveQueue.markOverflow();
            this.writeLog("ERROR", "DEAL_AUDIT_QUEUE_FULL ticket=" + EaTextUtil::ticket(fromTicket));
            return;
        }

        this.pendingDealTickets[size] = fromTicket;
    }

    /**
     * 遅延通知はendpointの有無に関係なく元PositionのCLOSEDへ結合する。
     * 現在Tradeの約定なら全履歴再集計へ渡し、他のTrade状態は書き換えない。
     */
    void reconcilePendingDealTickets() {
        if (ArraySize(this.pendingDealTickets) == 0 || this.saveQueue.hasPending()
                || this.saveQueue.hasOverflow() || EaClock::milliseconds() < this.nextPendingDealAuditTick) {
            return;
        }

        this.nextPendingDealAuditTick = EaClock::milliseconds() + 1000;
        while (ArraySize(this.pendingDealTickets) > 0) {
            EaDealSnapshot deal;
            string failure;
            if (!EaDealHistory::read(this.pendingDealTickets[0], deal, failure)) {
                this.logDealHistoryFailure(failure);
                return;
            }

            if (deal.symbol == this.symbolName && (deal.type == DEAL_TYPE_BUY || deal.type == DEAL_TYPE_SELL)) {
                string identifier = EaTextUtil::ticket(deal.positionIdentifier);
                EaTradeState closedTrade;
                bool found = false;
                if (!this.persistence.loadClosedTradeByPosition(this.contextKey, identifier, closedTrade, found)) {
                    this.logDealHistoryFailure(this.persistence.getLastError());
                    return;
                }

                if (found) {
                    EaTradeEvent event;
                    if (!this.buildDealEvent(closedTrade, deal, "CALLBACK", event)
                            || !this.persistence.appendClosedDealEvent(this.runId, closedTrade.id, event)) {
                        this.logDealHistoryFailure("CLOSED_DEAL_CALLBACK_SAVE_FAILED ticket="
                            + EaTextUtil::ticket(deal.ticket) + " " + this.persistence.getLastError());
                        return;
                    }
                } else if (this.active && identifier == this.trade.positionIdentifier) {
                    this.dealHistoryPending = true;
                }
            }

            int size = ArraySize(this.pendingDealTickets);
            for (int i = 1; i < size; i++) {
                this.pendingDealTickets[i - 1] = this.pendingDealTickets[i];
            }

            ArrayResize(this.pendingDealTickets, size - 1);
        }
    }

    /**
     * 現contextのCLOSED監査だけを再試行する。注文は送らず、現在Tradeも置換しない。
     * 成功した取引だけカーソルを進め、失敗時は新規Entryを止めて次回再確認する。
     */
    void reconcileClosedDealAudit() {
        if (this.closedDealAuditChecked || this.saveQueue.hasPending() || this.saveQueue.hasOverflow()
                || EaClock::milliseconds() < this.nextClosedDealAuditTick) {
            return;
        }

        this.nextClosedDealAuditTick = EaClock::milliseconds() + 1000;
        EaTradeState closedTrade;
        bool found = false;
        if (!this.persistence.loadClosedTradeForDealAudit(this.contextKey,
                this.closedDealAuditAfterId, closedTrade, found, this.closedDealAuditFull)) {
            this.logDealHistoryFailure(this.persistence.getLastError());
            return;
        }

        if (!found) {
            this.closedDealAuditChecked = true;
            this.closedDealAuditFull = false;
            return;
        }

        EaDealSnapshot deals[];
        string failure;
        if (!EaDealHistory::readPosition(EaTextUtil::parseTicket(closedTrade.positionIdentifier),
                this.symbolName, deals, failure)) {
            this.logDealHistoryFailure(failure);
            return;
        }

        if (!this.closedDealHistoryComplete(closedTrade, deals)) {
            this.logDealHistoryFailure("CLOSED_DEAL_HISTORY_INCOMPLETE trade=" + IntegerToString(closedTrade.id));
            return;
        }

        for (int i = 0; i < ArraySize(deals); i++) {
            if (deals[i].type != DEAL_TYPE_BUY && deals[i].type != DEAL_TYPE_SELL) {
                continue;
            }

            EaTradeEvent event;
            if (!this.buildDealEvent(closedTrade, deals[i], "RECONCILIATION", event)
                    || !this.persistence.appendClosedDealEvent(this.runId, closedTrade.id, event)) {
                this.logDealHistoryFailure("CLOSED_DEAL_SAVE_FAILED ticket="
                    + EaTextUtil::ticket(deals[i].ticket) + " " + this.persistence.getLastError());
                return;
            }
        }

        if (!this.persistence.completeClosedDealAudit(this.runId, closedTrade.id)) {
            this.logDealHistoryFailure(this.persistence.getLastError());
            return;
        }

        this.closedDealAuditAfterId = closedTrade.id;
        this.nextClosedDealAuditTick = 0;
        this.lastDealHistoryFailure = "";
        if (this.trade.id == closedTrade.id && this.trade.status == "CLOSED") {
            this.dealHistoryPending = false;
            if (this.trade.lastError == "DEAL_EVENTS_PENDING") {
                this.trade.lastError = "";
            }
        }

        this.writeLog("INFO", "CLOSED_DEAL_AUDIT_COMPLETE trade=" + IntegerToString(closedTrade.id));
    }

    /**
     * DB障害中もCommonのテキストログへ記録する。
     */
    void writeLog(const string fromLevel, const string fromMessage) {
        if (this.policy != NULL) {
            this.policy.writeLog(fromLevel, fromMessage);
        }
    }

    /** DB。 */
    IEaTradeStore *persistence;

    /** 戦略固有の判定と運用ログ。 */
    IEaTradePolicy *policy;

    /** 現在Trade。 */
    EaTradeState trade;

    /** 保存待ちFIFO。 */
    EaTradeEventQueue saveQueue;

    /** シンボル。 */
    string symbolName;

    /** Magic。 */
    ulong magicNumber;

    /** Run。 */
    long runId;

    /** Run UID。 */
    string runUid;

    /** context。 */
    string contextKey;

    /** active状態。 */
    bool active;

    /** 既知Lease期限。 */
    datetime knownLeaseExpires;

    /** 確認済み所有権喪失は古いheartbeat値で解除しない。 */
    bool ownershipLost;

    /** 現在Tradeの約定読取・保存を再照合する必要がある。 */
    bool dealHistoryPending;

    /** 現contextの決済明細欠落を最後まで確認済み。 */
    bool closedDealAuditChecked;

    /** 起動時は中間約定の欠落も拾うため、現contextの全CLOSEDを一度走査する。 */
    bool closedDealAuditFull;

    /** 成功したCLOSED監査だけを進める走査位置。 */
    long closedDealAuditAfterId;

    /** 履歴未準備・DB停止時の再試行を最短1秒に制限する。 */
    ulong nextClosedDealAuditTick;

    /** 同じ履歴失敗の毎Tickログを抑制する。 */
    string lastDealHistoryFailure;

    /** 通知時に履歴またはDBが未準備でも捨てない約定ticket。 */
    ulong pendingDealTickets[];

    /** 通知ticketの再取得間隔。新通知では即時に再確認する。 */
    ulong nextPendingDealAuditTick;

private:
    /**
     * CLOSED履歴の途中取得を完了と扱わず、既存Entry/Exit ticketと数量を照合する。
     */
    bool closedDealHistoryComplete(const EaTradeState &fromTrade,
            const EaDealSnapshot &fromDeals[]) {
        bool entryFound = false;
        bool exitFound = false;
        double entryVolume = 0.0;
        double exitVolume = 0.0;
        for (int i = 0; i < ArraySize(fromDeals); i++) {
            if (fromDeals[i].type != DEAL_TYPE_BUY && fromDeals[i].type != DEAL_TYPE_SELL) {
                continue;
            }

            string ticket = EaTextUtil::ticket(fromDeals[i].ticket);
            if (fromDeals[i].entry == DEAL_ENTRY_IN) {
                entryVolume += fromDeals[i].volume;
                if (ticket == fromTrade.entryDealTicket) {
                    entryFound = true;
                }
            } else if (fromDeals[i].entry == DEAL_ENTRY_OUT || fromDeals[i].entry == DEAL_ENTRY_OUT_BY) {
                exitVolume += fromDeals[i].volume;
                if (ticket == fromTrade.exitDealTicket) {
                    exitFound = true;
                }
            } else {
                return false;
            }
        }

        return entryFound && exitFound && entryVolume > 0.0
            && MathAbs(entryVolume - exitVolume) <= 0.00000001
            && MathAbs(entryVolume - fromTrade.openedVolume) <= 0.00000001;
    }
};

#endif

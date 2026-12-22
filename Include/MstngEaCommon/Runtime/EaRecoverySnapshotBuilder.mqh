//+------------------------------------------------------------------+
//|                                    EaRecoverySnapshotBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_RUNTIME_EARECOVERYSNAPSHOTBUILDER_MQH
#define MSTNGEACOMMON_RUNTIME_EARECOVERYSNAPSHOTBUILDER_MQH

#include <MstngEaCommon\Runtime\EaDealHistory.mqh>
#include <MstngEaCommon\Runtime\EaTextUtil.mqh>
#include <MstngEaCommon\Runtime\EaTradePolicy.mqh>
#include <MstngEaCommon\Runtime\IEaTradeStore.mqh>

/**
 * 取引復元用の監査文字列を既存の項目順・桁数・ticket順で生成する。
 */
class EaRecoverySnapshotBuilder {
public:
    /**
     * 注文と約定を照合する銘柄・マジック・注文コメントを固定する。
     */
    EaRecoverySnapshotBuilder(const string fromSymbol, const ulong fromMagic, const string fromEntryComment) {
        this.symbolName = fromSymbol;
        this.magicNumber = fromMagic;
        this.entryComment = fromEntryComment;
    }

    /**
     * 復旧UIDの元になる文字列を作る。保存の可否と重複判定は呼出元で扱う。
     */
    string build(const EaTradeState &fromTrade, const EaTradeProfile &fromProfile,
            const string fromContextKey, IEaTradeStore *fromStore, const EaTradeEvent &fromEvent) {
        this.historyFailure = "";
        string snapshot = fromProfile.recoverySnapshotPrefix;
        EaTextUtil::appendField(snapshot, "context_key", fromContextKey);
        EaTextUtil::appendField(snapshot, "trade_id", IntegerToString(fromTrade.id));
        EaTextUtil::appendField(snapshot, "status", fromTrade.status);
        EaTextUtil::appendField(snapshot, "last_error", this.optionalText(fromTrade.lastError));
        EaTextUtil::appendField(snapshot, "position_identifier", this.optionalText(fromTrade.positionIdentifier));
        EaTextUtil::appendField(snapshot, "position_ticket", this.optionalText(fromTrade.positionTicket));
        EaTextUtil::appendField(snapshot, "side", fromTrade.side);
        EaTextUtil::appendField(snapshot, "position_volume", this.optionalVolume(fromTrade.remainingPositionVolume));
        EaTextUtil::appendField(snapshot, "current_stop_loss", this.optionalPrice(fromTrade.currentStopLoss));
        EaTextUtil::appendField(snapshot, "stop_loss_source", fromTrade.stopLossSource);
        EaTextUtil::appendField(snapshot, "pending_stop_loss_kind", this.optionalText(fromTrade.pendingStopLossKind));
        EaTextUtil::appendField(snapshot, fromProfile.pendingBarField, this.optionalInteger(fromTrade.pendingStopLossBarTime));
        EaTextUtil::appendField(snapshot, "pending_stop_loss", this.optionalPrice(fromTrade.pendingStopLoss));
        EaTextUtil::appendField(snapshot, "pending_stop_loss_pivot_time", this.optionalInteger(fromTrade.pendingStopLossPivotTime));
        EaTextUtil::appendField(snapshot, "pending_stop_loss_pivot_rate", this.optionalPrice(fromTrade.pendingStopLossPivotRate));
        EaTextUtil::appendField(snapshot, "pending_stop_loss_latest_time", this.optionalInteger(fromTrade.pendingStopLossLatestTime));
        EaTextUtil::appendField(snapshot, "pending_stop_loss_action_uid", this.optionalText(fromTrade.pendingStopLossActionUid));
        EaTextUtil::appendField(snapshot, fromProfile.lastAppliedTrailBarField, this.optionalInteger(fromTrade.lastAppliedTrailBarTime));
        EaTextUtil::appendField(snapshot, "last_applied_trail_stop_loss", this.optionalPrice(fromTrade.lastAppliedTrailStopLoss));
        EaTextUtil::appendField(snapshot, "last_applied_trail_pivot_time", this.optionalInteger(fromTrade.lastAppliedTrailPivotTime));
        EaTextUtil::appendField(snapshot, "last_applied_trail_pivot_rate", this.optionalPrice(fromTrade.lastAppliedTrailPivotRate));
        EaTextUtil::appendField(snapshot, "last_applied_trail_latest_time", this.optionalInteger(fromTrade.lastAppliedTrailLatestTime));
        EaTextUtil::appendField(snapshot, fromProfile.lastTrailEvaluatedBarField, this.optionalInteger(fromTrade.lastTrailEvaluatedBarTime));
        EaTextUtil::appendField(snapshot, "active_orders", this.activeOrdersText(fromTrade));
        EaTextUtil::appendField(snapshot, "history_orders", this.historyOrdersText(fromTrade));
        EaTextUtil::appendField(snapshot, "deals", this.dealsText(fromTrade));
        EaTextUtil::appendField(snapshot, "unresolved_actions", fromStore.unresolvedActionsText(fromTrade.id));
        EaTextUtil::appendField(snapshot, "recovery_issue_code", this.optionalText(fromEvent.recoveryIssueCode));
        EaTextUtil::appendField(snapshot, "quarantined_pending_text", this.optionalText(fromEvent.quarantinedPendingText));

        return snapshot;
    }

    /**
     * 約定履歴の取得に失敗した場合の理由を返す。
     */
    string getHistoryFailure() const { return this.historyFailure; }

    /**
     * PositionまたはEntry要求scopeのbroker履歴を選択する。
     */
    static bool selectTradeHistory(const EaTradeState &fromTrade) {
        if (fromTrade.positionIdentifier != "") {
            return HistorySelectByPosition(EaTextUtil::parseTicket(fromTrade.positionIdentifier));
        }

        if (fromTrade.entryRequestedServerTime > 0) {
            return HistorySelect((datetime)MathMax(0, fromTrade.entryRequestedServerTime - 60), TimeCurrent() + 60);
        }

        return false;
    }

private:
    /**
     * NULLと空文字を区別する保存契約の文字列表現。
     */
    string optionalText(const string fromValue) {
        if (fromValue == "") {
            return "~";
        }

        return fromValue;
    }

    /**
     * 任意の正時刻・識別数値を文字列へ変換する。
     */
    string optionalInteger(const long fromValue) {
        if (fromValue <= 0) {
            return "~";
        }

        return IntegerToString(fromValue);
    }

    /**
     * 価格の桁数をシンボルのDigitsに固定する。
     */
    string optionalPrice(const double fromValue) {
        if (fromValue <= 0.0 || fromValue == EMPTY_VALUE) {
            return "~";
        }

        return DoubleToString(fromValue, (int)SymbolInfoInteger(this.symbolName, SYMBOL_DIGITS));
    }

    /**
     * 有効な数量0と未取得値を区別する。
     */
    string optionalVolume(const double fromValue) {
        if (fromValue == EMPTY_VALUE) {
            return "~";
        }

        return DoubleToString(fromValue, 8);
    }

    /**
     * 履歴選択に複数取引が含まれる場合に現在のscopeだけを残す。
     */
    bool historyOrderBelongs(const ulong fromTicket, const EaTradeState &fromTrade) {
        if (HistoryOrderGetString(fromTicket, ORDER_SYMBOL) != this.symbolName) {
            return false;
        }

        if (fromTrade.positionIdentifier != "") {
            return EaTextUtil::ticket((ulong)HistoryOrderGetInteger(fromTicket, ORDER_POSITION_ID))
                == fromTrade.positionIdentifier;
        }

        return (ulong)HistoryOrderGetInteger(fromTicket, ORDER_MAGIC) == this.magicNumber
            && (EaTextUtil::ticket(fromTicket) == fromTrade.entryOrderTicket
                || HistoryOrderGetString(fromTicket, ORDER_COMMENT) == this.entryComment);
    }

    /**
     * ticket昇順の現在注文スナップショットを作る。
     */
    string activeOrdersText(const EaTradeState &fromTrade) {
        ulong tickets[];
        for (int i = 0; i < OrdersTotal(); i++) {
            ulong ticket = OrderGetTicket(i);
            if (ticket == 0) {
                return "~";
            }

            if (OrderGetString(ORDER_SYMBOL) != this.symbolName
                    || ((ulong)OrderGetInteger(ORDER_MAGIC) != this.magicNumber
                        && EaTextUtil::ticket((ulong)OrderGetInteger(ORDER_POSITION_ID)) != fromTrade.positionIdentifier)) {
                continue;
            }

            int size = ArraySize(tickets);
            if (ArrayResize(tickets, size + 1) != size + 1) {
                return "~";
            }

            tickets[size] = ticket;
        }

        ArraySort(tickets);
        string result = "";
        for (int i = 0; i < ArraySize(tickets); i++) {
            if (!OrderSelect(tickets[i])) {
                return "~";
            }

            string item = "ORDER_V1";
            EaTextUtil::appendField(item, "ticket", EaTextUtil::ticket(tickets[i]));
            EaTextUtil::appendField(item, "position_id", EaTextUtil::ticket((ulong)OrderGetInteger(ORDER_POSITION_ID)));
            EaTextUtil::appendField(item, "state", IntegerToString(OrderGetInteger(ORDER_STATE)));
            EaTextUtil::appendField(item, "type", IntegerToString(OrderGetInteger(ORDER_TYPE)));
            EaTextUtil::appendField(item, "volume", DoubleToString(OrderGetDouble(ORDER_VOLUME_CURRENT), 8));
            EaTextUtil::appendField(item, "price", this.optionalPrice(OrderGetDouble(ORDER_PRICE_OPEN)));
            EaTextUtil::appendField(item, "sl", this.optionalPrice(OrderGetDouble(ORDER_SL)));
            EaTextUtil::appendField(item, "setup_msc", IntegerToString(OrderGetInteger(ORDER_TIME_SETUP_MSC)));
            EaTextUtil::appendField(result, "order", item);
        }

        return result;
    }

    /**
     * ticket昇順の履歴注文スナップショットを作る。
     */
    string historyOrdersText(const EaTradeState &fromTrade) {
        if (!EaRecoverySnapshotBuilder::selectTradeHistory(fromTrade)) {
            return "~";
        }

        ulong tickets[];
        for (int i = 0; i < HistoryOrdersTotal(); i++) {
            ulong ticket = HistoryOrderGetTicket(i);
            if (!this.historyOrderBelongs(ticket, fromTrade)) {
                continue;
            }

            int size = ArraySize(tickets);
            if (ArrayResize(tickets, size + 1) != size + 1) {
                return "~";
            }

            tickets[size] = ticket;
        }

        ArraySort(tickets);
        string result = "";
        for (int i = 0; i < ArraySize(tickets); i++) {
            ulong ticket = tickets[i];
            string item = "ORDER_V1";
            EaTextUtil::appendField(item, "ticket", EaTextUtil::ticket(ticket));
            EaTextUtil::appendField(item, "position_id", EaTextUtil::ticket((ulong)HistoryOrderGetInteger(ticket, ORDER_POSITION_ID)));
            EaTextUtil::appendField(item, "state", IntegerToString(HistoryOrderGetInteger(ticket, ORDER_STATE)));
            EaTextUtil::appendField(item, "type", IntegerToString(HistoryOrderGetInteger(ticket, ORDER_TYPE)));
            EaTextUtil::appendField(item, "volume", DoubleToString(HistoryOrderGetDouble(ticket, ORDER_VOLUME_CURRENT), 8));
            EaTextUtil::appendField(item, "price", this.optionalPrice(HistoryOrderGetDouble(ticket, ORDER_PRICE_OPEN)));
            EaTextUtil::appendField(item, "sl", this.optionalPrice(HistoryOrderGetDouble(ticket, ORDER_SL)));
            EaTextUtil::appendField(item, "setup_msc", IntegerToString(HistoryOrderGetInteger(ticket, ORDER_TIME_SETUP_MSC)));
            EaTextUtil::appendField(item, "done_msc", IntegerToString(HistoryOrderGetInteger(ticket, ORDER_TIME_DONE_MSC)));
            EaTextUtil::appendField(result, "order", item);
        }

        return result;
    }

    /**
     * ticket昇順の約定事実を回復UIDに含める。
     */
    string dealsText(const EaTradeState &fromTrade) {
        if (!EaRecoverySnapshotBuilder::selectTradeHistory(fromTrade)) {
            return "~";
        }

        ulong tickets[];
        for (int i = 0; i < HistoryDealsTotal(); i++) {
            ulong ticket = HistoryDealGetTicket(i);
            if (ticket == 0) {
                return "~";
            }

            int size = ArraySize(tickets);
            if (ArrayResize(tickets, size + 1) != size + 1) {
                return "~";
            }

            tickets[size] = ticket;
        }

        ArraySort(tickets);
        string result = "";
        for (int i = 0; i < ArraySize(tickets); i++) {
            EaDealSnapshot deal;
            string failure;
            if (!EaDealHistory::read(tickets[i], deal, failure)) {
                this.historyFailure = failure;

                return "~";
            }

            if (deal.symbol != this.symbolName) {
                continue;
            }
            if (fromTrade.positionIdentifier != "") {
                if (EaTextUtil::ticket(deal.positionIdentifier) != fromTrade.positionIdentifier) {
                    continue;
                }
            } else if (EaTextUtil::ticket(deal.orderTicket) != fromTrade.entryOrderTicket) {
                continue;
            }

            string item = "DEAL_V1";
            EaTextUtil::appendField(item, "ticket", EaTextUtil::ticket(deal.ticket));
            EaTextUtil::appendField(item, "order", EaTextUtil::ticket(deal.orderTicket));
            EaTextUtil::appendField(item, "position_id", EaTextUtil::ticket(deal.positionIdentifier));
            EaTextUtil::appendField(item, "entry", IntegerToString(deal.entry));
            EaTextUtil::appendField(item, "type", IntegerToString(deal.type));
            EaTextUtil::appendField(item, "volume", DoubleToString(deal.volume, 8));
            EaTextUtil::appendField(item, "price", this.optionalPrice(deal.price));
            EaTextUtil::appendField(item, "time_msc", IntegerToString(deal.timeMsc));
            EaTextUtil::appendField(item, "reason", IntegerToString(deal.reason));
            EaTextUtil::appendField(item, "profit", DoubleToString(deal.profit, 8));
            EaTextUtil::appendField(item, "commission", DoubleToString(deal.commission, 8));
            EaTextUtil::appendField(item, "swap", DoubleToString(deal.swap, 8));
            EaTextUtil::appendField(item, "fee", DoubleToString(deal.fee, 8));
            EaTextUtil::appendField(result, "deal", item);
        }

        return result;
    }

    /** 対象シンボル。 */
    string symbolName;

    /** 対象マジック。 */
    ulong magicNumber;

    /** 新規注文の照合用コメント。 */
    string entryComment;

    /** 直近の約定履歴取得エラー。 */
    string historyFailure;
};

#endif

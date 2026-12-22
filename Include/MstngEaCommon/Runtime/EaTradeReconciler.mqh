//+------------------------------------------------------------------+
//|                                            EaTradeReconciler.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_RUNTIME_EATRADERECONCILER_MQH
#define MSTNGEACOMMON_RUNTIME_EATRADERECONCILER_MQH

#include <MstngEa\Domain\PositionSnapshot.mqh>
#include <MstngEaCommon\Runtime\EaTextUtil.mqh>
#include <MstngEaCommon\Runtime\EaTradeState.mqh>

/**
 * ブローカーのポジションと新規注文を照合する。送信・監査イベント保存は呼び出し元で行う。
 */
class EaTradeReconciler {
public:
    /**
     * Position由来のEntryを保存済み注文intentへ照合する。
     */
    static bool matchEntryPosition(EaTradeState &fromTrade, const PositionSnapshot &fromPosition,
            const string fromSymbol, const ulong fromMagic, const string fromComment) {
        if (fromTrade.origin == "RECOVERED") {
            return true;
        }

        ulong entryOrder = EaTextUtil::parseTicket(fromTrade.entryOrderTicket);
        if (entryOrder > 0 && OrderSelect(entryOrder)
                && OrderGetString(ORDER_SYMBOL) == fromSymbol
                && (ulong)OrderGetInteger(ORDER_MAGIC) == fromMagic
                && (ulong)OrderGetInteger(ORDER_POSITION_ID) == fromPosition.identifier) {
            return true;
        }

        // 応答欠落でticket未保存でも、まだ履歴へ移っていない部分注文を照合する。
        for (int i = 0; i < OrdersTotal(); i++) {
            ulong ticket = OrderGetTicket(i);
            if (ticket == 0) {
                return false;
            }

            if (OrderGetString(ORDER_SYMBOL) == fromSymbol
                    && (ulong)OrderGetInteger(ORDER_MAGIC) == fromMagic
                    && OrderGetString(ORDER_COMMENT) == fromComment
                    && (ulong)OrderGetInteger(ORDER_POSITION_ID) == fromPosition.identifier) {
                fromTrade.entryOrderTicket = EaTextUtil::ticket(ticket);
                return true;
            }
        }

        ulong entryDeal = EaTextUtil::parseTicket(fromTrade.entryDealTicket);
        if (entryDeal > 0 && HistoryDealSelect(entryDeal)
                && (ulong)HistoryDealGetInteger(entryDeal, DEAL_POSITION_ID) == fromPosition.identifier
                && HistoryDealGetString(entryDeal, DEAL_SYMBOL) == fromSymbol
                && (ulong)HistoryDealGetInteger(entryDeal, DEAL_MAGIC) == fromMagic) {
            fromTrade.entryOrderTicket = EaTextUtil::ticket((ulong)HistoryDealGetInteger(entryDeal, DEAL_ORDER));
            return true;
        }

        if (!HistorySelectByPosition(fromPosition.identifier)) {
            return false;
        }

        for (int i = 0; i < HistoryOrdersTotal(); i++) {
            ulong ticket = HistoryOrderGetTicket(i);
            if (ticket == 0 || HistoryOrderGetString(ticket, ORDER_SYMBOL) != fromSymbol
                    || (ulong)HistoryOrderGetInteger(ticket, ORDER_MAGIC) != fromMagic) {
                continue;
            }
            if (EaTextUtil::ticket(ticket) == fromTrade.entryOrderTicket
                    || HistoryOrderGetString(ticket, ORDER_COMMENT) == fromComment) {
                fromTrade.entryOrderTicket = EaTextUtil::ticket(ticket);
                return true;
            }
        }

        return false;
    }

    /**
     * 照合済みの保有情報を反映し、約定履歴の再集計に必要な数量変化を返す。
     */
    static bool updatePosition(EaTradeState &fromTrade, const PositionSnapshot &fromPosition,
            const string fromIdentifier) {
        fromTrade.positionIdentifier = fromIdentifier;
        fromTrade.positionTicket = EaTextUtil::ticket(fromPosition.ticket);
        fromTrade.openedAtMsc = fromPosition.openTimeMilliseconds;
        fromTrade.openPrice = fromPosition.openPrice;
        bool positionVolumeChanged = fromTrade.remainingPositionVolume != fromPosition.volume;
        fromTrade.remainingPositionVolume = fromPosition.volume;
        if (fromTrade.openedVolume == EMPTY_VALUE || fromTrade.openedVolume < fromPosition.volume) {
            fromTrade.openedVolume = fromPosition.volume;
        }

        return positionVolumeChanged;
    }

    /**
     * 新規注文の残量、復旧理由、決済意図の優先順を維持して状態を更新する。
     */
    static void updateStatus(EaTradeState &fromTrade, const bool fromEntryOrderActive, const double fromVolume) {
        if (fromTrade.status == "OPEN_PENDING" || fromTrade.status == "OPEN_PARTIAL"
                || fromTrade.status == "RECOVERY_REQUIRED") {
            if (fromTrade.exitIntentReason != "") {
                fromTrade.status = "CLOSE_PARTIAL";
            } else if (fromEntryOrderActive) {
                fromTrade.status = "OPEN_PARTIAL";
            } else if (fromTrade.lastError == "UNEXPECTED_INOUT_DEAL"
                    || (fromTrade.origin == "RECOVERED" && fromTrade.requestedStopLoss <= 0.0)) {
                fromTrade.status = "RECOVERY_REQUIRED";
            } else {
                fromTrade.status = "OPEN";
            }
        }
        if (fromTrade.exitIntentReason != "" && fromTrade.openedVolume != EMPTY_VALUE
                && fromVolume < fromTrade.openedVolume - 0.00000001) {
            fromTrade.status = "CLOSE_PARTIAL";
        }
    }

    /**
     * ポジション消滅後に、同じ銘柄・マジック・コメントの注文番号を補う。
     */
    static void findMissingEntry(EaTradeState &fromTrade, const string fromSymbol, const ulong fromMagic,
            const string fromComment) {
        if (fromTrade.entryOrderTicket == "" && fromTrade.entryRequestedServerTime > 0
                && HistorySelect((datetime)MathMax(0, fromTrade.entryRequestedServerTime - 60), TimeCurrent() + 60)) {
            for (int i = 0; i < HistoryOrdersTotal(); i++) {
                ulong ticket = HistoryOrderGetTicket(i);
                if (HistoryOrderGetString(ticket, ORDER_SYMBOL) == fromSymbol
                        && (ulong)HistoryOrderGetInteger(ticket, ORDER_MAGIC) == fromMagic
                        && HistoryOrderGetString(ticket, ORDER_COMMENT) == fromComment) {
                    fromTrade.entryOrderTicket = EaTextUtil::ticket(ticket);
                    break;
                }
            }
        }
    }
};

#endif

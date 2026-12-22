//+------------------------------------------------------------------+
//|                                            EaCloseReconciler.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_RUNTIME_EACLOSERECONCILER_MQH
#define MSTNGEACOMMON_RUNTIME_EACLOSERECONCILER_MQH

#include <MstngEaCommon\Runtime\EaBrokerStateReader.mqh>
#include <MstngEaCommon\Runtime\EaRecoverySnapshotBuilder.mqh>
#include <MstngEaCommon\Runtime\EaTradeEventQueue.mqh>
#include <MstngEaCommon\Runtime\IEaTradeStore.mqh>

/**
 * 決済要求を保存待ち・DBの順に特定し、未記録の決済結果だけを照合する。
 */
class EaCloseReconciler {
public:
    /**
     * 保有中の注文と履歴を検索する。照合できても結果が保存済みなら再生成しない。
     */
    static bool findUnrecordedClose(EaTradeState &fromTrade, string &fromExitUid, EaTradeEvent &fromRequest,
            IEaTradeStore *fromStore, const EaTradeEventQueue &fromQueue, EaBrokerStateReader &fromBroker,
            const string fromSymbol, const ulong fromMagic) {
        // 書込みだけ失敗するDBでは、永続行より新しい未保存intentが存在し得る。
        bool found = fromQueue.findExit(fromTrade.id, fromExitUid, fromRequest);
        if (!found) {
            if (fromExitUid != "") {
                // 現在actionが既知なら、別の古い「最新DB行」へ戻さない。
                if (!fromStore.loadEvent(fromExitUid, "EXIT_REQUEST", fromRequest, found) || !found) {
                    return false;
                }
            } else if (!fromStore.loadLatestTradeEvent(fromTrade.id, "EXIT_REQUEST", fromRequest, found) || !found) {
                return false;
            }
        }

        if (fromExitUid != "" && fromRequest.actionUid != fromExitUid) {
            return false;
        }

        fromExitUid = fromRequest.actionUid;
        string comment = fromBroker.closeComment(fromRequest.actionUid);
        ulong matched = 0;
        for (int i = 0; i < OrdersTotal(); i++) {
            ulong ticket = OrderGetTicket(i);
            if (ticket == 0) {
                return false;
            }

            if (OrderGetString(ORDER_SYMBOL) == fromSymbol
                    && (ulong)OrderGetInteger(ORDER_MAGIC) == fromMagic
                    && OrderGetString(ORDER_COMMENT) == comment
                    && EaTextUtil::ticket((ulong)OrderGetInteger(ORDER_POSITION_ID)) == fromTrade.positionIdentifier) {
                matched = ticket;
                break;
            }
        }

        if (matched == 0 && EaRecoverySnapshotBuilder::selectTradeHistory(fromTrade)) {
            for (int i = 0; i < HistoryOrdersTotal(); i++) {
                ulong ticket = HistoryOrderGetTicket(i);
                if (HistoryOrderGetString(ticket, ORDER_SYMBOL) == fromSymbol
                        && (ulong)HistoryOrderGetInteger(ticket, ORDER_MAGIC) == fromMagic
                        && HistoryOrderGetString(ticket, ORDER_COMMENT) == comment
                        && EaTextUtil::ticket((ulong)HistoryOrderGetInteger(ticket, ORDER_POSITION_ID)) == fromTrade.positionIdentifier) {
                    matched = ticket;
                    break;
                }
            }
        }

        if (matched == 0) {
            return false;
        }

        fromTrade.exitOrderTicket = EaTextUtil::ticket(matched);
        EaTradeEvent existing;
        bool resultFound = false;
        if (!fromStore.loadEvent(fromRequest.actionUid, "EXIT_RESULT", existing, resultFound) || resultFound) {
            return false;
        }

        return true;
    }
};

#endif

//+------------------------------------------------------------------+
//|                                         EaEntryOrderExecutor.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_RUNTIME_EAENTRYORDEREXECUTOR_MQH
#define MSTNGEACOMMON_RUNTIME_EAENTRYORDEREXECUTOR_MQH

#include <MstngEaCommon\Runtime\EaProtectionPolicy.mqh>
#include <MstngEaCommon\Runtime\EaTextUtil.mqh>
#include <MstngEaCommon\Runtime\EaTradeEvent.mqh>
#include <MstngEaCommon\Runtime\EaTradeState.mqh>

/**
 * 新規注文の価格・SL・スプレッドを再確認し、承認済みの発注と残注文取消を各1回実行する。
 */
class EaEntryOrderExecutor {
public:
    /**
     * 発注直前の気配と保存済みのリスク上限で新規要求を組み立てる。
     */
    static bool prepare(MqlTradeRequest &fromRequest, const EaTradeState &fromTrade, const MqlTick &fromTick,
            const string fromSymbol, const ulong fromMagic, const double fromPipSize, const double fromMaxRisk,
            string &fromReason) {
        bool isBuy = fromTrade.side == "BUY";
        double price = fromTick.bid;
        double distance = fromTrade.requestedStopLoss - price;
        double stopDistance = fromTrade.requestedStopLoss - fromTick.ask;
        if (isBuy) {
            price = fromTick.ask;
            distance = price - fromTrade.requestedStopLoss;
            stopDistance = fromTick.bid - fromTrade.requestedStopLoss;
        }

        double required = (double)SymbolInfoInteger(fromSymbol, SYMBOL_TRADE_STOPS_LEVEL)
            * SymbolInfoDouble(fromSymbol, SYMBOL_POINT);
        if (distance <= 0.0 || distance / fromPipSize > fromMaxRisk + 0.000001
                || stopDistance < required || (fromTick.ask - fromTick.bid) / fromPipSize > 5.0 + 0.000001) {
            fromReason = "ENTRY_PRICE_SL_OR_SPREAD_CHANGED";
            return false;
        }

        fromRequest.action = TRADE_ACTION_DEAL;
        fromRequest.symbol = fromSymbol;
        fromRequest.magic = fromMagic;
        fromRequest.volume = fromTrade.requestedVolume;
        fromRequest.sl = fromTrade.requestedStopLoss;
        fromRequest.tp = 0.0;
        fromRequest.price = price;
        fromRequest.deviation = 10;
        fromRequest.type = ORDER_TYPE_SELL;
        if (isBuy) {
            fromRequest.type = ORDER_TYPE_BUY;
        }

        return true;
    }

    /**
     * 新規注文の事前検査は成功コード0とDONEだけを許可する。
     */
    static bool checkOrder(MqlTradeRequest &fromRequest, MqlTradeCheckResult &fromCheck) {
        return OrderCheck(fromRequest, fromCheck)
            && (fromCheck.retcode == 0 || fromCheck.retcode == TRADE_RETCODE_DONE);
    }

    /**
     * 受付不明の場合は後続の照合へ委ね、再送しない。
     */
    static void send(MqlTradeRequest &fromRequest, MqlTradeResult &fromResult, EaTradeState &fromTrade) {
        bool sent = OrderSend(fromRequest, fromResult);
        fromTrade.entryRetcode = (int)fromResult.retcode;
        if (fromResult.order > 0) {
            fromTrade.entryOrderTicket = EaTextUtil::ticket(fromResult.order);
        }
        if (fromResult.deal > 0) {
            fromTrade.entryDealTicket = EaTextUtil::ticket(fromResult.deal);
        }

        if (!EaProtectionPolicy::isAcceptedRetcode(fromResult.retcode)
                && !EaProtectionPolicy::isUnknownRetcode(fromResult.retcode)) {
            fromTrade.status = "OPEN_FAILED";
        }
        if (!sent || fromTrade.status == "OPEN_FAILED") {
            fromTrade.lastError = "ORDER_SEND: " + fromResult.comment;
        }
    }

    /**
     * 部分約定した新規注文の未約定分だけを取消対象にする。
     */
    static void prepareCancellation(MqlTradeRequest &fromRequest, const EaTradeState &fromTrade,
            const string fromSymbol, const ulong fromMagic) {
        fromRequest.action = TRADE_ACTION_REMOVE;
        fromRequest.order = EaTextUtil::parseTicket(fromTrade.entryOrderTicket);
        fromRequest.symbol = fromSymbol;
        fromRequest.magic = fromMagic;
    }

    /**
     * 取消要求を1回送信し、対応する結果イベントを生成する。
     */
    static void sendCancellation(MqlTradeRequest &fromRequest, MqlTradeResult &fromResult,
            EaTradeState &fromTrade, EaTradeEvent &fromEvent) {
        bool sent = OrderSend(fromRequest, fromResult);
        fromEvent.id = 0;
        fromEvent.sequence = 0;
        StringReplace(fromEvent.eventUid, "|REQUEST", "|RESULT");
        fromEvent.retcode = (int)fromResult.retcode;
        fromEvent.message = "ENTRY_REMAINDER_CANCEL_RESULT " + fromResult.comment;
        if (!sent) {
            fromTrade.lastError = fromEvent.message;
        }
    }
};

#endif

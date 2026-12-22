//+------------------------------------------------------------------+
//|                                         EaCloseOrderExecutor.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_RUNTIME_EACLOSEORDEREXECUTOR_MQH
#define MSTNGEACOMMON_RUNTIME_EACLOSEORDEREXECUTOR_MQH

#include <MstngEa\Domain\PositionSnapshot.mqh>
#include <MstngEaCommon\Runtime\EaProtectionPolicy.mqh>
#include <MstngEaCommon\Runtime\EaTextUtil.mqh>
#include <MstngEaCommon\Runtime\EaTradeState.mqh>

/**
 * 決済の反対売買要求を構築し、送信結果を取引へ反映する。
 */
class EaCloseOrderExecutor {
public:
    /**
     * 再照合したポジションの残量と最新気配で反対売買を準備する。
     */
    static void prepare(MqlTradeRequest &fromRequest, const PositionSnapshot &fromPosition,
            const MqlTick &fromTick, const string fromSymbol, const ulong fromMagic,
            const ENUM_ORDER_TYPE_FILLING fromFilling, const string fromComment) {
        fromRequest.action = TRADE_ACTION_DEAL;
        fromRequest.symbol = fromSymbol;
        fromRequest.magic = fromMagic;
        fromRequest.position = fromPosition.ticket;
        fromRequest.volume = fromPosition.volume;
        fromRequest.deviation = 10;
        fromRequest.type_filling = fromFilling;
        fromRequest.comment = fromComment;
        fromRequest.type = ORDER_TYPE_BUY;
        fromRequest.price = fromTick.ask;
        if (fromPosition.isBuy) {
            fromRequest.type = ORDER_TYPE_SELL;
            fromRequest.price = fromTick.bid;
        }
    }

    /**
     * 送信は1回だけとし、注文・約定番号を後続の照合に渡す。
     */
    static void send(MqlTradeRequest &fromRequest, MqlTradeResult &fromResult, EaTradeState &fromTrade) {
        bool sent = OrderSend(fromRequest, fromResult);
        fromTrade.exitRetcode = (int)fromResult.retcode;
        if (fromResult.order > 0) {
            fromTrade.exitOrderTicket = EaTextUtil::ticket(fromResult.order);
        }
        if (fromResult.deal > 0) {
            fromTrade.exitDealTicket = EaTextUtil::ticket(fromResult.deal);
        }
        if (!sent || !EaProtectionPolicy::isAcceptedRetcode(fromResult.retcode)) {
            fromTrade.lastError = "CLOSE_SEND: " + fromResult.comment;
        }
    }
};

#endif

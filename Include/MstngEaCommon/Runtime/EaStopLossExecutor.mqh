//+------------------------------------------------------------------+
//|                                           EaStopLossExecutor.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_RUNTIME_EASTOPLOSSEXECUTOR_MQH
#define MSTNGEACOMMON_RUNTIME_EASTOPLOSSEXECUTOR_MQH

#include <MstngEa\Domain\PositionSnapshot.mqh>
#include <MstngEaCommon\Runtime\EaProtectionPolicy.mqh>

/**
 * 既存のTPを維持したSL変更要求を作り、送信結果と確定可否を返す。
 */
class EaStopLossExecutor {
public:
    /**
     * 外部から設定済みのTPを消さないように送信前に再取得する。
     */
    static bool prepare(MqlTradeRequest &fromRequest, const PositionSnapshot &fromPosition,
            const double fromStopLoss, const string fromSymbol, const ulong fromMagic) {
        fromRequest.action = TRADE_ACTION_SLTP;
        fromRequest.symbol = fromSymbol;
        fromRequest.magic = fromMagic;
        fromRequest.position = fromPosition.ticket;
        fromRequest.sl = fromStopLoss;
        // TPは本EAでは設定しないが、外部から設定済みのTPを勝手に解除しない。
        if (!PositionSelectByTicket(fromPosition.ticket) || !PositionGetDouble(POSITION_TP, fromRequest.tp)) {
            return false;
        }

        return true;
    }

    /**
     * 受付不明またはPLACEDでは直前の確定情報を保持し、照合を待つ。
     */
    static bool send(MqlTradeRequest &fromRequest, MqlTradeResult &fromResult, const string fromActionUid,
            uint &fromPendingRequestId, string &fromConfirmedUid, int &fromConfirmedRetcode) {
        bool sent = OrderSend(fromRequest, fromResult);
        fromPendingRequestId = fromResult.request_id;
        if (!EaProtectionPolicy::isUnknownRetcode(fromResult.retcode) && fromResult.retcode != TRADE_RETCODE_PLACED) {
            fromConfirmedUid = fromActionUid;
            fromConfirmedRetcode = (int)fromResult.retcode;
        }

        return sent;
    }
};

#endif

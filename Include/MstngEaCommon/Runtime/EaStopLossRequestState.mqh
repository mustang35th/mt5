//+------------------------------------------------------------------+
//|                                       EaStopLossRequestState.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_RUNTIME_EASTOPLOSSREQUESTSTATE_MQH
#define MSTNGEACOMMON_RUNTIME_EASTOPLOSSREQUESTSTATE_MQH

#include <MstngEaCommon\Runtime\EaProtectionPolicy.mqh>
#include <MstngEaCommon\Runtime\EaTextUtil.mqh>
#include <MstngEaCommon\Runtime\EaTradeState.mqh>

/**
 * SL変更要求と終端応答、外部変更、保存済み候補との一致を取引執行単位で管理する。
 */
class EaStopLossRequestState {
public:
    /** 外部変更と積極的に確認したSL。 */
    double externalStopLoss;

    /** brokerから終端応答を確認したSL action。 */
    string confirmedModifyActionUid;

    /** 終端SL応答コード。 */
    int confirmedModifyRetcode;

    /** 同一プロセス内でcallbackへ照合するbroker request ID。 */
    uint pendingModifyRequestId;

    /** メモリpendingが保存済みDB列と一致している場合true。 */
    bool pendingStored;

    /**
     * 初回は未送信かつ保存未確認とする。
     */
    EaStopLossRequestState() {
        this.externalStopLoss = 0.0;
        this.pendingStored = false;
        this.resetResponse();
    }

    /**
     * 応答の消費時は外部変更値とDB照合結果を維持する。
     */
    void resetResponse() {
        this.confirmedModifyActionUid = "";
        this.confirmedModifyRetcode = -1;
        this.pendingModifyRequestId = 0;
    }

    /**
     * 管理中の取引の外部変更と、自EAの要求IDに対応する終端応答を区別する。
     */
    void observe(const EaTradeState &fromTrade, const ulong fromMagic,
            const MqlTradeTransaction &fromTransaction, const MqlTradeRequest &fromRequest,
            const MqlTradeResult &fromResult) {
        if (fromTransaction.type == TRADE_TRANSACTION_REQUEST
                && fromRequest.action == TRADE_ACTION_SLTP
                && fromRequest.position == EaTextUtil::parseTicket(fromTrade.positionTicket)
                && fromRequest.magic != fromMagic
                && EaProtectionPolicy::isAcceptedRetcode(fromResult.retcode)) {
            this.externalStopLoss = fromRequest.sl;
        }

        if (fromTrade.pendingStopLossActionUid != ""
                && this.pendingModifyRequestId > 0 && fromTransaction.type == TRADE_TRANSACTION_REQUEST
                && fromResult.request_id == this.pendingModifyRequestId
                && fromRequest.action == TRADE_ACTION_SLTP && fromRequest.magic == fromMagic
                && !EaProtectionPolicy::isUnknownRetcode(fromResult.retcode)
                && fromResult.retcode != TRADE_RETCODE_PLACED) {
            this.confirmedModifyActionUid = fromTrade.pendingStopLossActionUid;
            this.confirmedModifyRetcode = (int)fromResult.retcode;
        }
    }

    /**
     * 保存済みの全候補項目と一致した場合だけDBの値を利用できる。
     */
    void compareStored(const EaTradeState &fromTrade, const EaTradeState &fromStored) {
        this.pendingStored = fromStored.pendingStopLossKind == fromTrade.pendingStopLossKind
            && fromStored.pendingStopLoss == fromTrade.pendingStopLoss
            && fromStored.pendingStopLossBarTime == fromTrade.pendingStopLossBarTime
            && fromStored.pendingStopLossPivotTime == fromTrade.pendingStopLossPivotTime
            && fromStored.pendingStopLossPivotRate == fromTrade.pendingStopLossPivotRate
            && fromStored.pendingStopLossLatestTime == fromTrade.pendingStopLossLatestTime
            && fromStored.pendingStopLossActionUid == fromTrade.pendingStopLossActionUid;
    }
};

#endif

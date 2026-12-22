//+------------------------------------------------------------------+
//|                                          EaTradeEventBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_RUNTIME_EATRADEEVENTBUILDER_MQH
#define MSTNGEACOMMON_RUNTIME_EATRADEEVENTBUILDER_MQH

#include <MstngEaCommon\Runtime\EaPendingStopLossState.mqh>
#include <MstngEaCommon\Runtime\EaTextUtil.mqh>
#include <MstngEaCommon\Runtime\EaTradePolicy.mqh>

/**
 * 発注・保護・決済・復旧イベントの記録項目だけを組み立てる。送信や保存は行わない。
 */
class EaTradeEventBuilder {
public:
    /**
     * イベント作成時の取引状態と時刻を記録する。
     */
    static void initialize(const EaTradeState &fromTrade, const long fromRunId,
            const string fromType, EaTradeEvent &fromEvent) {
        fromEvent.reset();
        fromEvent.tradeId = fromTrade.id;
        fromEvent.runId = fromRunId;
        fromEvent.eventType = fromType;
        fromEvent.serverTime = TimeCurrent();
        fromEvent.recordedAt = TimeLocal();
        fromEvent.side = fromTrade.side;
        fromEvent.positionIdentifier = fromTrade.positionIdentifier;
        fromEvent.positionTicket = fromTrade.positionTicket;
        fromEvent.stopLossSource = fromTrade.stopLossSource;
    }

    /**
     * 新規要求には以前のポジション情報を引き継がない。
     */
    static void entryRequest(const EaTradeState &fromTrade, const EaEntryRequest &fromDecision,
            EaTradeEvent &fromEvent) {
        fromEvent.positionIdentifier = "";
        fromEvent.positionTicket = "";
        fromEvent.stopLossSource = "NONE";
        fromEvent.side = fromTrade.side;
        fromEvent.volume = fromTrade.requestedVolume;
        fromEvent.stopLoss = fromTrade.requestedStopLoss;
        fromEvent.barTime = fromDecision.barTime;
        fromEvent.message = "MAX_INITIAL_RISK_PIPS=" + DoubleToString(fromDecision.maxInitialRiskPips, 8);
    }

    /**
     * 新規発注結果を要求UIDに関連付ける。
     */
    static void entryResult(const EaTradeState &fromTrade, const string fromActionUid,
            EaTradeEvent &fromEvent) {
        fromEvent.actionUid = fromActionUid;
        fromEvent.eventUid = fromEvent.actionUid + "|RESULT";
        fromEvent.retcode = fromTrade.entryRetcode;
        fromEvent.orderTicket = fromTrade.entryOrderTicket;
        fromEvent.dealTicket = fromTrade.entryDealTicket;
        fromEvent.volume = fromTrade.requestedVolume;
        fromEvent.stopLoss = fromTrade.requestedStopLoss;
        fromEvent.message = fromTrade.lastError;
    }

    /**
     * SL変更前の値と変更対象を記録する。
     */
    static void stopLossRequest(const EaTradeState &fromTrade, const double fromPrevious,
            EaTradeEvent &fromEvent) {
        EaPendingStopLossState::copyPendingToEvent(fromTrade, fromEvent, true);
        fromEvent.previousStopLoss = fromPrevious;
    }

    /**
     * SLの照合結果を要求と関連付け、確認価格の有無を保持する。
     */
    static void stopLossResult(const EaTradeState &fromTrade, const string fromSource,
            const int fromRetcode, const double fromStopLoss, EaTradeEvent &fromEvent) {
        fromEvent.eventSource = fromSource;
        fromEvent.actionUid = fromTrade.pendingStopLossActionUid;
        fromEvent.eventUid = fromEvent.actionUid + "|RESULT";
        EaPendingStopLossState::copyPendingToEvent(fromTrade, fromEvent, true);
        fromEvent.retcode = fromRetcode;
        fromEvent.confirmedStopLoss = fromStopLoss;
        fromEvent.isConfirmedStopLossPresent = 0;
        if (fromStopLoss > 0.0) {
            fromEvent.isConfirmedStopLossPresent = 1;
        }
    }

    /**
     * 初回と再試行に共通の決済要求項目を設定する。
     */
    static void exitRequest(const EaTradeState &fromTrade, const datetime fromBar,
            const double fromVolume, EaTradeEvent &fromEvent) {
        fromEvent.barTime = fromBar;
        fromEvent.exitIntentReason = fromTrade.exitIntentReason;
        fromEvent.volume = fromVolume;
    }

    /**
     * 決済結果と送信直前の数量を記録する。
     */
    static void exitResult(const EaTradeState &fromTrade, const string fromActionUid,
            const double fromVolume, EaTradeEvent &fromEvent) {
        fromEvent.actionUid = fromActionUid;
        fromEvent.eventUid = fromEvent.actionUid + "|RESULT";
        fromEvent.retcode = fromTrade.exitRetcode;
        fromEvent.orderTicket = fromTrade.exitOrderTicket;
        fromEvent.dealTicket = fromTrade.exitDealTicket;
        fromEvent.exitIntentReason = fromTrade.exitIntentReason;
        fromEvent.volume = fromVolume;
        fromEvent.message = fromTrade.lastError;
    }

    /**
     * 復旧時の同一状態を判別するUIDを設定する。
     */
    static void recoveryUid(const string fromPrefix, const string fromContextKey, const long fromTradeId,
            const string fromSnapshot, EaTradeEvent &fromEvent) {
        fromEvent.eventUid = fromPrefix + fromContextKey + "|"
            + IntegerToString(fromTradeId) + "|" + EaTextUtil::hash(fromSnapshot);
    }
};

#endif

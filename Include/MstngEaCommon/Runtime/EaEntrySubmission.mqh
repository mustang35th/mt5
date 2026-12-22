//+------------------------------------------------------------------+
//|                                            EaEntrySubmission.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_RUNTIME_EAENTRYSUBMISSION_MQH
#define MSTNGEACOMMON_RUNTIME_EAENTRYSUBMISSION_MQH

#include <MstngEaCommon\Runtime\EaTradeEvent.mqh>
#include <MstngEaCommon\Runtime\EaTradePolicy.mqh>
#include <MstngEaCommon\Runtime\EaTradeState.mqh>

/**
 * M5・M15・H1で安全確認済みの新規要求を保存し、保存成功直後にだけ送信処理へ渡す。
 */
class EaEntrySubmission {
public:
    /**
     * 判定・取引・要求イベントを同時に保存する。失敗した要求を再送しない。
     * @return 保存に成功して実行部へ渡した場合true。約定結果は実行部で追跡する。
     */
    template<typename Decision, typename Persistence, typename Executor>
    static bool saveAndSend(const long fromRunId, Decision &fromDecision,
            Persistence &fromPersistence, Executor &fromExecutor) {
        EaEntryRequest request;
        buildRequest(fromDecision, fromDecision.barTime, request);

        EaTradeState trade;
        EaTradeEvent event;
        fromExecutor.prepareEntry(request, trade, event);

        return savePrepared(fromRunId, fromDecision, fromPersistence, fromExecutor, trade, event);
    }

    /**
     * 時間足ごとの判定時刻と安全確認済みの値を発注要求へ転記する。
     */
    template<typename Decision>
    static void buildRequest(const Decision &fromDecision, const long fromBar, EaEntryRequest &fromRequest) {
        fromRequest.side = fromDecision.decision;
        fromRequest.requestedVolume = fromDecision.requestedVolume;
        fromRequest.initialStopLoss = fromDecision.initialStopLoss;
        fromRequest.barTime = fromBar;
        fromRequest.maxInitialRiskPips = fromDecision.maxInitialRiskPips;
    }

    /**
     * 時間足別の保存型で採番し、同じ取引とイベントを実行部へ渡す。
     * @return 保存が成功して送信処理へ進んだ場合true。約定成功は意味しない。
     */
    template<typename Decision, typename Persistence, typename Executor, typename Trade, typename TradeEvent>
    static bool savePrepared(const long fromRunId, Decision &fromDecision, Persistence &fromPersistence,
            Executor &fromExecutor, Trade &fromTrade, TradeEvent &fromEvent) {
        if (!fromPersistence.saveEntry(fromRunId, fromDecision, fromTrade, fromEvent)) {
            return false;
        }

        fromExecutor.sendEntry(fromTrade, fromEvent);

        return true;
    }
};

#endif

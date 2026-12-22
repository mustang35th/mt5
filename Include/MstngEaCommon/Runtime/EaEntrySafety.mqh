//+------------------------------------------------------------------+
//|                                                EaEntrySafety.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_RUNTIME_EAENTRYSAFETY_MQH
#define MSTNGEACOMMON_RUNTIME_EAENTRYSAFETY_MQH

#include <MstngEaCommon\Runtime\EaInitialStopLossDecision.mqh>
#include <MstngEaCommon\Runtime\EaVolumeNormalizer.mqh>

/**
 * M5・M15・H1の戦略成立後に発注可否を検証する。拒否時はSKIPを維持し、理由と取得済みの値を残す。
 */
class EaEntrySafety {
public:
    /**
     * 監査と保存の状態、気配と保有制限、ロット、採用分析の初期SLを順に確認する。
     * @param fromStorageReady 管理権とDBが有効で未保存の判定がない場合true。
     * @param fromBufferPips 時間足別の初期SL余白。
     */
    template<typename Config, typename Executor, typename Snapshot, typename Decision>
    static void apply(const Config &fromConfig, Executor &fromExecutor,
            const Snapshot &fromSnapshot, Decision &fromDecision,
            const bool fromAuditStateLost, const bool fromStorageReady, const double fromBufferPips) {
        if (!checkStorage(fromExecutor, fromDecision, fromAuditStateLost, fromStorageReady)) {
            return;
        }

        if (!fromExecutor.hasCurrentEntryQuote(fromSnapshot.barTime)) {
            fromDecision.reasonCode = "ANALYSIS_BAR_OR_QUOTE_CHANGED";
            return;
        }

        MqlTick marketTick;
        if (!prepareOrder(fromConfig, fromExecutor, fromSnapshot.barTime, fromDecision, marketTick)) {
            return;
        }

        EaInitialStopLossResult result;
        EaInitialStopLossDecision initialStopLoss;
        initialStopLoss.evaluate(fromSnapshot.isBuy, fromSnapshot.initialStopLossPivotPrice,
            fromSnapshot.initialStopLossPivotIsHigh, marketTick.bid, marketTick.ask,
            fromConfig.pipSize, fromConfig.tickSize, fromConfig.pointSize,
            SymbolInfoInteger(fromConfig.symbolName, SYMBOL_TRADE_STOPS_LEVEL),
            fromConfig.maxInitialStopLossPips, fromBufferPips, result);

        applyResult(fromDecision, fromSnapshot.signalSide, result);
    }

    /**
     * 監査情報の欠落を優先し、保存待ちや管理権の喪失中は発注を拒否する。
     */
    template<typename Executor, typename Decision>
    static bool checkStorage(Executor &fromExecutor, Decision &fromDecision,
            const bool fromAuditStateLost, const bool fromStorageReady) {
        if (fromAuditStateLost) {
            fromDecision.reasonCode = "AUDIT_STATE_LOST";
            return false;
        }

        if (!fromStorageReady || fromExecutor.hasUnsavedEvents()) {
            fromDecision.reasonCode = "DB_UNAVAILABLE";
            return false;
        }

        return true;
    }

    /**
     * 時間足固有のバー・気配確認後に保有制限、要求ロット、初期SL用の価格を確認する。
     */
    template<typename Config, typename Executor, typename Decision>
    static bool prepareOrder(const Config &fromConfig, Executor &fromExecutor,
            const datetime fromBar, Decision &fromDecision, MqlTick &fromTick) {
        string reason = "";
        if (!fromExecutor.canEnter(fromBar, reason)) {
            fromDecision.reasonCode = reason;
            return false;
        }

        double volume = 0.0;
        if (!EaVolumeNormalizer::normalize(fromConfig.symbolName, fromConfig.lotSize, volume)) {
            fromDecision.reasonCode = "INVALID_VOLUME";
            return false;
        }

        fromDecision.requestedVolume = volume;

        if (!SymbolInfoTick(fromConfig.symbolName, fromTick)) {
            fromDecision.reasonCode = "PRICE_UNAVAILABLE";
            return false;
        }

        return true;
    }

    /**
     * 初期SLの判定結果を記録し、許可された場合だけ発注方向を反映する。
     */
    template<typename Decision>
    static void applyResult(Decision &fromDecision, const string fromSide, const EaInitialStopLossResult &fromResult) {
        fromDecision.initialStopLoss = fromResult.stopLoss;
        fromDecision.initialRiskPips = fromResult.riskPips;
        if (!fromResult.isAccepted) {
            fromDecision.reasonCode = fromResult.reasonCode;
            return;
        }

        fromDecision.decision = fromSide;
        fromDecision.reasonCode = "ENTRY_ACCEPTED";
    }
};

#endif

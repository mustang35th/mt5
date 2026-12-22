//+------------------------------------------------------------------+
//|                                             EaDecisionMapper.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_RUNTIME_EADECISIONMAPPER_MQH
#define MSTNGEACOMMON_RUNTIME_EADECISIONMAPPER_MQH

/**
 * M5・M15・H1の確定済み戦略判定を保存用データへ移す。戦略の再評価は行わない。
 */
class EaDecisionMapper {
public:
    /**
     * 分析できなかったバーでも記録する項目を初期化する。
     */
    template<typename Decision, typename Config>
    static void initialize(Decision &fromDecision, const datetime fromBar,
            const long fromRunId, const Config &fromConfig) {
        initializeFields(fromDecision, fromRunId, fromConfig);
        fromDecision.barTime = fromBar;
    }

    /**
     * 保存形式によらず共通の実行情報と初期リスク上限を設定する。
     */
    template<typename Decision, typename Config>
    static void initializeFields(Decision &fromDecision, const long fromRunId, const Config &fromConfig) {
        fromDecision.reset();
        fromDecision.runId = fromRunId;
        fromDecision.contextKey = fromConfig.contextKey;
        fromDecision.evaluatedServerTime = TimeCurrent();
        fromDecision.createdAt = TimeLocal();
        fromDecision.maxInitialRiskPips = fromConfig.maxInitialStopLossPips;
    }

    /**
     * 判定結果と元のシグナル参照時刻を引き継ぎ、時間足別の照合キーを作る。
     */
    template<typename Decision, typename Snapshot, typename Config>
    static void build(Decision &fromDecision, const Snapshot &fromSnapshot,
            const long fromRunId, const Config &fromConfig, const ENUM_TIMEFRAMES fromPeriod) {
        initialize(fromDecision, fromSnapshot.barTime, fromRunId, fromConfig);

        applySignal(fromDecision, fromSnapshot, fromConfig, fromPeriod, fromDecision.barTime);
    }

    /**
     * 時間足別のバー時刻を使い、戦略結果と市場シグナルの照合キーを設定する。
     */
    template<typename Decision, typename Snapshot, typename Config>
    static void applySignal(Decision &fromDecision, const Snapshot &fromSnapshot,
            const Config &fromConfig, const ENUM_TIMEFRAMES fromPeriod, const long fromBar) {
        fromDecision.evaluatedServerTime = fromSnapshot.evaluatedTime;
        fromDecision.signalReferenceTime = fromSnapshot.signalReferenceTime;
        fromDecision.signalSide = fromSnapshot.signalSide;
        fromDecision.reasonCode = fromSnapshot.reasonCode;
        fromDecision.isJudgeMatched = fromSnapshot.isJudge;
        fromDecision.signalCount = fromSnapshot.signalCount;
        fromDecision.isEntryEvaluated = fromSnapshot.isEntryEvaluated;
        fromDecision.isStrategyEntry = fromSnapshot.isStrategyEntry;
        fromDecision.isSignalConsumed = fromSnapshot.isSignalConsumed;
        fromDecision.spreadPips = fromSnapshot.spreadPips;

        if (fromDecision.signalReferenceTime > 0 && fromDecision.signalSide != "") {
            fromDecision.marketSignalKey = fromConfig.accountServer + "|" + fromConfig.symbolName
                + "|" + IntegerToString(fromPeriod) + "|" + IntegerToString(fromBar)
                + "|" + IntegerToString(fromDecision.signalReferenceTime) + "|MTF_3in3|" + fromDecision.signalSide;
        }
    }
};

#endif

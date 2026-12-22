//+------------------------------------------------------------------+
//|                                         M15EaDecisionBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM15EA_RUNTIME_DECISIONBUILDER_MQH
#define MSTNGM15EA_RUNTIME_DECISIONBUILDER_MQH

#include <MstngEaCommon\Runtime\EaDecisionAudit.mqh>
#include <MstngM15Ea\Persistence\M15EaDecisionEntity.mqh>

/**
 * M15の確定判定と採用分析を、長さ付きの監査文字列へ固定する。
 */
class M15EaDecisionBuilder {
public:
    /**
     * 元の分析診断から毎回組み立て、SKIPへの変更時も二重追加しない。
     * @param fromDiagnostics Strategyが返した元分析・採用分析の診断。
     */
    static bool seal(M15EaDecisionEntity &fromDecision, const int fromDigits,
            const string fromDiagnostics) {
        return EaDecisionAudit::seal(fromDecision, "M15_EA_DECISION_V1", fromDigits, fromDiagnostics);
    }
};

#endif

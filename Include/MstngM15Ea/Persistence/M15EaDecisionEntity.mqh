//+------------------------------------------------------------------+
//|                                          M15EaDecisionEntity.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM15EA_PERSISTENCE_DECISIONENTITY_MQH
#define MSTNGM15EA_PERSISTENCE_DECISIONENTITY_MQH

#include <MstngEaCommon\Persistence\EaDecisionEntity.mqh>

/**
 * M15 EA Decisionの保存スナップショット。
 * 任意文字列は空文字、任意正値は0、数量・損益はEMPTY_VALUEをNULLとして扱う。
 */
struct M15EaDecisionEntity : EaDecisionEntity {
};

#endif

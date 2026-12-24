//+------------------------------------------------------------------+
//|                                        EaDecisionPersistence.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_PERSISTENCE_EADECISIONPERSISTENCE_MQH
#define MSTNGEACOMMON_PERSISTENCE_EADECISIONPERSISTENCE_MQH

#include <MstngEaCommon\Persistence\EaSql.mqh>
#include <MstngEaCommon\Persistence\EaTransactionManager.mqh>

/**
 * M5・M15・H1の判定を対象バー単位で読み込み、SKIPだけを単独で保存する。
 * 確定済み判定との照合は時間足別のDAOに委ねる。
 */
template<typename Profile, typename DecisionEntity, typename DecisionDao, typename OwnershipGuard>
class EaDecisionPersistence {
public:
    /**
     * 初回消費を含むSKIPを確定保存する。既存Decisionは上書きしない。
     */
    bool saveDecision(const int fromHandle, const long fromRunId, const long fromBar,
            DecisionEntity &fromDecision, string &fromFailure) {
        if (!EaSql::isHash(fromDecision.snapshotHash)) {
            fromFailure = "DECISION_HASH_INVALID";

            return false;
        }

        if (fromDecision.decision != "SKIP") {
            fromFailure = "ENTRY_REQUIRES_ATOMIC_TRADE";

            return false;
        }

        if (!OwnershipGuard::beginOwned(fromHandle, Profile::runs(), fromRunId, true,
                fromDecision.contextKey, fromFailure)) {
            return false;
        }

        DecisionEntity candidate = fromDecision;
        DecisionEntity existing;
        bool found = false;
        bool success = this.loadDecision(fromHandle, candidate.contextKey, fromBar, existing, found);
        if (success && found) {
            success = DecisionDao::matchesSnapshot(existing, candidate);
            if (success) {
                candidate = existing;
            }
        } else if (success) {
            candidate.runId = fromRunId;
            success = DecisionDao::insert(fromHandle, candidate);
        }

        if (!EaTransactionManager::complete(fromHandle, success, "DECISION_SAVE_FAILED", fromFailure)) {
            return false;
        }

        fromDecision = candidate;

        return true;
    }

    /**
     * 保存済みの対象バーを確認する。別Runの確定行もそのまま返す。
     */
    bool loadDecision(const int fromHandle, const string fromContext, const long fromBar,
            DecisionEntity &fromDecision, bool &fromFound) {
        return DecisionDao::load(fromHandle,
            "context_key=" + EaSql::text(fromContext)
            + " AND " + Profile::barTimeColumn() + "=" + IntegerToString(fromBar), fromDecision, fromFound);
    }
};

#endif // MSTNGEACOMMON_PERSISTENCE_EADECISIONPERSISTENCE_MQH

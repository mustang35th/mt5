//+------------------------------------------------------------------+
//|                                  ZigZagElliotOutcomeRunStore.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_OUTCOME_RUN_STORE_MQH
#define MSTNG_ZIGZAG_ELLIOT_OUTCOME_RUN_STORE_MQH

#include <Mstng\Database\Core\SqliteExecutor.mqh>
#include <Mstng\Database\Core\SqliteLookup.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * エントリー評価とH1推移研究のRun保存で共通する処理を扱う。
 */
class ZigZagElliotOutcomeRunStore {
public:
    /**
     * 分析元と実行開始時の共通項目を確認する。テスター期間は両端が指定されたときに比較する。
     */
    template<typename RunEntity>
    static bool isRunValid(RunEntity &fromEntity) {
        return fromEntity.runKey != ""
            && fromEntity.sourceDatabaseFileName != ""
            && fromEntity.sourceRunId > 0
            && fromEntity.sourceRunUid != ""
            && fromEntity.sourceMode != ""
            && fromEntity.sourceServer != ""
            && fromEntity.sourceProgramName != ""
            && fromEntity.sourceProgramVersion != ""
            && fromEntity.sourceStrategy != ""
            && fromEntity.evaluationVersion != ""
            && fromEntity.status == "RUNNING"
            && fromEntity.startedAt > 0
            && fromEntity.createdAt > 0
            && fromEntity.updatedAt > 0
            && (fromEntity.sourceTesterFrom <= 0 || fromEntity.sourceTesterTo <= 0
                || fromEntity.sourceTesterTo >= fromEntity.sourceTesterFrom);
    }

    /**
     * DAOで固定したテーブルからRunキーに一致する正のIDを取得する。
     */
    static bool findRunIdByKey(const int fromDatabaseHandle, const string fromTableName,
            const string fromRunKey, long &fromRunId, Logger &fromLogger, const string fromMethodName) {
        fromRunId = 0;
        string sql = "SELECT id FROM " + fromTableName + " WHERE run_key = ?1 LIMIT 1";
        int handle = SqliteLookup::prepare(fromDatabaseHandle, sql, fromLogger, fromMethodName);
        if (handle == INVALID_HANDLE) {
            return false;
        }

        bool bound = DatabaseBind(handle, 0, fromRunKey);

        return SqliteLookup::readBoundLong(handle, bound, fromRunId, fromLogger, fromMethodName, "Run ID")
            && fromRunId > 0;
    }

    /**
     * sourceColumns()の順にRunキーと分析元16列を設定する。失敗時は後続列を処理しない。
     */
    template<typename RunEntity>
    static bool bindSourceRun(const int fromRequestHandle, RunEntity &fromEntity, int &fromIndex) {
        return DatabaseBind(fromRequestHandle, fromIndex++, fromEntity.runKey)
            && DatabaseBind(fromRequestHandle, fromIndex++, fromEntity.sourceDatabaseFileName)
            && DatabaseBind(fromRequestHandle, fromIndex++, fromEntity.sourceRunId)
            && DatabaseBind(fromRequestHandle, fromIndex++, fromEntity.sourceRunUid)
            && DatabaseBind(fromRequestHandle, fromIndex++, fromEntity.sourceMode)
            && DatabaseBind(fromRequestHandle, fromIndex++, fromEntity.sourceServer)
            && DatabaseBind(fromRequestHandle, fromIndex++, fromEntity.sourceLogin)
            && DatabaseBind(fromRequestHandle, fromIndex++, fromEntity.sourceProgramName)
            && DatabaseBind(fromRequestHandle, fromIndex++, fromEntity.sourceProgramVersion)
            && DatabaseBind(fromRequestHandle, fromIndex++, fromEntity.sourceStrategy)
            && DatabaseBind(fromRequestHandle, fromIndex++, fromEntity.sourceStrategyVersion)
            && DatabaseBind(fromRequestHandle, fromIndex++, fromEntity.sourceAnalysisVersion)
            && DatabaseBind(fromRequestHandle, fromIndex++, fromEntity.sourceAnalysisInputHash)
            && DatabaseBind(fromRequestHandle, fromIndex++, fromEntity.sourceInputHash)
            && DatabaseBind(fromRequestHandle, fromIndex++, fromEntity.sourceTesterFrom)
            && DatabaseBind(fromRequestHandle, fromIndex++, fromEntity.sourceTesterTo)
            && DatabaseBind(fromRequestHandle, fromIndex++, fromEntity.sourceTesterModel);
    }

    /**
     * Runの完了または失敗を保存し、同じ接続で更新行が1件であることを確認する。
     * バインド失敗を含む全経路で引き受けたリクエストを解放する。
     */
    static bool executeUpdate(const int fromDatabaseHandle, const int fromRequestHandle, const bool fromBound,
            const long fromRunId, Logger &fromLogger, const string fromMethodName,
            const string fromOperation, const string fromAction) {
        if (!fromBound) {
            return SqliteLookup::finish(fromRequestHandle, false, fromLogger, fromMethodName, "DatabaseBind");
        }

        bool executed = SqliteExecutor::executeRequest(fromLogger, fromRequestHandle, fromMethodName, fromOperation);
        DatabaseFinalize(fromRequestHandle);
        if (!executed) {
            return false;
        }

        long changedCount = 0;
        if (!SqliteLookup::readLong(fromDatabaseHandle, "SELECT changes()", changedCount,
                fromLogger, fromMethodName, "changes()") || changedCount != 1) {
            fromLogger.error(fromMethodName, StringFormat("Run %s row count is invalid. runId=%I64d changed=%I64d",
                fromAction, fromRunId, changedCount));

            return false;
        }

        return true;
    }
};

#endif // MSTNG_ZIGZAG_ELLIOT_OUTCOME_RUN_STORE_MQH

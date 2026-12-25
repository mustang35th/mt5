//+------------------------------------------------------------------+
//|                                  M5ObservationSymbolSnapshot.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_SYMBOL_SNAPSHOT_MQH
#define MSTNG_M5_OBSERVATION_SYMBOL_SNAPSHOT_MQH

#include <Mstng\Database\Query\M5ObservationColumn.mqh>
#include <Mstng\Database\Query\M5ObservationQuery.mqh>
#include <Mstng\Database\Query\M5ObservationReadData.mqh>
#include <Mstng\Database\Query\M5ObservationSqlBuilder.mqh>

/**
 * H1マーカーの銘柄照合結果と、接続ごとの照合SQLの利用可否を管理する。
 */
class M5ObservationSymbolSnapshot {
public:
    /**
     * 再接続・スキーマ変更・ロールバックで以前の照合状態を破棄する。
     */
    void clear() {
        this.symbolRows = "";
        this.symbolCheckDisabled = false;
    }

    /**
     * 実際のマーカー取得と同じRun・時刻上限で先頭の照合行を読む。
     * @param fromQuery 照合に成功したときだけ後続行を読める状態で返す。
     */
    void openSymbolRows(M5ObservationQuery &fromQuery, const int fromHandle, const string fromSql,
            const M5ObservationReadRequest &fromRequest,
            const long fromRunId, string &toRows) {
        toRows = "";
        if (this.symbolCheckDisabled) {
            return;
        }

        int request = DatabasePrepare(fromHandle, M5ObservationSqlBuilder::buildSymbolSql(fromSql));
        if (request == INVALID_HANDLE) {
            this.symbolCheckDisabled = true;

            return;
        }

        fromQuery.attach(request);
        bool success = fromQuery.bindRange(fromRunId, fromRequest.symbol, fromRequest.mode, fromRequest.server,
            fromRequest.startTime, fromRequest.endTime, fromRequest.knownTime) && DatabaseRead(request)
            && DatabaseColumnType(request, M5_OBS_COL_BAR_TIME) == DATABASE_FIELD_TYPE_NULL;
        if (!success) {
            fromQuery.close();

            return;
        }

        if (!DatabaseColumnText(request, M5_OBS_COL_MARKER_RUN_UID + 1, toRows) || StringLen(toRows) > 1048576) {
            toRows = "";
        }
    }

    /**
     * 読取条件と全マーカー行が一致した場合のみ、DB更新番号の最終確認へ進める。
     */
    bool matches(const M5ObservationReadRequest &fromRequest, const long fromRunId, const long fromMaxId,
            const bool fromSameSignature, const string fromRows) const {
        return fromRequest.compareSymbol && fromSameSignature && fromRunId == fromRequest.cachedRunId
            && fromMaxId >= fromRequest.previousMaxId && fromRows != "" && fromRows == this.symbolRows;
    }

    /**
     * コミット後に採用する。部分読込の空文字は前回の照合結果を無効にする。
     */
    void accept(const string fromRows) {
        this.symbolRows = fromRows;
    }

private:
    /** 前回のH1一覧を同じトランザクションで照合した結果。差分読込時は破棄する。 */
    string symbolRows;

    /** 当該接続で照合SQLを利用できない場合true。 */
    bool symbolCheckDisabled;
};

#endif // MSTNG_M5_OBSERVATION_SYMBOL_SNAPSHOT_MQH

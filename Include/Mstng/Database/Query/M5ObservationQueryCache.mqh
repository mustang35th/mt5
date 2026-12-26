//+------------------------------------------------------------------+
//|                                      M5ObservationQueryCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_QUERY_CACHE_MQH
#define MSTNG_M5_OBSERVATION_QUERY_CACHE_MQH

#include <Mstng\Database\Query\M5ObservationSqlBuilder.mqh>

/**
 * 同一接続で検査済みの列構成と、それに対応する保存観測のSQL文字列をまとめる。
 * クエリのハンドルや、読取確定後の詳細表示の状態は保持しない。
 */
struct M5ObservationQueryCache {
    /** SQLの生成時に確認した同一接続のスキーマ番号。0は再利用不可。 */
    long querySchemaVersion;

    /** 検証した4テーブルの列構成を連結した差分判定用の署名。 */
    string columnSignature;

    /** 列構成に対応するRun選択SQL。 */
    string runSql;

    /** 列構成に対応する親観測と7足の取得SQL。 */
    string recordsSql;

    /** マーカー・ホバー用、または非表示時の移動候補用SQL。 */
    string markerSql;

    /** 完全なH1単位で読み込む場合のマーカーSQL。 */
    string hourlySql;

    /** H1マーカーの銘柄照合と取得をまとめたSQL。 */
    string symbolSql;

    /** 新規観測の範囲とID上限の取得SQL。 */
    string insertedRangeSql;

    /**
     * 接続またはスキーマが変わったときに全SQLを破棄する。
     */
    void clear() {
        this.querySchemaVersion = 0;
        this.columnSignature = "";
        this.runSql = "";
        this.recordsSql = "";
        this.markerSql = "";
        this.hourlySql = "";
        this.symbolSql = "";
        this.insertedRangeSql = "";
    }

    /**
     * スキーマ番号が取得できない場合は毎回列を検査する。
     */
    bool matches(const long fromVersion) const {
        return fromVersion > 0 && fromVersion == this.querySchemaVersion;
    }

    /**
     * 列検査の成功後にだけ生成し、H1代表行の定義を一覧と銘柄照合で共有する。
     */
    void build(const long fromSchemaVersion, const string fromRunColumns, const string fromObservationColumns,
            const string fromFrameColumns, const string fromMetricsColumns, const bool fromHasRunIndex, const bool fromHasSymbolBarIndex,
            const int fromNavigationSeconds = 0) {
        this.columnSignature = fromRunColumns + "|" + fromObservationColumns + "|" + fromFrameColumns + "|" + fromMetricsColumns;
        this.runSql = M5ObservationSqlBuilder::buildRunSql(fromMetricsColumns, fromHasRunIndex);
        this.recordsSql = M5ObservationSqlBuilder::buildRecordsSql(fromRunColumns, fromObservationColumns,
            fromFrameColumns, fromMetricsColumns, false, false, fromNavigationSeconds > 0 && fromHasSymbolBarIndex);
        this.insertedRangeSql = M5ObservationSqlBuilder::buildInsertedRangeSql();
        this.querySchemaVersion = fromSchemaVersion;
        if (fromNavigationSeconds > 0) {
            string rows = M5ObservationSqlBuilder::buildRecordRows(fromRunColumns, fromObservationColumns,
                fromFrameColumns, fromMetricsColumns, true, false, fromHasSymbolBarIndex, fromNavigationSeconds);
            this.markerSql = M5ObservationSqlBuilder::orderRecords(rows);
            this.hourlySql = "";
            this.symbolSql = "";

            return;
        }

        this.markerSql = M5ObservationSqlBuilder::buildRecordsSql(fromRunColumns, fromObservationColumns,
            fromFrameColumns, fromMetricsColumns, true, false, fromHasSymbolBarIndex);

        string hourlyRows = M5ObservationSqlBuilder::buildRecordRows(fromRunColumns, fromObservationColumns,
            fromFrameColumns, fromMetricsColumns, true, true, fromHasSymbolBarIndex);
        this.hourlySql = M5ObservationSqlBuilder::orderRecords(hourlyRows);
        this.symbolSql = M5ObservationSqlBuilder::buildSymbolSql(hourlyRows);
    }
};

#endif // MSTNG_M5_OBSERVATION_QUERY_CACHE_MQH

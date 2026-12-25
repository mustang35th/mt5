//+------------------------------------------------------------------+
//|                                       M5ObservationSymbolSql.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_SYMBOL_SQL_MQH
#define MSTNG_M5_OBSERVATION_SYMBOL_SQL_MQH

/**
 * 銘柄ごとの変更照合とマーカー取得で同じ検索結果を共有する。
 */
class M5ObservationSymbolSql {
public:
    /**
     * マーカーの全列を同じ順序で直列化する。欠損値と空文字、価格の微差を区別する。
     * JSON関数のない環境では通常読込に戻す。
     */
    static string buildSymbolSql(const string fromMarkerSql) {
        string sql = "WITH markerRows(obs,run,bar,jst,captured,metrics,frame,tf,ord,wave,subIdx,subLabel,original,";
        sql += "up,buy,confirmed,added,pointTime,rate,anchor,phase,frames,version,inputs,isAnchor,snapshot,uid) ";
        sql += "AS MATERIALIZED (" + fromMarkerSql + "), stamp AS (SELECT group_concat(item,'') FROM (";
        sql += "SELECT json_array(obs,run,bar,jst,captured,metrics,frame,tf,ord,wave,subIdx,subLabel,original,";
        sql += "up,buy,confirmed,added,pointTime,CASE WHEN rate IS NULL THEN NULL ELSE printf('%!.26g',rate) END,";
        sql += "anchor,phase,frames,version,inputs,isAnchor,snapshot,uid) AS item FROM markerRows ORDER BY bar,obs,ord,frame)) ";

        // 観測行の時刻は必ず正数。時刻NULLの照合行を先に返し、不一致時は同じ結果を続けて読む。
        sql += "SELECT NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,";
        sql += "NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,stamp.* FROM stamp ";
        sql += "UNION ALL SELECT markerRows.*,NULL FROM markerRows ORDER BY 3,1";

        return sql;
    }
};

#endif // MSTNG_M5_OBSERVATION_SYMBOL_SQL_MQH

//+------------------------------------------------------------------+
//|                                        AlertMarkerSqlBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ALERT_MARKER_SQL_BUILDER_MQH
#define MSTNG_ALERT_MARKER_SQL_BUILDER_MQH

/**
 * アラート一覧と差分読込のSQLを組み立てる。
 * テーブルと列の確認、パラメーターのバインド、読取トランザクションは呼び出し元が管理する。
 */
class AlertMarkerSqlBuilder {
public:
    /**
     * 補正テーブルの有無と必須列の不足を区別し、採用分析の時間足を一覧へ結合する。
     * バインド順はZigZagElliotAlertHistoryReader::selectMarkersに対応する。
     */
    static string build(const bool fromHasCorrections, const string fromCorrectionProjection,
            const string fromOriginalFrames, const string fromCorrectedFrames) {
        string correctionProjection = "NULL,'',0,'','',''";
        string correctionJoin = "";
        string selectedFrameKind = "0";
        if (fromHasCorrections) {
            if (fromCorrectionProjection == "") {
                correctionProjection = "'INCOMPLETE','',0,'','',''";
            } else {
                correctionProjection = fromCorrectionProjection;
                correctionJoin = " LEFT JOIN zigzag_elliot_alert_corrections c ON c.alert_id=a.id";
                selectedFrameKind = "CASE WHEN c.correction_status='APPLIED' AND c.selected_analysis='CORRECTED' THEN 1 ELSE 0 END";
            }
        }

        string frameSource = combineFrames(fromOriginalFrames, fromCorrectedFrames);
        string sql = "WITH candidates AS (SELECT id,run_id,current_bar_time,server_time,jst_time,side,is_entry,entry_result,alert_text,market_signal_key FROM zigzag_elliot_alerts ";
        sql += "WHERE symbol_name=?1 AND time_frame=?9 AND is_alert=1 ";
        sql += "AND (?2=0 OR run_id=?2) AND (?3=0 OR current_bar_time>=?3) ";
        sql += "AND (?4=0 OR current_bar_time<?4) AND (?5=0 OR is_entry=1) ";
        sql += "AND (?6='' OR EXISTS(SELECT 1 FROM zigzag_elliot_alert_runs r WHERE r.id=run_id AND r.source_mode=?6)) ";
        sql += "AND (?7='' OR EXISTS(SELECT 1 FROM zigzag_elliot_alert_runs r WHERE r.id=run_id AND r.source_server=?7)) ";
        sql += "AND (?8=0 OR (current_bar_time<=?8 AND server_time<=?8))) ";
        sql += ",scoped AS (SELECT * FROM candidates WHERE ?10=1 OR run_id=(SELECT MAX(run_id) FROM candidates)) ";
        // 通常版の全RunとM1では同じ市場シグナルを最新の1件に絞る。キーのない旧記録は残す。
        sql += ",ranked AS (SELECT a.*,ROW_NUMBER() OVER (PARTITION BY market_signal_key ORDER BY server_time DESC,id DESC) AS signal_rank FROM scoped a) ";
        sql += ",selected AS (SELECT * FROM ranked WHERE ((?9<>1 AND ?10=0) OR COALESCE(market_signal_key,'')='' OR signal_rank=1) ";
        sql += "AND (?11=0 OR current_bar_time>=?11)) ";
        sql += "SELECT a.id,a.run_id,a.current_bar_time,a.server_time,a.jst_time,a.side,a.is_entry,a.entry_result,a.alert_text,";
        sql += "(SELECT CASE WHEN COUNT(*)=1 THEN current_open ELSE NULL END ";
        sql += "FROM zigzag_elliot_alert_timeframes WHERE alert_id=a.id AND time_frame=?9),";
        sql += correctionProjection + ",tf.time_frame,tf.is_buy,tf.is_ema200_buy,tf.is_ema200_sell,"
            + "tf.latest_elliot_label,tf.latest_sub_elliot_index,tf.latest_sub_elliot_label,tf.is_wave_confirmed,tf.original_wave";
        sql += " FROM selected a" + correctionJoin;
        sql += " LEFT JOIN (" + frameSource + ") tf ON tf.alert_id=a.id AND tf.corrected=" + selectedFrameKind;
        sql += " ORDER BY a.current_bar_time,a.id,tf.time_frame";

        return sql;
    }

    /**
     * 旧形式で欠けた列はNULLのまま残し、最新ポイントが一意に対応する場合だけ元ラベルを取得する。
     */
    static string frameSource(const string fromTable, const bool fromCorrected, const string fromColumns,
            const string fromPointTable, const string fromPointColumns) {
        string fields[] = {"time_frame", "is_buy", "is_ema200_buy", "is_ema200_sell", "latest_elliot_label",
            "latest_sub_elliot_index", "latest_sub_elliot_label", "is_wave_confirmed"};
        string sql = "SELECT sourceFrame.alert_id," + IntegerToString((int)fromCorrected) + " AS corrected";
        for (int i = 0; i < ArraySize(fields); i++) {
            sql += ",";
            if (StringFind(fromColumns, "," + fields[i] + ",") >= 0) {
                sql += "sourceFrame." + fields[i];
            } else {
                sql += "NULL AS " + fields[i];
            }
        }

        string originalWave = "NULL";
        if (StringFind(fromColumns, ",id,") >= 0 && StringFind(fromColumns, ",latest_elliot_label,") >= 0
                && StringFind(fromColumns, ",latest_sub_elliot_index,") >= 0
                && StringFind(fromColumns, ",latest_sub_elliot_label,") >= 0
                && StringFind(fromPointColumns, ",alert_timeframe_id,") >= 0
                && StringFind(fromPointColumns, ",is_latest,") >= 0
                && StringFind(fromPointColumns, ",is_original_elliot_available,") >= 0
                && StringFind(fromPointColumns, ",org_elliot_label,") >= 0
                && StringFind(fromPointColumns, ",elliot_label,") >= 0
                && StringFind(fromPointColumns, ",sub_elliot_index,") >= 0
                && StringFind(fromPointColumns, ",sub_elliot_label,") >= 0) {
            originalWave = "(SELECT CASE WHEN COUNT(*)=1 AND MAX(point.is_original_elliot_available)=1"
                + " AND MAX(point.elliot_label)=sourceFrame.latest_elliot_label"
                + " AND MAX(point.sub_elliot_index)=sourceFrame.latest_sub_elliot_index"
                + " AND MAX(point.sub_elliot_label)=sourceFrame.latest_sub_elliot_label"
                + " THEN MAX(point.org_elliot_label) ELSE NULL END FROM " + fromPointTable + " point"
                + " WHERE point.alert_timeframe_id=sourceFrame.id AND point.is_latest=1)";
        }
        sql += "," + originalWave + " AS original_wave FROM " + fromTable + " sourceFrame";

        return sql;
    }

    /**
     * 差分範囲に検索候補が存在するか、Runやエントリーの条件を適用する前に確認する。
     */
    static string getMarkerTailSql() {
        string sql = "SELECT 1 FROM zigzag_elliot_alerts WHERE symbol_name=?1 AND time_frame=?2 ";
        sql += "AND current_bar_time>=?3 AND current_bar_time<=?4 AND server_time<=?4 AND is_alert=1 LIMIT 1";

        return sql;
    }

    /**
     * 読取中の保存ID上限を取得する。
     */
    static string getMarkerMaxIdSql() {
        return "SELECT COALESCE(MAX(id),0) FROM zigzag_elliot_alerts";
    }

    /**
     * 追加IDと既知時刻の進行で新たに見える行を調べる。M1は同一キーの旧行まで戻す。
     * Run等はここでは絞らず、安全側に範囲を広げてから通常の選択条件を適用する。
     */
    static string getMarkerChangeStartSql() {
        string sql = "WITH changed AS (SELECT current_bar_time,market_signal_key FROM zigzag_elliot_alerts ";
        sql += "WHERE symbol_name=?1 AND time_frame=?2 AND (id>?3 ";
        sql += "OR (current_bar_time>?4 AND current_bar_time<=?5) OR (server_time>?4 AND server_time<=?5))) ";
        sql += "SELECT COALESCE(MIN(current_bar_time),-1) FROM (SELECT current_bar_time FROM changed ";
        sql += "UNION ALL SELECT a.current_bar_time FROM zigzag_elliot_alerts a ";
        sql += "WHERE ?2=1 AND a.symbol_name=?1 AND a.time_frame=?2 AND a.market_signal_key IN ";
        sql += "(SELECT market_signal_key FROM changed WHERE COALESCE(market_signal_key,'')<>''))";

        return sql;
    }

private:
    /**
     * 対象IDの時間足だけを結合し、両テーブルが使えない場合も同じ列構成を返す。
     */
    static string combineFrames(const string fromOriginalFrames, const string fromCorrectedFrames) {
        string originalFrames = fromOriginalFrames;
        string correctedFrames = fromCorrectedFrames;
        string frameFilter = " WHERE alert_id IN (SELECT id FROM selected)";
        if (originalFrames != "") {
            originalFrames += frameFilter;
        }
        if (correctedFrames != "") {
            correctedFrames += frameFilter;
        }
        string frameSource = originalFrames;
        if (correctedFrames != "") {
            if (frameSource != "") {
                frameSource += " UNION ALL ";
            }
            frameSource += correctedFrames;
        }
        if (frameSource == "") {
            frameSource = "SELECT NULL AS alert_id,0 AS corrected,NULL AS time_frame,NULL AS is_buy,"
                + "NULL AS is_ema200_buy,NULL AS is_ema200_sell,NULL AS latest_elliot_label,"
                + "NULL AS latest_sub_elliot_index,NULL AS latest_sub_elliot_label,NULL AS is_wave_confirmed,"
                + "NULL AS original_wave WHERE 0";
        }

        return frameSource;
    }
};

#endif // MSTNG_ALERT_MARKER_SQL_BUILDER_MQH

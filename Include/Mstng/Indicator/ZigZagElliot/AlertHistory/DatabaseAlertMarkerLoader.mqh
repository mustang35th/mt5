//+------------------------------------------------------------------+
//|                                    DatabaseAlertMarkerLoader.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_ALERT_MARKER_LOADER_MQH
#define MSTNG_DATABASE_ALERT_MARKER_LOADER_MQH

#include <Mstng\Common\AlertDisplayTiming.mqh>
#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Database\Query\ZigZagElliotAlertHistoryReader.mqh>
#include <Mstng\Indicator\ZigZagElliot\AlertHistory\DatabaseAlertMarkerUpdater.mqh>
#include <Mstng\Indicator\ZigZagElliot\AlertHistory\DatabaseAlertReaderSession.mqh>
#include <Mstng\Indicator\ZigZagElliot\AlertHistory\DatabaseAlertReadState.mqh>
#include <Mstng\Indicator\ZigZagElliot\AlertHistory\DatabaseAlertYearReader.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotDisplaySource.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Indicator\ZigZagElliotAlertHistory\ZigZagElliotAlertHistoryConfig.mqh>

/**
 * 保存アラートの一覧・詳細で使用する検索設定と一覧の抽出範囲。
 */
struct DatabaseAlertMarkerSearch {
    /** 表示用検索条件。 */
    ZigZagElliotAlertHistoryConfig config;

    /** 表示開始日を含む時刻。 */
    datetime startTime;

    /** 表示終了日の翌日を含まない時刻。 */
    datetime endTime;

    /** 条件に一致する全Runを毎回読み取る場合true。 */
    bool allRuns;

    /** LIVEまたはTESTER。 */
    string sourceMode;

    /**
     * 保存アラートの検索条件を設定する。全Runでは指定IDを無視し、M1ではENTRYだけを表示する。
     */
    bool configureSearch(const ENUM_TIMEFRAMES fromTimeFrame, const ZigZagElliotConfig &fromConfig,
            string &fromError) {
        this.config.databaseFileName = fromConfig.mtf3In3AlertDatabaseFileName;
        this.config.useCommonFolder = fromConfig.mtf3In3AlertDatabaseUseCommonFolder;

        this.allRuns = fromConfig.databaseAlertDisplayRunScope == DATABASE_ALERT_RUN_ALL;
        this.config.runId = fromConfig.databaseAlertDisplayRunId;
        if (this.allRuns) {
            this.config.runId = 0;
        }

        this.config.startDate = fromConfig.databaseAlertDisplayStartDate;
        this.config.endDate = fromConfig.databaseAlertDisplayEndDate;
        this.config.entryOnly = fromConfig.databaseAlertDisplayEntryOnly;
        if (fromTimeFrame == PERIOD_M1) {
            this.config.entryOnly = true;
        }

        if (!ZigZagElliotConfig::supportsDatabaseAlertDisplay(fromTimeFrame)
                || (fromConfig.databaseAlertDisplayRunScope != DATABASE_ALERT_RUN_SELECTED
                    && fromConfig.databaseAlertDisplayRunScope != DATABASE_ALERT_RUN_ALL)) {
            fromError = "DBアラート表示の時間足・Run対象を確認してください。";

            return false;
        }

        if (!this.config.getPeriod(this.startTime, this.endTime, fromError)) {
            return false;
        }

        this.sourceMode = ZigZagElliotDisplaySource::resolveMode(false);

        return true;
    }
};

/**
 * 保存アラートの一覧を読み込み、取得した差分を表示用配列に反映する。
 * 一覧と詳細の接続は共有し、差分位置の確定と表示の更新は呼出側で行う。
 */
class DatabaseAlertMarkerLoader {
public:
    /**
     * 今回の検索設定と前回成功時の差分情報からマーカー読込条件を組み立てる。
     * 今回の既知時刻はbeginRead後の値を使い、前回の既知時刻とは区別する。
     */
    static void buildMarkerReadRequest(const MarketContext &fromMarketContext, const DatabaseAlertMarkerSearch &fromSearch,
            DatabaseAlertReadState &fromState, const datetime fromRefreshTime, const datetime fromPreviousKnownTime,
            AlertMarkerReadRequest &fromRequest) {
        fromRequest.symbol = fromMarketContext.symbolName;
        fromRequest.runId = fromState.getReadRunId(fromSearch.allRuns, fromSearch.config.runId);
        fromRequest.startTime = fromSearch.startTime;
        fromRequest.endTime = fromSearch.endTime;
        fromRequest.entryOnly = fromSearch.config.entryOnly;
        fromRequest.sourceMode = fromSearch.sourceMode;
        fromRequest.sourceServer = fromState.getSourceServer();
        fromRequest.knownTime = fromState.getKnownTime();
        fromRequest.timeFrame = fromMarketContext.timeFrame;
        fromRequest.allRuns = fromSearch.allRuns;
        fromRequest.refreshTime = fromRefreshTime;
        fromRequest.previousKnownTime = fromPreviousKnownTime;
        fromRequest.previousMaxId = fromState.getMaxId();
        fromRequest.previousSchemaVersion = fromState.getSchemaVersion();
    }

    /**
     * 対象Runの差分を取得し、マーカー配列への反映まで成功した場合だけtrueを返す。
     * 読取失敗時は既存表示を残す。配列の確保に失敗した場合は不完全な配列を破棄する。
     */
    static bool load(DatabaseAlertReaderSession &fromSession, const ZigZagElliotAlertHistoryConfig &fromConfig,
            DatabaseAlertReadState &fromState, const AlertMarkerReadRequest &fromRequest,
            ZigZagElliotAlertHistoryMarker &fromMarkers[], AlertMarkerReadResult &fromResult,
            AlertDisplayTiming *fromTiming = NULL) {
        fromResult.markersUnchanged = false;
        ZigZagElliotAlertHistoryMarker loadedMarkers[];
        AlertDisplayTiming::mark(fromTiming, alertDisplayOther);
        bool loaded = false;
        if (fromConfig.firstYear > 0 && fromRequest.sourceMode == "LIVE") {
            loaded = DatabaseAlertYearReader::read(fromSession, fromConfig, fromRequest, fromResult,
                loadedMarkers, fromTiming);
        } else if (fromSession.ensureReader(fromConfig, fromResult.error)) {
            AlertDisplayTiming::mark(fromTiming, alertDisplayConnection);
            loaded = fromSession.getReader().readMarkerChanges(fromRequest, fromResult, loadedMarkers, fromTiming);
        }

        AlertDisplayTiming::mark(fromTiming, alertDisplayQuery);
        if (!loaded) {
            DatabaseAlertMarkerLoader::closeReader(fromSession, fromState);

            return false;
        }

        // 時刻順の既存配列に置換対象がなく、取得結果も空なら削除も追加もない。
        int count = ArraySize(fromMarkers);
        if (fromResult.readStart > 0 && ArraySize(loadedMarkers) == 0
                && (count == 0 || fromMarkers[count - 1].barTime < fromResult.readStart)) {
            fromResult.markersUnchanged = true;

            return true;
        }

        bool merged = DatabaseAlertMarkerUpdater::mergeMarkerChanges(fromMarkers, loadedMarkers, fromResult.readStart);
        AlertDisplayTiming::mark(fromTiming, alertDisplayMerge);
        if (!merged) {
            fromState.invalidate();
            ArrayFree(fromMarkers);
            fromResult.error = "DBアラート表示のメモリを確保できません。";

            return false;
        }

        return true;
    }

    /**
     * 接続と列情報を解放し、次の一覧取得を全体照合へ戻す。表示キャッシュは変更しない。
     */
    static void closeReader(DatabaseAlertReaderSession &fromSession, DatabaseAlertReadState &fromState) {
        fromSession.closeReader();
        fromState.invalidate();
    }
};

#endif // MSTNG_DATABASE_ALERT_MARKER_LOADER_MQH

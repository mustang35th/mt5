//+------------------------------------------------------------------+
//|                                      DatabaseAlertYearReader.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_ALERT_YEAR_READER_MQH
#define MSTNG_DATABASE_ALERT_YEAR_READER_MQH

#include <Mstng\Database\DatabaseYearSearch.mqh>
#include <Mstng\Indicator\ZigZagElliot\AlertHistory\DatabaseAlertReaderSession.mqh>

/**
 * 通常チャートの保存マーカーを年別に読み、選択Runまたは全Runの時刻順一覧にする。
 */
class DatabaseAlertYearReader {
public:
    /**
     * 読取対象の年を選択する。過年度を含む全件照合でも差分位置は最新DBで管理する。
     */
    static bool read(DatabaseAlertReaderSession &fromSession, const ZigZagElliotAlertHistoryConfig &fromConfig,
            const AlertMarkerReadRequest &fromRequest, AlertMarkerReadResult &fromResult,
            ZigZagElliotAlertHistoryMarker &fromRows[], AlertDisplayTiming *fromTiming) {
        int first = fromConfig.firstYear;
        datetime end = fromRequest.knownTime + 1;
        if (fromRequest.endTime > 0) {
            end = MathMin(end, fromRequest.endTime);
        }

        DatabaseYearSearch search;
        search.initialize(first, fromRequest.startTime, end, fromConfig.runId,
            fromSession.pinnedYear, fromRequest.knownTime);
        int latest = search.next();
        if (latest < 0 || fromRequest.startTime >= end) {
            ZeroMemory(fromResult);

            return true;
        }

        if (fromConfig.runId > 0) {
            fromSession.pinnedYear = latest;
        }

        AlertMarkerReadRequest request = fromRequest;
        if (latest != fromSession.rangeYear) {
            request.refreshTime = 0;
            request.runId = fromConfig.runId;
        }

        ZeroMemory(fromResult);
        fromResult.schemaVersion = -1;
        for (int year = latest; year >= 0; year = search.next()) {
            ZigZagElliotAlertHistoryConfig config = fromConfig;
            config.databaseFileName = DatabaseYear::path(fromConfig.databaseFileName, year);
            if (!DatabaseYear::exists(config.databaseFileName, config.useCommonFolder)) {
                continue;
            }

            AlertMarkerReadRequest part = request;
            part.endTime = DatabaseYear::endOfRange(year, first, end);
            if (year > 0) {
                datetime january = DatabaseYear::endOfRange(year - 1, first, end);
                part.startTime = MathMax(january, part.startTime);
            }

            if (part.startTime >= part.endTime) {
                continue;
            }

            if (year != latest) {
                part.refreshTime = 0;
                part.runId = fromConfig.runId;
            } else if (part.refreshTime < part.startTime) {
                part.refreshTime = 0;
            }

            AlertMarkerReadResult result;
            ZigZagElliotAlertHistoryMarker rows[];
            if (!fromSession.ensureReader(config, fromResult.error)) {
                return false;
            }

            AlertDisplayTiming::mark(fromTiming, alertDisplayConnection);
            if (!fromSession.getReader().readMarkerChanges(part, result, rows, fromTiming)) {
                fromResult.error = result.error;

                return false;
            }

            if (year == latest) {
                fromResult = result;
                fromResult.markersUnchanged = false;
            }

            if (!prepend(year, rows, fromRows)) {
                fromResult.error = "年別アラート一覧のIDまたはメモリを確認してください。";

                return false;
            }

            if (fromResult.readStart > 0 || (!request.allRuns && ArraySize(rows) > 0)) {
                break;
            }
        }

        fromSession.rangeYear = latest;

        return true;
    }

    /**
     * 表示専用キーをSQLiteのローカルIDへ戻す。
     */
    static long localId(const long fromKey) {
        return fromKey % 1000000000000000;
    }

    /**
     * 一覧と同じ年の接続を確認する。
     */
    static bool openDetail(DatabaseAlertReaderSession &fromSession, const ZigZagElliotAlertHistoryConfig &fromConfig,
            const long fromKey, string &fromError) {
        ZigZagElliotAlertHistoryConfig config = fromConfig;
        int year = (int)(fromKey / 1000000000000000);
        config.databaseFileName = DatabaseYear::path(config.databaseFileName, year);

        return fromSession.ensureReader(config, fromError);
    }

private:
    /**
     * 上位4桁を年、下位15桁をIDとし、旧DBのIDはそのままにする。DBの値は変更しない。
     */
    static bool prepend(const int fromYear, const ZigZagElliotAlertHistoryMarker &fromRows[],
            ZigZagElliotAlertHistoryMarker &fromOutput[]) {
        int count = ArraySize(fromRows);
        if (count == 0) {
            return true;
        }

        int size = ArraySize(fromOutput);
        if (ArrayResize(fromOutput, size + count) != size + count) {
            return false;
        }

        for (int i = size - 1; i >= 0; i--) {
            fromOutput[i + count] = fromOutput[i];
        }

        for (int i = 0; i < count; i++) {
            if (fromRows[i].alertId <= 0 || fromRows[i].alertId >= 1000000000000000) {
                return false;
            }

            fromOutput[i] = fromRows[i];
            fromOutput[i].alertId += (long)fromYear * 1000000000000000;
        }

        return true;
    }
};

#endif // MSTNG_DATABASE_ALERT_YEAR_READER_MQH

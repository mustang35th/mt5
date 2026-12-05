//+------------------------------------------------------------------+
//|                                       ElliotWaveCoverageProbe.mq5 |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//+------------------------------------------------------------------+
#property strict
#property version "1.10"

/** 隔離した分析Profileから参照する検証専用上限。 */
int waveCoverageLimit = 5;

#include <Mstng\Elliot\Analysis\ElliotHistoryRangePreparation.mqh>
#include <Mstng\Elliot\Elliot.mqh>

/** 検証対象。チャート銘柄に依存せず比較条件を固定する。 */
input string probeSymbol = "USDJPY";

/** 1時間足あたりの要求バー数上限。超過は未検証として記録する。 */
input int probeMaxBars = 500000;

/** 下位分析の履歴準備を試す最大回数。待機は各200ms。 */
input int probeHistoryPasses = 10;

/**
 * ポイント列の最古・最新時刻と要素数を取得する。
 */
void inspectPoints(CArrayObj &fromPoints, datetime &fromOldest,
    datetime &fromNewest, int &fromCount) {
    for (int i = 0; i < fromPoints.Total(); i++) {
        ZigZagPoint *point = fromPoints.At(i);
        if (CheckPointer(point) == POINTER_INVALID || point.barTime <= 0) {
            continue;
        }

        if (fromOldest == 0 || point.barTime < fromOldest) {
            fromOldest = point.barTime;
        }

        if (point.barTime > fromNewest) {
            fromNewest = point.barTime;
        }

        fromCount++;
    }
}

/**
 * 取得できなかった時刻を空欄とし、取得時刻はサーバー時刻で記録する。
 */
string formatTime(const datetime fromTime) {
    if (fromTime <= 0) {
        return "";
    }

    return TimeToString(fromTime, TIME_DATE | TIME_SECONDS);
}

/**
 * 1設定のMN1からM1までを実行する。失敗した上位足より下位は実行しない。
 * 売買、DB更新、チャート描画は行わない。
 */
void runCase(const int fromFile, const int fromPass, const int fromLimit) {
    waveCoverageLimit = fromLimit;
    ENUM_TIMEFRAMES frames[] = {PERIOD_MN1, PERIOD_W1, PERIOD_D1,
        PERIOD_H4, PERIOD_H1, PERIOD_M15, PERIOD_M5, PERIOD_M1};
    CArrayObj results;
    Elliot *higher = NULL;
    Logger logger(LOG_INFO);
    bool parentFailed = false;
    MqlTick startTick;
    SymbolInfoTick(probeSymbol, startTick);

    for (int i = 0; i < ArraySize(frames) && !IsStopped(); i++) {
        MarketContext context(probeSymbol, frames[i]);
        int parents = 0;
        int usedParents = 0;
        int requested = ZigZagElliotAnalysisProfile::getZigZagHighestMaxBars();
        if (!parentFailed && higher != NULL) {
            parents = higher.waveList.Total();
            usedParents = (int)MathMin(parents, fromLimit);
        }

        string status = "OK";
        bool success = false;
        int attempts = 0;
        int historyAttempts = 0;
        int historyError = 0;
        int preparedBars = 0;
        datetime requiredStart = 0;
        string historyStatus = "NOT_REQUIRED";
        ulong started = GetTickCount64();
        Elliot *elliot = new Elliot(context);
        if (parentFailed) {
            status = "PARENT_FAILED";
            historyStatus = "NOT_RUN";
            requested = 0;
        } else if (higher != NULL) {
            Wave *oldest = higher.getOldestWave();
            ZigZagPoint *startPoint = NULL;
            if (CheckPointer(oldest) != POINTER_INVALID) {
                startPoint = oldest.zigZagPointList.At(0);
            }

            if (CheckPointer(startPoint) == POINTER_INVALID) {
                status = "INVALID_PARENT";
                historyStatus = status;
            } else {
                requiredStart = startPoint.barTime;
                for (int j = 0; j < probeHistoryPasses && !IsStopped(); j++) {
                    historyAttempts++;
                    if (ElliotHistoryRangePreparation::tryPrepare(context,
                            requiredStart, startTick.time, probeMaxBars,
                            preparedBars, historyStatus, historyError)) {
                        break;
                    }

                    if (!ElliotHistoryRangePreparation::isRetryable(historyStatus)) {
                        break;
                    }

                    if (j + 1 < probeHistoryPasses) {
                        Sleep(200);
                    }
                }

                if (historyStatus != "READY") {
                    status = historyStatus;
                }
            }

            requested = 0;
            if (status == "OK") {
                requested = ElliotWithHigherUtil::getBars(logger, higher, context);
            }
        }

        ulong loadElapsed = GetTickCount64() - started;
        if (status == "OK" && requested <= 0) {
            status = "INVALID_REQUEST";
        }

        if (status == "OK" && requested > probeMaxBars) {
            status = "BAR_BUDGET";
        }

        if (status == "OK" && !IsStopped()) {
            MqlRates preload[];
            CopyRates(probeSymbol, frames[i], 0, (int)MathMax(requested, 1100), preload);
            ArrayFree(preload);
            OscillatorHandlePool pool(context);
            for (int j = 0; j < 5 && !IsStopped(); j++) {
                attempts++;
                elliot.resetForAnalysis();
                success = elliot.analyze(higher, GetPointer(pool));
                if (success) {
                    break;
                }

                Sleep(200);
            }

            if (!success) {
                status = "ANALYSIS_FAILED";
            }
        }

        ulong elapsed = GetTickCount64() - started;
        int pointCount = 0;
        int orgCount = 0;
        datetime oldest = 0;
        datetime newest = 0;
        datetime orgOldest = 0;
        datetime orgNewest = 0;
        if (success) {
            for (int j = 0; j < elliot.waveList.Total(); j++) {
                Wave *wave = elliot.waveList.At(j);
                inspectPoints(wave.zigZagPointList, oldest, newest, pointCount);
                inspectPoints(wave.orgZigZagPointList, orgOldest, orgNewest, orgCount);
            }
        }

        MqlTick endTick;
        SymbolInfoTick(probeSymbol, endTick);
        bool sameQuote = startTick.time_msc == endTick.time_msc
            && startTick.bid == endTick.bid && startTick.ask == endTick.ask;
        int available = Bars(probeSymbol, frames[i]);
        datetime firstBar = (datetime)SeriesInfoInteger(probeSymbol, frames[i], SERIES_FIRSTDATE);
        FileWrite(fromFile, fromPass, fromLimit, probeSymbol, EnumToString(frames[i]),
            status, attempts, parents, usedParents, requested, available,
            formatTime(firstBar), elliot.waveList.Total(), pointCount,
            formatTime(oldest), formatTime(newest), orgCount, formatTime(orgOldest),
            elapsed, MQLInfoInteger(MQL_MEMORY_USED), TerminalInfoInteger(TERMINAL_MEMORY_USED),
            formatTime(startTick.time), sameQuote, elliot.isBuy,
            formatTime(requiredStart), historyStatus, historyError, preparedBars,
            historyAttempts, TerminalInfoInteger(TERMINAL_MAXBARS), loadElapsed);
        FileFlush(fromFile);
        PrintFormat("INFO WaveCoverage pass=%d limit=%d frame=%s status=%s waves=%d oldest=%s ms=%I64u",
            fromPass, fromLimit, EnumToString(frames[i]), status,
            elliot.waveList.Total(), formatTime(oldest), elapsed);
        if (!results.Add(elliot)) {
            delete elliot;
            break;
        }

        if (!success) {
            parentFailed = true;
        } else {
            higher = elliot;
        }
    }
}

/**
 * 5・10・20・50 Waveを往復順で比較する。
 * Profileを隔離置換してビルドすること。通常のIncludeでの実行は拒否する。
 */
void OnStart() {
    if (probeMaxBars <= 0 || probeHistoryPasses < 1 || probeHistoryPasses > 30) {
        Print("ERROR WaveCoverage invalid history preparation inputs");
        return;
    }

    waveCoverageLimit = 10;
    if (ZigZagElliotAnalysisProfile::getHigherTimeFrameWaveLimit() != 10) {
        Print("ERROR WaveCoverage isolated build is required");
        return;
    }

    waveCoverageLimit = 5;
    if (!SymbolSelect(probeSymbol, true)) {
        Print("ERROR WaveCoverage symbol is unavailable");
        return;
    }

    string filename = StringFormat("wave-coverage-%s-%I64u.csv", probeSymbol, GetTickCount64());
    int file = FileOpen(filename, FILE_WRITE | FILE_CSV | FILE_ANSI | FILE_SHARE_READ, ',', CP_UTF8);
    if (file == INVALID_HANDLE) {
        Print("ERROR WaveCoverage cannot open report");
        return;
    }

    FileWrite(file, "pass", "limit", "symbol", "frame", "status", "attempts",
        "parent_waves", "used_parent_waves", "requested_bars", "available_bars",
        "history_first", "waves", "points", "oldest", "newest", "org_points",
        "org_oldest", "elapsed_ms", "mql_memory_mb", "terminal_memory_mb",
        "quote_time", "same_quote", "is_buy", "required_start", "history_status",
        "history_error", "prepared_bars", "history_attempts", "terminal_max_bars", "load_ms");
    Print("INFO WaveCoverage START file=", filename,
        " version=", ZigZagElliotAnalysisProfile::getAnalysisVersion(),
        " highestBars=", ZigZagElliotAnalysisProfile::getZigZagHighestMaxBars());
    // pass=0は初回履歴準備を含むため速度比較から除外する。
    runCase(file, 0, 5);
    int limits[] = {5, 10, 20, 50};
    for (int i = 0; i < ArraySize(limits) && !IsStopped(); i++) {
        runCase(file, 1, limits[i]);
    }

    for (int i = ArraySize(limits) - 1; i >= 0 && !IsStopped(); i--) {
        runCase(file, 2, limits[i]);
    }

    FileClose(file);
    Print("INFO WaveCoverage COMPLETE file=", filename);
}

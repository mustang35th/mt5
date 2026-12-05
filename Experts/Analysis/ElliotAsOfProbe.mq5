//+------------------------------------------------------------------+
//|                                              ElliotAsOfProbe.mq5 |
//|                                            Copyright 2026, Mstng |
//+------------------------------------------------------------------+
/**
 * 過去の指定H1開始後の最初のティックで、MN1からH1を分析する検証専用EA。
 * 売買・既存DB更新は行わない。結果はCommon/Filesへ専用CSVで保存する。
 * 1分足OHLCまたは実ティックで実行し、終了日の異なる実行結果を比較する。
 * 単一時点の観測であり、区間の初回完了確認日時や最終確定を保証しない。
 */
#property strict
#property version "1.00"

#include <Mstng\Elliot\Analysis\ElliotHistoryRangePreparation.mqh>
#include <Mstng\Elliot\Elliot.mqh>
#include <Mstng\Util\WarmUpSeriesUtil.mqh>

/** 指定するH1開始日時。サーバー時刻。 */
input datetime probeTime = D'2026.09.09 12:00:00';

/** 同じH1内の最初のティックまで許容する秒数。遅延は別途記録する。 */
input int probeMaxDelaySeconds = 60;

/** 1時間足の分析要求本数上限。 */
input int probeMaxBars = 200000;

/** テスターモードの記録用ラベル。実際のテスター設定と一致させる。 */
input string probeModel = "M1_OHLC";

/** 共通ハンドルプール。 */
OscillatorHandlePool *probePool = NULL;

/** 上位足から順に分析する時間足。 */
ENUM_TIMEFRAMES probeFrames[] = {PERIOD_MN1, PERIOD_W1, PERIOD_D1, PERIOD_H4, PERIOD_H1};

/** 結果ファイルの共通接頭辞。 */
string probePrefix;

/** 実行結果CSV。 */
int probeRunFile = INVALID_HANDLE;

/** 時間足別の価格・履歴・判定CSV。 */
int probeFrameFile = INVALID_HANDLE;

/** 全時間足の分析後ポイントCSV。 */
int probePointFile = INVALID_HANDLE;

/** H1第1・第3・第5波の区間CSV。 */
int probeLegFile = INVALID_HANDLE;

/** 指定日時の評価を終えたか。失敗時も後続ティックで結果を上書きしない。 */
bool probeEvaluated = false;

/** 最後に準備したH1足。 */
datetime probeWarmupBar = 0;

/** 最後の準備結果。 */
string probeWarmupStatus = "NOT_RUN";

/** 初期化が完了したか。 */
bool probeInitialized = false;

/**
 * 小数の丸めによる差を避け、再比較用の値を文字列化する。
 */
string numberText(const double fromValue) { return DoubleToString(fromValue, 12); }

/**
 * Common/Filesに実行固有のCSVを開く。
 */
int openProbeFile(const string fromSuffix) {
    return FileOpen(probePrefix + fromSuffix + ".csv",
        FILE_WRITE | FILE_CSV | FILE_ANSI | FILE_COMMON | FILE_SHARE_READ, ',', CP_UTF8);
}

/**
 * 現在足のOHLCを、その時点までのM1足から再構築して照合する。
 * H1以外の未確定上位足も対象とする。日時チェックだけでは価格の先読みを検出できない。
 */
string auditCurrentBar(MarketContext &fromContext, MqlRates &fromBar,
        const datetime fromActualTime, int &toMinutes) {
    toMinutes = 0;
    if (fromBar.time <= 0 || fromBar.time > fromActualTime) {
        return "FUTURE_OR_INVALID_BAR";
    }

    MqlRates minutes[];
    ArraySetAsSeries(minutes, false);
    ResetLastError();
    int copied = CopyRates(fromContext.symbolName, PERIOD_M1,
        fromBar.time, fromActualTime, minutes);
    toMinutes = copied;
    if (copied <= 0 || copied > probeMaxBars) {
        return "M1_AUDIT_HISTORY_MISSING";
    }

    double high = minutes[0].high;
    double low = minutes[0].low;
    for (int i = 0; i < copied; i++) {
        if (minutes[i].time < fromBar.time || minutes[i].time > fromActualTime
                || (i > 0 && minutes[i].time <= minutes[i - 1].time)) {
            return "M1_AUDIT_TIME_INVALID";
        }

        high = MathMax(high, minutes[i].high);
        low = MathMin(low, minutes[i].low);
    }

    double tolerance = fromContext.getPoint() * 0.51;
    if (MathAbs(fromBar.open - minutes[0].open) > tolerance
            || MathAbs(fromBar.high - high) > tolerance
            || MathAbs(fromBar.low - low) > tolerance
            || MathAbs(fromBar.close - minutes[copied - 1].close) > tolerance) {
        return "OHLC_AUDIT_MISMATCH";
    }

    return "MATCH";
}

/**
 * ポイント全体を記録し、未来時刻・不正価格を検出する。
 * barTimeNextは区間境界なので未来の予定時刻になり得る。価格観測時刻とは区別する。
 */
bool writePoints(Elliot &fromElliot, const datetime fromActualTime) {
    bool valid = true;
    for (int i = 0; i < fromElliot.waveList.Total(); i++) {
        Wave *wave = fromElliot.waveList.At(i);
        for (int j = 0; j < wave.zigZagPointList.Total(); j++) {
            ZigZagPoint *point = wave.zigZagPointList.At(j);
            if (point.barTime <= 0 || point.barTime > fromActualTime
                    || !MathIsValidNumber(point.rate) || point.rate <= 0) {
                valid = false;
            }

            FileWrite(probePointFile, (int)fromElliot.marketContext.timeFrame, i, j,
                point.elliotIndex, point.elliotLabel, point.subElliotLabel,
                (long)point.barTime, (long)point.barTimeNext, point.barIndex,
                numberText(point.rate), numberText(point.pipsDiff), point.isPeak,
                point.isAddedPoint, point.isCorrect, wave.isMotive, wave.isUptrend, wave.isConfirmed);
        }
    }

    return valid;
}

/**
 * H1の推進波区間を記録する。後続点の存在は参考情報であり、確定と同一視しない。
 */
void writeLegs(Elliot &fromElliot) {
    double pipSize = RateUtil::getPoint(fromElliot.marketContext)
        * RateUtil::getPipInPoints(fromElliot.marketContext);
    for (int i = 0; i < fromElliot.waveList.Total(); i++) {
        Wave *wave = fromElliot.waveList.At(i);
        if (!wave.isMotive) {
            continue;
        }

        for (int j = 1; j < wave.zigZagPointList.Total(); j++) {
            ZigZagPoint *end = wave.zigZagPointList.At(j);
            if (end.elliotIndex != 1 && end.elliotIndex != 3 && end.elliotIndex != 5) {
                continue;
            }

            ZigZagPoint *start = wave.zigZagPointList.At(j - 1);
            int startIndex = j - 1;
            // 第3波の内部波i〜vは、親の第3波全体を1区間として記録する。
            while (j + 1 < wave.zigZagPointList.Total()) {
                ZigZagPoint *next = wave.zigZagPointList.At(j + 1);
                if (next.elliotIndex != end.elliotIndex) {
                    break;
                }

                j++;
                end = next;
            }

            bool successor = false;
            if (j + 1 < wave.zigZagPointList.Total()) {
                ZigZagPoint *next = wave.zigZagPointList.At(j + 1);
                successor = !next.isAddedPoint && next.barTime > end.barTime;
            }

            string status = "OBSERVED";
            double pips = 0;
            if (pipSize <= 0 || start.rate <= 0 || end.rate <= 0
                    || end.barTime <= start.barTime || start.barIndex <= end.barIndex
                    || start.elliotIndex != end.elliotIndex - 1) {
                status = "INVALID_SEGMENT";
            } else {
                pips = MathAbs(end.rate - start.rate) / pipSize;
                if (end.isPeak != wave.isUptrend || start.isPeak == end.isPeak
                        || (wave.isUptrend && end.rate <= start.rate)
                        || (!wave.isUptrend && end.rate >= start.rate)) {
                    status = "INCOMPLETE_ENDPOINT";
                } else if (start.isAddedPoint || end.isAddedPoint) {
                    status = "VIRTUAL_ENDPOINT";
                } else if (start.isCorrect || end.isCorrect) {
                    status = "CORRECTED_ENDPOINT";
                }
            }

            FileWrite(probeLegFile, i, end.elliotIndex, status, wave.isUptrend,
                (long)start.barTime, (long)end.barTime, numberText(start.rate), numberText(end.rate),
                numberText(pipSize), numberText(pips), numberText(end.pipsDiff),
                start.barIndex - end.barIndex, (long)(end.barTime - start.barTime),
                start.isAddedPoint, end.isAddedPoint, start.isCorrect, end.isCorrect,
                successor, wave.isConfirmed, startIndex, j, j - startIndex);
        }
    }
}

/**
 * 同じティック内でMN1からH1を分析する。待機や時刻を進める再試行は行わない。
 * 準備中は結果を保存せず、指定日時には成否と全時間足の診断を保存する。
 */
string analyzeAtTick(const datetime fromActualTime, const bool fromRecord) {
    CArrayObj results;
    Elliot *higher = NULL;
    Logger logger(LOG_INFO);
    string overall = "OK";
    for (int i = 0; i < ArraySize(probeFrames); i++) {
        MarketContext context(_Symbol, probeFrames[i]);
        Elliot *elliot = new Elliot(context);
        if (elliot == NULL || !results.Add(elliot)) {
            if (elliot != NULL) {
                delete elliot;
            }

            return "ALLOCATION_FAILED";
        }

        string status = "OK";
        string historyStatus = "NOT_REQUIRED";
        string auditStatus = "NOT_RUN";
        int historyError = 0;
        int preparedBars = 0;
        int requestedBars = 300;
        int auditMinutes = 0;
        datetime requiredStart = 0;
        if (overall != "OK") {
            status = "PARENT_FAILED";
        } else if (higher != NULL) {
            Wave *oldest = higher.getOldestWave();
            ZigZagPoint *point = NULL;
            if (oldest != NULL) {
                point = oldest.zigZagPointList.At(0);
            }

            if (point == NULL) {
                status = "INVALID_PARENT";
            } else {
                requiredStart = point.barTime;
                if (!ElliotHistoryRangePreparation::tryPrepare(context, requiredStart,
                        fromActualTime, probeMaxBars, preparedBars, historyStatus, historyError)) {
                    status = historyStatus;
                } else {
                    requestedBars = ElliotWithHigherUtil::getBars(logger, higher, context);
                    if (requestedBars <= 0 || requestedBars > probeMaxBars) {
                        status = "INVALID_OR_EXCESSIVE_REQUEST";
                    }
                }
            }
        }

        MqlRates rates[];
        ArraySetAsSeries(rates, true);
        int copied = CopyRates(_Symbol, probeFrames[i], 0, 2, rates);
        MqlRates current = {};
        MqlRates previous = {};
        if (copied == 2) {
            current = rates[0];
            previous = rates[1];
        } else if (status == "OK") {
            status = "OHLC_HISTORY_MISSING";
        }

        if (status == "OK" && (current.time > fromActualTime || previous.time >= current.time)) {
            status = "OHLC_TIME_INVALID";
        }

        if (status == "OK" && !elliot.analyze(higher, probePool)) {
            status = "ANALYSIS_FAILED";
        }

        if (status == "OK" && fromRecord) {
            auditStatus = auditCurrentBar(context, current, fromActualTime, auditMinutes);
            if (!writePoints(elliot, fromActualTime)) {
                status = "POINT_TIME_OR_PRICE_INVALID";
            } else if (auditStatus != "MATCH") {
                status = auditStatus;
            }

            if (probeFrames[i] == PERIOD_H1) {
                writeLegs(elliot);
            }
        }

        if (status != "OK" && overall == "OK") {
            overall = status;
        }

        if (fromRecord) {
            FileWrite(probeFrameFile, (int)probeFrames[i], EnumToString(probeFrames[i]), status,
                historyStatus, historyError, (long)requiredStart, preparedBars, requestedBars,
                Bars(_Symbol, probeFrames[i]), SeriesInfoInteger(_Symbol, probeFrames[i], SERIES_FIRSTDATE),
                (long)current.time, numberText(current.open), numberText(current.high),
                numberText(current.low), numberText(current.close), (long)previous.time,
                numberText(previous.open), numberText(previous.high), numberText(previous.low),
                numberText(previous.close), elliot.isBuy, elliot.waveList.Total(), auditStatus, auditMinutes);
        }

        higher = elliot;
    }

    return overall;
}

/**
 * 成否を一度だけ記録する。後続ティックで成功しても指定日時の結果に置き換えない。
 */
void finishProbe(const string fromStatus, const datetime fromActualTime, const long fromTickMsc) {
    FileWrite(probeRunFile, fromStatus, _Symbol, (long)probeTime, (long)fromActualTime,
        (long)(fromActualTime - probeTime), fromTickMsc, probeModel,
        ZigZagElliotAnalysisProfile::getAnalysisVersion(),
        ZigZagElliotAnalysisProfile::createHash(),
        ZigZagElliotAnalysisProfile::getHigherTimeFrameWaveLimit(), probeMaxBars,
        TerminalInfoInteger(TERMINAL_MAXBARS), probeWarmupStatus,
        (long)probeWarmupBar, (int)_Period);
    FileFlush(probeRunFile);
    FileFlush(probeFrameFile);
    FileFlush(probePointFile);
    FileFlush(probeLegFile);
    probeEvaluated = true;
    Print("INFO ElliotAsOfProbe COMPLETE status=", fromStatus, " commonPrefix=", probePrefix);
}

/**
 * テスター専用・H1開始時刻指定を検証し、出力とハンドルを初期化する。
 */
int OnInit() {
    if (!Util::isStrategyTester() || _Period != PERIOD_H1 || probeTime <= 0
            || (long)probeTime % 3600 != 0 || probeMaxDelaySeconds < 0
            || probeMaxDelaySeconds >= 3600 || probeMaxBars < 1100
            || probeMaxBars > 500000 || (probeModel != "M1_OHLC" && probeModel != "REAL_TICKS")) {
        Print("ERROR ElliotAsOfProbe requires tester H1, aligned target and valid inputs");

        return INIT_PARAMETERS_INCORRECT;
    }

    probePrefix = StringFormat("elliot-asof-%s-%I64d-%I64u-", _Symbol, (long)probeTime, GetTickCount64());
    probeRunFile = openProbeFile("run");
    probeFrameFile = openProbeFile("frames");
    probePointFile = openProbeFile("points");
    probeLegFile = openProbeFile("legs");
    if (probeRunFile == INVALID_HANDLE || probeFrameFile == INVALID_HANDLE
            || probePointFile == INVALID_HANDLE || probeLegFile == INVALID_HANDLE) {
        return INIT_FAILED;
    }

    FileWrite(probeRunFile, "status", "symbol", "requested_time", "evaluated_time", "delay_seconds",
        "tick_msc", "model_label", "analysis_version", "analysis_hash", "wave_limit", "max_bars", "terminal_max_bars",
        "warmup_status", "warmup_bar", "tester_period");
    FileWrite(probeFrameFile, "frame", "frame_name", "status", "history_status", "history_error",
        "required_start", "prepared_bars", "requested_bars", "available_bars", "first_date",
        "current_time", "current_open", "current_high", "current_low", "current_close",
        "previous_time", "previous_open", "previous_high", "previous_low", "previous_close",
        "is_buy", "waves", "ohlc_audit", "audit_minutes");
    FileWrite(probePointFile, "frame", "wave_index", "point_index", "elliot_index", "label",
        "sub_label", "time", "next_time", "bar_index", "price", "pips", "is_peak", "is_added",
        "is_correct", "is_motive", "is_uptrend", "wave_confirmed");
    FileWrite(probeLegFile, "wave_index", "elliot_index", "status", "is_uptrend", "start_time",
        "end_time", "start_price", "end_price", "pip_size", "pips", "endpoint_segment_pips", "bars",
        "elapsed_seconds", "start_added", "end_added", "start_correct", "end_correct",
        "real_successor_in_wave", "wave_confirmed", "start_point_index", "end_point_index", "constituent_points");
    MarketContext context(_Symbol, PERIOD_H1);
    probePool = new OscillatorHandlePool(context);
    if (probePool == NULL) {
        return INIT_FAILED;
    }

    probeInitialized = true;
    Print("INFO ElliotAsOfProbe START commonPrefix=", probePrefix);

    return INIT_SUCCEEDED;
}

/**
 * 指定日時前はH1ごとに準備し、指定日時後の最初のティックで一度だけ評価する。
 */
void OnTick() {
    if (!probeInitialized || probeEvaluated) {
        return;
    }

    datetime actualTime = TimeCurrent();
    // 古い価格履歴をテスターへ含める期間では、分析を実行しない。
    if (actualTime < probeTime - 2 * 86400) {
        return;
    }

    if (actualTime < probeTime) {
        datetime bar = iTime(_Symbol, PERIOD_H1, 0);
        if (bar > 0 && bar != probeWarmupBar) {
            probeWarmupBar = bar;
            WarmUpSeriesUtil::warmUpFromMn1To(_Symbol, PERIOD_H1, 1100);
            probeWarmupStatus = analyzeAtTick(actualTime, false);
        }

        return;
    }

    MqlTick tick;
    if (!SymbolInfoTick(_Symbol, tick)) {
        finishProbe("TICK_UNAVAILABLE", actualTime, 0);

        return;
    }

    if (actualTime - probeTime > probeMaxDelaySeconds || iTime(_Symbol, PERIOD_H1, 0) != probeTime) {
        finishProbe("TARGET_MISSED", actualTime, tick.time_msc);

        return;
    }

    string status = analyzeAtTick(actualTime, true);
    if (TimeCurrent() != actualTime) {
        status = "EVALUATION_TIME_CHANGED";
    }

    finishProbe(status, actualTime, tick.time_msc);
}

/**
 * 指定日時へ到達しなかった実行も明示し、ファイルとハンドルを閉じる。
 */
void OnDeinit(const int fromReason) {
    if (probeInitialized && !probeEvaluated) {
        finishProbe("TARGET_NOT_REACHED", TimeCurrent(), 0);
    }

    if (probePool != NULL) {
        delete probePool;
        probePool = NULL;
    }

    if (probeRunFile != INVALID_HANDLE) {
        FileClose(probeRunFile);
    }

    if (probeFrameFile != INVALID_HANDLE) {
        FileClose(probeFrameFile);
    }

    if (probePointFile != INVALID_HANDLE) {
        FileClose(probePointFile);
    }

    if (probeLegFile != INVALID_HANDLE) {
        FileClose(probeLegFile);
    }
}

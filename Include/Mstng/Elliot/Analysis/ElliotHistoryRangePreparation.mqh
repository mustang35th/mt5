//+------------------------------------------------------------------+
//|                                ElliotHistoryRangePreparation.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//+------------------------------------------------------------------+
#ifndef MSTNG_ELLIOT_HISTORY_RANGE_PREPARATION_MQH
#define MSTNG_ELLIOT_HISTORY_RANGE_PREPARATION_MQH

#include <Mstng\Common\MarketContext.mqh>

/**
 * 過去分析用に親Waveの起点から最新足までの価格履歴を準備するクラス。
 *
 * 下位分析対象のW1からM1に使用する。待機ループや端末設定変更は行わず、
 * 呼び出し元で準備待ち・部分取得だけを有限回再試行する。
 */
class ElliotHistoryRangePreparation {
public:
    /**
     * 不足する開始・終了側の履歴を要求し、実データの取得を確認する。
     *
     * @param fromContext 対象銘柄と時間足。MN1の初期分析は対象外。
     * @param fromStart 親Waveの最古起点。
     * @param fromEnd 固定した対象銘柄の最終気配時刻。
     * @param fromMaxBars ツールで許容する取得本数。
     * @param toRequiredBars 起点の足を含む必要本数。不明な場合0。
     * @param toStatus READY、準備待ち、上限超過などの結果。
     * @param toError 最後のCopyRatesエラー。未要求時は0。
     * @return 起点を含む全必要本数を取得し、終了側も同期済みの場合true。
     */
    static bool tryPrepare(MarketContext &fromContext,
        const datetime fromStart, const datetime fromEnd, const int fromMaxBars,
        int &toRequiredBars, string &toStatus, int &toError) {
        toRequiredBars = 0;
        toStatus = "INVALID_RANGE";
        toError = 0;
        int seconds = PeriodSeconds(fromContext.timeFrame);
        if (fromContext.symbolName == "" || fromStart <= 0 || fromEnd < fromStart
                || fromMaxBars <= 0 || seconds <= 0
                || fromContext.timeFrame == PERIOD_CURRENT
                || fromContext.timeFrame == PERIOD_MN1) {
            return false;
        }

        datetime firstDate = (datetime)SeriesInfoInteger(fromContext.symbolName,
            fromContext.timeFrame, SERIES_FIRSTDATE);
        long terminalLimit = TerminalInfoInteger(TERMINAL_MAXBARS);
        if (firstDate <= 0 || firstDate > fromStart) {
            datetime serverFirst = (datetime)SeriesInfoInteger(fromContext.symbolName,
                fromContext.timeFrame, SERIES_SERVER_FIRSTDATE);
            if (serverFirst > 0 && serverFirst > fromStart) {
                toStatus = "SERVER_RANGE";

                return false;
            }

            if (firstDate > 0 && terminalLimit > 0
                    && Bars(fromContext.symbolName, fromContext.timeFrame) >= terminalLimit) {
                toStatus = "TERMINAL_BAR_LIMIT";

                return false;
            }

            MqlRates startRate[1];
            ResetLastError();
            int copied = CopyRates(fromContext.symbolName, fromContext.timeFrame,
                fromStart, 1, startRate);
            toError = GetLastError();
            if (copied != 1) {
                toStatus = classifyCopyFailure(toError);

                return false;
            }

            firstDate = (datetime)SeriesInfoInteger(fromContext.symbolName,
                fromContext.timeFrame, SERIES_FIRSTDATE);
        }

        if (firstDate <= 0 || firstDate > fromStart) {
            toStatus = "HISTORY_PENDING";

            return false;
        }

        datetime latest = (datetime)SeriesInfoInteger(fromContext.symbolName,
            fromContext.timeFrame, SERIES_LASTBAR_DATE);
        if (latest <= 0 || latest + seconds <= fromEnd
                || !SeriesInfoInteger(fromContext.symbolName, fromContext.timeFrame,
                    SERIES_SYNCHRONIZED)) {
            MqlRates endRate[1];
            ResetLastError();
            int copied = CopyRates(fromContext.symbolName, fromContext.timeFrame, 0, 1, endRate);
            toError = GetLastError();
            if (copied != 1) {
                toStatus = classifyCopyFailure(toError);

                return false;
            }
        }

        int shift = iBarShift(fromContext.symbolName, fromContext.timeFrame, fromStart, false);
        if (shift < 0) {
            toStatus = "HISTORY_PENDING";

            return false;
        }

        toRequiredBars = shift + 1;
        if (toRequiredBars > fromMaxBars) {
            toStatus = "BAR_BUDGET";

            return false;
        }

        if (terminalLimit > 0 && toRequiredBars > terminalLimit) {
            toStatus = "TERMINAL_BAR_LIMIT";

            return false;
        }

        MqlRates rates[];
        ArraySetAsSeries(rates, true);
        ResetLastError();
        int copied = CopyRates(fromContext.symbolName, fromContext.timeFrame,
            0, toRequiredBars, rates);
        toError = GetLastError();
        if (copied != toRequiredBars) {
            toStatus = classifyCopyFailure(toError);
            if (copied > 0 && toStatus == "HISTORY_PENDING") {
                toStatus = "HISTORY_PARTIAL";
            }

            return false;
        }

        if (rates[copied - 1].time > fromStart || rates[0].time <= 0
                || rates[0].time + seconds <= fromEnd
                || !SeriesInfoInteger(fromContext.symbolName, fromContext.timeFrame,
                    SERIES_SYNCHRONIZED)
                || iBarShift(fromContext.symbolName, fromContext.timeFrame, fromStart, false) != shift) {
            toStatus = "HISTORY_PENDING";

            return false;
        }

        toStatus = "READY";

        return true;
    }

    /**
     * 非同期準備で改善し得る結果だけを再試行対象にする。
     */
    static bool isRetryable(const string fromStatus) {
        return fromStatus == "HISTORY_PENDING" || fromStatus == "HISTORY_PARTIAL";
    }

private:
    /**
     * エラー番号で確認できた上限・読込異常と、未確定の準備待ちを分ける。
     */
    static string classifyCopyFailure(const int fromError) {
        if (fromError == ERR_HISTORY_BARS_LIMIT) {
            return "TERMINAL_BAR_LIMIT";
        }

        if (fromError != 0 && fromError != ERR_HISTORY_NOT_FOUND
                && fromError != ERR_HISTORY_TIMEOUT) {
            return "HISTORY_ERROR";
        }

        return "HISTORY_PENDING";
    }
};

#endif

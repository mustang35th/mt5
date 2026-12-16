//+------------------------------------------------------------------+
//|                         ZigZagElliotMonitorAnalysisReadiness.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_MONITOR_ANALYSIS_READINESS_MQH
#define MSTNG_ZIGZAG_ELLIOT_MONITOR_ANALYSIS_READINESS_MQH

#include <Mstng\Elliot\Profile\ZigZagElliotAnalysisProfile.mqh>
#include <Mstng\Oscillator\OscillatorHandlePool.mqh>
#include <Mstng\Util\TimeUtil.mqh>

/**
 * MonitorのMN1～M1の価格履歴と指標バッファの分析準備を確認する。
 * ハンドルプールは借用し、生成・解放や判定対象時刻・回数の更新は行わない。
 */
class ZigZagElliotMonitorAnalysisReadiness {
public:
    /**
     * 不足している系列だけ履歴取得を要求し、不完全な分析を開始しない。
     */
    bool prepareHistory(const string fromSymbolName) {
        ENUM_TIMEFRAMES timeFrames[] = {
            PERIOD_MN1, PERIOD_W1, PERIOD_D1, PERIOD_H4, PERIOD_H1, PERIOD_M15, PERIOD_M5, PERIOD_M1
        };
        bool ready = true;
        for (int i = 0; i < ArraySize(timeFrames); i++) {
            int requiredBars = 206;
            if (timeFrames[i] == PERIOD_MN1) {
                requiredBars = 61;
            }

            if (SeriesInfoInteger(fromSymbolName, timeFrames[i], SERIES_SYNCHRONIZED)
                    && Bars(fromSymbolName, timeFrames[i]) >= requiredBars) {
                continue;
            }

            MqlRates rates[];
            if (CopyRates(fromSymbolName, timeFrames[i], 0, requiredBars, rates) < requiredBars
                    || !SeriesInfoInteger(fromSymbolName, timeFrames[i], SERIES_SYNCHRONIZED)) {
                ready = false;
            }
        }

        return ready;
    }

    /**
     * 全分析時間足の指標計算を確認し、未準備ならハンドルを保持して次回へ待つ。
     * 価格履歴の同期だけでは指標バッファの計算完了を保証できない。
     */
    bool prepareOscillatorData(const string fromSymbolName, OscillatorHandlePool *fromPool,
            string &fromWaitingMessage) {
        fromWaitingMessage = "";
        OscillatorHandlePool *pool = fromPool;
        if (pool == NULL) {
            fromWaitingMessage = "指標ハンドルの準備待ち";

            return false;
        }

        ENUM_TIMEFRAMES timeFrames[] = {
            PERIOD_MN1, PERIOD_W1, PERIOD_D1, PERIOD_H4, PERIOD_H1, PERIOD_M15, PERIOD_M5, PERIOD_M1
        };
        string labels[] = {"Stochastic短期", "Stochastic中期", "Stochastic長期", "GMMA30", "GMMA60", "ATR", "EMA200"};
        bool ready = true;
        for (int i = 0; i < ArraySize(timeFrames); i++) {
            int bars = Bars(fromSymbolName, timeFrames[i]);
            if (bars <= 0) {
                if (fromWaitingMessage == "") {
                    fromWaitingMessage = TimeUtil::convertTimeFrameToString(timeFrames[i]) + " 価格履歴の準備待ち";
                }

                ready = false;
                continue;
            }

            int stochasticBars = (int)MathMin(bars, ZigZagElliotAnalysisProfile::getStochasticLookback() + 1);
            int gmmaLookback = (int)MathMax(ZigZagElliotAnalysisProfile::getGmmaTrendLookback(),
                ZigZagElliotAnalysisProfile::getGmmaCrossLookback());
            int gmmaBars = (int)MathMin(bars, gmmaLookback + 1);
            int emaBars = (int)MathMax(ZigZagElliotAnalysisProfile::getEma200CompareBarIndex(),
                ZigZagElliotAnalysisProfile::getEma200CloseShift() + ZigZagElliotAnalysisProfile::getEma200CountBars()) + 1;
            bool skipEma = timeFrames[i] == PERIOD_MN1 && ZigZagElliotAnalysisProfile::isEma200SkippedForMn1();
            int handles[7];
            handles[0] = pool.getStochasticShortHandlePool().getHandle(timeFrames[i]);
            handles[1] = pool.getStochasticMiddleHandlePool().getHandle(timeFrames[i]);
            handles[2] = pool.getStochasticLongHandlePool().getHandle(timeFrames[i]);
            handles[3] = pool.getGmmaHandlePool().getEma30Handle(timeFrames[i]);
            handles[4] = pool.getGmmaHandlePool().getEma60Handle(timeFrames[i]);
            handles[5] = pool.getAverageTrueRangeHandlePool().getHandle(timeFrames[i]);
            handles[6] = INVALID_HANDLE;
            if (!skipEma) {
                handles[6] = pool.getEma200HandlePool().getEma200Handle(timeFrames[i]);
            }

            // 最初の未準備で終了せず、他のハンドルも同じ回で計算を促す。
            for (int j = 0; j < ArraySize(handles); j++) {
                if (j == 6 && skipEma) {
                    continue;
                }

                int requiredBars = 1;
                int bufferCount = 1;
                if (j < 3) {
                    requiredBars = stochasticBars;
                    bufferCount = 2;
                } else if (j < 5) {
                    requiredBars = gmmaBars;
                } else if (j == 6) {
                    requiredBars = emaBars;
                }

                string detail = "";
                if (!this.isIndicatorDataReady(handles[j], bufferCount, requiredBars, detail)) {
                    if (fromWaitingMessage == "") {
                        fromWaitingMessage = TimeUtil::convertTimeFrameToString(timeFrames[i])
                            + " " + labels[j] + " " + detail;
                    }

                    ready = false;
                }
            }
        }

        return ready;
    }

private:
    /**
     * 必要範囲の計算済み本数と、各バッファの最新値を確認する。
     * 計算不足は1本の取得で非同期計算を促し、同じイベントでは待ち続けない。
     */
    bool isIndicatorDataReady(const int fromHandle, const int fromBufferCount,
            const int fromRequiredBars, string &fromDetail) {
        fromDetail = "";
        if (fromHandle == INVALID_HANDLE || fromRequiredBars <= 0) {
            fromDetail = "ハンドルの準備待ち";

            return false;
        }

        int calculatedBars = BarsCalculated(fromHandle);
        double probe[1];
        if (calculatedBars < fromRequiredBars) {
            ResetLastError();
            if (CopyBuffer(fromHandle, 0, 0, 1, probe) != 1) {
                fromDetail = "計算準備待ち code=" + IntegerToString(GetLastError());

                return false;
            }

            fromDetail = "計算準備待ち " + IntegerToString(calculatedBars) + "/" + IntegerToString(fromRequiredBars);

            return false;
        }

        for (int i = 0; i < fromBufferCount; i++) {
            ResetLastError();
            if (CopyBuffer(fromHandle, i, 0, 1, probe) != 1) {
                fromDetail = "データ取得待ち code=" + IntegerToString(GetLastError());

                return false;
            }

            if (!MathIsValidNumber(probe[0]) || probe[0] == EMPTY_VALUE) {
                fromDetail = "有効値の計算待ち";

                return false;
            }
        }

        return true;
    }
};

#endif // MSTNG_ZIGZAG_ELLIOT_MONITOR_ANALYSIS_READINESS_MQH

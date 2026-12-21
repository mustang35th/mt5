//+------------------------------------------------------------------+
//|                                      M5ObservationQuoteGuard.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_M5_OBSERVATION_QUOTE_GUARD_MQH
#define MSTNG_ZZE_M5_OBSERVATION_QUOTE_GUARD_MQH

/**
 * M5観測で分析とSnapshot生成に共用する気配を一度だけ取得する。
 * 気配の取得失敗と基準足の切替を区別し、再試行の判断は収集側に任せる。
 */
class M5ObservationQuoteGuard {
public:
    /**
     * ミリ秒の時刻があれば優先し、気配取得中に対象足が進んだ場合は実際の足時刻を返す。
     */
    static bool readQuote(const string fromSymbol, const datetime fromTargetBar, MqlTick &quoteTick,
            bool &boundaryChanged, datetime &currentBarTime) {
        if (!SymbolInfoTick(fromSymbol, quoteTick)
                || !MathIsValidNumber(quoteTick.bid) || !MathIsValidNumber(quoteTick.ask)
                || quoteTick.bid <= 0.0 || quoteTick.ask < quoteTick.bid) {
            return false;
        }

        datetime quoteBarTime = iTime(fromSymbol, PERIOD_M5, 0);
        long quoteServerTime = quoteTick.time;
        if (quoteTick.time_msc > 0) {
            quoteServerTime = quoteTick.time_msc / 1000;
        }

        if (quoteBarTime != fromTargetBar || quoteServerTime >= fromTargetBar + PeriodSeconds(PERIOD_M5)) {
            boundaryChanged = true;
            currentBarTime = quoteBarTime;

            return false;
        }

        return true;
    }
};

#endif // MSTNG_ZZE_M5_OBSERVATION_QUOTE_GUARD_MQH

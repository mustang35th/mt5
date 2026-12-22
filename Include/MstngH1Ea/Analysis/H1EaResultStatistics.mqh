//+------------------------------------------------------------------+
//|                                         H1EaResultStatistics.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGH1EA_ANALYSIS_H1EARESULTSTATISTICS_MQH
#define MSTNGH1EA_ANALYSIS_H1EARESULTSTATISTICS_MQH

#include <Mstng\Database\H1EaDatabaseContext.mqh>
#include <MstngH1Ea\Analysis\H1EaAccountSampler.mqh>

/**
 * テスター統計の検証とセッション一行の更新を行う。
 */
class H1EaResultStatistics {
public:
    /**
     * session一行だけが更新されたことを確認する。
     */
    static bool updateSession(const int fromHandle, const string fromSql) {
        long changed = 0;

        return H1EaSql::execute(fromHandle, fromSql)
            && H1EaSql::scalar(fromHandle, "SELECT changes()", changed) && changed == 1;
    }

    /**
     * OnTester専用の標準統計を読み、未取得値を0に置き換えず保存する。
     */
    static string saveStatistics(const int fromHandle, const string fromSessionUid) {
        ResetLastError();
        double initialDeposit = TesterStatistics(STAT_INITIAL_DEPOSIT);
        double netProfit = TesterStatistics(STAT_PROFIT);
        double equityDrawdown = TesterStatistics(STAT_EQUITY_DD);
        double equityDrawdownPercent = TesterStatistics(STAT_EQUITY_DDREL_PERCENT);
        double trades = TesterStatistics(STAT_TRADES);
        if (GetLastError() != 0 || !H1EaAccountSampler::isMeasurementValid(initialDeposit) || !H1EaAccountSampler::isMeasurementValid(netProfit)
                || !H1EaAccountSampler::isMeasurementValid(equityDrawdown) || !H1EaAccountSampler::isMeasurementValid(equityDrawdownPercent)
                || !H1EaAccountSampler::isMeasurementValid(trades) || initialDeposit < 0.0 || equityDrawdown < 0.0
                || equityDrawdownPercent < 0.0 || trades < 0.0 || trades != MathFloor(trades)) {
            return "RESULT_STATISTICS_INVALID";
        }

        string sql = "UPDATE h1_ea_sessions SET statistics_available=1,initial_deposit="
            + H1EaSql::real(initialDeposit) + ",net_profit=" + H1EaSql::real(netProfit)
            + ",equity_drawdown=" + H1EaSql::real(equityDrawdown)
            + ",equity_drawdown_percent=" + H1EaSql::real(equityDrawdownPercent)
            + ",mt5_trades=" + IntegerToString((long)trades)
            + " WHERE session_uid=" + H1EaSql::text(fromSessionUid);
        if (!updateSession(fromHandle, sql)) {
            return "RESULT_STATISTICS_SAVE_FAILED";
        }

        return "";
    }
};

#endif

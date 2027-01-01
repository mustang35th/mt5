//+------------------------------------------------------------------+
//|                             ZigZagElliotH1StudyStatisticsCsv.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_H1_STUDY_STATISTICS_CSV_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_H1_STUDY_STATISTICS_CSV_MQH

#include <Mstng\Analysis\ZigZagElliotH1StudyStatistics.mqh>

/** 基準成績・条件別・安定性レポートの末尾の共通列数。 */
const int h1StudyStatisticsFieldCount = 33;

/**
 * H1研究レポートの共通列を同じ順序、精度、空欄条件で出力する。
 */
class ZigZagElliotH1StudyStatisticsCsv {
public:
    /**
     * 出力先の固有列に続けて統計ヘッダーを追加する。
     */
    static void appendHeader(string &fromValues[], int &fromIndex) {
        fromValues[fromIndex++] = "side_scope";
        fromValues[fromIndex++] = "confirmation_h1_count";
        fromValues[fromIndex++] = "horizon_h1_bars";
        fromValues[fromIndex++] = "candidate_entry_count";
        fromValues[fromIndex++] = "ineligible_entry_count";
        fromValues[fromIndex++] = "eligible_entry_count";
        fromValues[fromIndex++] = "eligible_outcome_count";
        fromValues[fromIndex++] = "calculated_outcome_count";
        fromValues[fromIndex++] = "failed_outcome_count";
        fromValues[fromIndex++] = "missing_outcome_count";
        fromValues[fromIndex++] = "future_h1_gap_count";
        fromValues[fromIndex++] = "other_failure_count";
        fromValues[fromIndex++] = "calculation_coverage_percent";
        fromValues[fromIndex++] = "data_gap_rate_percent";
        fromValues[fromIndex++] = "winning_count";
        fromValues[fromIndex++] = "losing_count";
        fromValues[fromIndex++] = "breakeven_count";
        fromValues[fromIndex++] = "win_rate_percent";
        fromValues[fromIndex++] = "is_statistics_available";
        fromValues[fromIndex++] = "net_profit_sum_pips";
        fromValues[fromIndex++] = "average_gross_profit_pips";
        fromValues[fromIndex++] = "average_net_profit_pips";
        fromValues[fromIndex++] = "median_net_profit_pips";
        fromValues[fromIndex++] = "winning_net_profit_sum_pips";
        fromValues[fromIndex++] = "losing_net_profit_abs_sum_pips";
        fromValues[fromIndex++] = "profit_factor";
        fromValues[fromIndex++] = "profit_factor_status";
        fromValues[fromIndex++] = "average_mfe_pips";
        fromValues[fromIndex++] = "average_mae_pips";
        fromValues[fromIndex++] = "average_gross_profit_atr";
        fromValues[fromIndex++] = "average_net_profit_atr";
        fromValues[fromIndex++] = "average_max_profit_h1_bars";
        fromValues[fromIndex++] = "average_entry_spread_pips";
    }

    /**
     * 計算対象の有無に応じて数値または空欄を追加する。
     */
    static void appendRow(const ZigZagElliotH1StudyStatistics &fromRow, string &fromValues[], int &fromIndex) {
        bool isRateAvailable = fromRow.eligibleEntryCount > 0;
        bool isProfitFactorAvailable =
            fromRow.profitFactorStatus == "AVAILABLE";

        fromValues[fromIndex++] = fromRow.sideScope;
        fromValues[fromIndex++] = IntegerToString(fromRow.confirmationH1Count);
        fromValues[fromIndex++] = IntegerToString(fromRow.horizonH1Bars);
        fromValues[fromIndex++] = StringFormat("%I64d", fromRow.candidateEntryCount);
        fromValues[fromIndex++] = StringFormat("%I64d", fromRow.ineligibleEntryCount);
        fromValues[fromIndex++] = StringFormat("%I64d", fromRow.eligibleEntryCount);
        fromValues[fromIndex++] = StringFormat("%I64d", fromRow.eligibleOutcomeCount);
        fromValues[fromIndex++] = StringFormat(
            "%I64d",
            fromRow.calculatedOutcomeCount
        );
        fromValues[fromIndex++] = StringFormat("%I64d", fromRow.failedOutcomeCount);
        fromValues[fromIndex++] = StringFormat("%I64d", fromRow.missingOutcomeCount);
        fromValues[fromIndex++] = StringFormat("%I64d", fromRow.futureH1GapCount);
        fromValues[fromIndex++] = StringFormat("%I64d", fromRow.otherFailureCount);
        fromValues[fromIndex++] = formatOptionalDouble(
            fromRow.calculationCoveragePercent,
            isRateAvailable,
            6
        );
        fromValues[fromIndex++] = formatOptionalDouble(
            fromRow.dataGapRatePercent,
            isRateAvailable,
            6
        );
        fromValues[fromIndex++] = StringFormat("%I64d", fromRow.winningCount);
        fromValues[fromIndex++] = StringFormat("%I64d", fromRow.losingCount);
        fromValues[fromIndex++] = StringFormat("%I64d", fromRow.breakevenCount);
        fromValues[fromIndex++] = formatOptionalDouble(
            fromRow.winRatePercent,
            fromRow.isStatisticsAvailable,
            6
        );
        fromValues[fromIndex++] = IntegerToString(
            (int)fromRow.isStatisticsAvailable
        );
        fromValues[fromIndex++] = formatOptionalDouble(
            fromRow.netProfitSumPips,
            fromRow.isStatisticsAvailable,
            8
        );
        fromValues[fromIndex++] = formatOptionalDouble(
            fromRow.averageGrossProfitPips,
            fromRow.isStatisticsAvailable,
            8
        );
        fromValues[fromIndex++] = formatOptionalDouble(
            fromRow.averageNetProfitPips,
            fromRow.isStatisticsAvailable,
            8
        );
        fromValues[fromIndex++] = formatOptionalDouble(
            fromRow.medianNetProfitPips,
            fromRow.isStatisticsAvailable,
            8
        );
        fromValues[fromIndex++] = formatOptionalDouble(
            fromRow.winningNetProfitSumPips,
            fromRow.isStatisticsAvailable,
            8
        );
        fromValues[fromIndex++] = formatOptionalDouble(
            fromRow.losingNetProfitAbsSumPips,
            fromRow.isStatisticsAvailable,
            8
        );
        fromValues[fromIndex++] = formatOptionalDouble(
            fromRow.profitFactor,
            isProfitFactorAvailable,
            8
        );
        fromValues[fromIndex++] = fromRow.profitFactorStatus;
        fromValues[fromIndex++] = formatOptionalDouble(
            fromRow.averageMfePips,
            fromRow.isStatisticsAvailable,
            8
        );
        fromValues[fromIndex++] = formatOptionalDouble(
            fromRow.averageMaePips,
            fromRow.isStatisticsAvailable,
            8
        );
        fromValues[fromIndex++] = formatOptionalDouble(
            fromRow.averageGrossProfitAtr,
            fromRow.isStatisticsAvailable,
            8
        );
        fromValues[fromIndex++] = formatOptionalDouble(
            fromRow.averageNetProfitAtr,
            fromRow.isStatisticsAvailable,
            8
        );
        fromValues[fromIndex++] = formatOptionalDouble(
            fromRow.averageMaxProfitH1Bars,
            fromRow.isStatisticsAvailable,
            8
        );
        fromValues[fromIndex++] = formatOptionalDouble(
            fromRow.averageEntrySpreadPips,
            isRateAvailable,
            8
        );
    }

private:
    /**
     * 利用可能なdouble値をCSV文字列へ変換する。
     *
     * @param fromValue 数値。
     * @param fromIsAvailable 利用可能な場合true。
     * @param fromDigits 小数桁数。
     * @return 利用不能時は空文字、それ以外は数値文字列。
     */
    static string formatOptionalDouble(
        const double fromValue,
        const bool fromIsAvailable,
        const int fromDigits
    ) {
        if (!fromIsAvailable) {
            return "";
        }

        return DoubleToString(fromValue, fromDigits);
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_H1_STUDY_STATISTICS_CSV_MQH

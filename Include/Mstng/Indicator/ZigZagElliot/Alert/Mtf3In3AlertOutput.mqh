//+------------------------------------------------------------------+
//|                                           Mtf3In3AlertOutput.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_MTF3IN3_ALERT_OUTPUT_MQH
#define MSTNG_ZZE_MTF3IN3_ALERT_OUTPUT_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\ExpertAdvisor\Alert\Mtf3In3AlertCsvWriter.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Mtf3In3AlertDisplay.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Save\Mtf3In3AlertDatabaseSession.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\ZigZagElliotJudgmentResult.mqh>
#include <Mstng\Indicator\ZigZagElliot\Tester\ZigZagElliotTesterProgress.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ElliotUpdateDetail.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 通常版で成立したアラートを同じ判定結果から描画・保存する。
 */
class Mtf3In3AlertOutput {
public:
    /**
     * 描画・DB・検証CSVの順で出力する。DB保存期間は描画とCSVに影響しない。
     */
    static void processAlert(MarketContext &fromMarketContext, const ZigZagElliotConfig &fromConfig,
            ElliotAll *fromElliotAll, ZigZagElliotJudgmentResult &fromJudgment,
            const bool fromDatabaseSaveAllowed, Mtf3In3AlertDatabaseSession &fromDatabaseSession,
            ZigZagElliotTesterProgress *fromProgress, Logger &fromLogger, const string fromMethod) {
        Mtf3In3AlertDisplay::draw(fromMarketContext, fromConfig.entryVerticalLineEnabled,
            fromElliotAll, fromJudgment, fromLogger, fromMethod);

        if (fromDatabaseSaveAllowed) {
            ulong alertSaveTick = ElliotUpdateDetail::start();
            fromDatabaseSession.save(fromElliotAll, fromJudgment, fromProgress);
            ElliotUpdateDetail::finish(detailAlertSave, alertSaveTick);
        }

        if (fromConfig.mtf3In3AlertCsvEnabled) {
            writeAlertCsv(fromElliotAll, fromJudgment.result, fromLogger, fromMethod);
        }
    }

private:
    /**
     * 検証CSVの出力失敗を呼出元のメソッド名で記録する。
     */
    static void writeAlertCsv(ElliotAll *fromElliotAll, Mtf3In3AlertResult &fromResult,
            Logger &fromLogger, const string fromMethod) {
        if (!Mtf3In3AlertCsvWriter::write(fromElliotAll, fromResult, "ZIGZAG_ELLIOT")) {
            fromLogger.error(fromMethod, "MTF_3in3 alert validation CSV write failed");
        }
    }
};

#endif // MSTNG_ZZE_MTF3IN3_ALERT_OUTPUT_MQH

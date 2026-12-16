//+------------------------------------------------------------------+
//|                                          Mtf3In3AlertDisplay.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_MTF3_IN3_ALERT_DISPLAY_MQH
#define MSTNG_ZZE_MTF3_IN3_ALERT_DISPLAY_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Draw\Alert\DrawZigZagElliotEntryLines.mqh>
#include <Mstng\Draw\Alert\DrawZigZagElliotLiveAlertTooltip.mqh>
#include <Mstng\Draw\Alert\ElliotAlertObjectName.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\ExpertAdvisor\Alert\Mtf3In3AlertResult.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\ZigZagElliotJudgmentResult.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 通常版の判定済みアラートをチャートに反映する。
 * 描画エラーは呼び出し元のログ名で記録し、保存可否には影響させない。
 */
class Mtf3In3AlertDisplay {
public:
    /**
     * ENTRY縦線と対象時間足のツールチップを反映する。描画失敗時も保存へ進む。
     */
    static void draw(MarketContext &fromMarketContext, const bool fromEntryVerticalLineEnabled,
            ElliotAll *fromElliotAll, const ZigZagElliotJudgmentResult &fromJudgment,
            Logger &fromLogger, const string fromMethod) {
        if (fromEntryVerticalLineEnabled && fromJudgment.result.isEntry) {
            if (!DrawZigZagElliotEntryLines::draw(fromMarketContext,
                    fromElliotAll.elliotCurrent.currentOhlcBarTime,
                    fromElliotAll.tradeTimeInfo.serverTime,
                    fromElliotAll.tradeTimeInfo.jstTime, fromJudgment.result.isBuy)) {
                fromLogger.error(fromMethod, "entry vertical line drawing failed");
            }
        }

        if (fromMarketContext.timeFrame == PERIOD_M5 || fromMarketContext.timeFrame == PERIOD_M15
                || fromMarketContext.timeFrame == PERIOD_H1) {
            string objectName = Constant::PREFIX_FIXED + ElliotAlertObjectName::LIVE_TEXT
                + IntegerToString((int)fromElliotAll.elliotCurrent.currentOhlcBarTime);
            if (!DrawZigZagElliotLiveAlertTooltip::apply(
                    objectName, fromElliotAll, fromJudgment.selected,
                    fromJudgment.result, fromJudgment.correctionTimeFrame)) {
                fromLogger.error(fromMethod, "normal alert tooltip update failed");
            }
        }
    }

    /**
     * 戦略を解放する前にメインチャートの通常ENTRY縦線を削除する。
     */
    static void clearEntryLines() {
        DrawZigZagElliotEntryLines::clear();
    }

    /**
     * 戦略の解放後にメインチャートの通常アラート矢印・文字だけを回収する。
     */
    static void clearSignals() {
        ObjectsDeleteAll(0, Constant::PREFIX_FIXED + ElliotAlertObjectName::LIVE_ARROW, 0, -1);
        ObjectsDeleteAll(0, Constant::PREFIX_FIXED + ElliotAlertObjectName::LIVE_TEXT, 0, -1);
    }
};

#endif // MSTNG_ZZE_MTF3_IN3_ALERT_DISPLAY_MQH

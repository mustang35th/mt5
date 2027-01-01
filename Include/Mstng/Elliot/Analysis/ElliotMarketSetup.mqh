//+------------------------------------------------------------------+
//|                                            ElliotMarketSetup.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_MARKET_SETUP_MQH
#define MSTNG_ELLIOT_MARKET_SETUP_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Log\LogUtil.mqh>
#include <Mstng\Util\StringUtil.mqh>

/**
 * 単一足と複数足の波動分析で市場情報と互換用の通貨名を揃える。
 */
class ElliotMarketSetup {
public:
    /**
     * 関連オブジェクトの初期化に先立ち、市場情報をロガーに反映する。
     */
    static void initializeLogger(MarketContext &fromMarketContext, Logger &fromLogger) {
        fromLogger.setLevel(LOG_INFO);
        fromLogger.setMarketContext(fromMarketContext);
    }

    /**
     * 通貨ペアを分割し、呼び出し元のメソッド名で市場情報を記録する。
     */
    static void splitAndLog(MarketContext &fromMarketContext, Logger &fromLogger, const string fromMethod,
            string &symbolNameLeft, string &symbolNameRight) {
        LogUtil::printMethodStart(fromLogger, fromMethod);

        // 既存利用箇所との互換性を維持する
        StringUtil::splitCurrencyPairName(fromMarketContext.symbolName, symbolNameLeft, symbolNameRight);

        if (fromLogger.isDebugOutputEnabled()) {
            fromLogger.debug(fromMethod, "symbolName=" + fromMarketContext.symbolName);
            fromLogger.debug(fromMethod, "symbolNameLeft=" + symbolNameLeft);
            fromLogger.debug(fromMethod, "symbolNameRight=" + symbolNameRight);
            fromLogger.debug(fromMethod, "timeFrame=" + IntegerToString(fromMarketContext.timeFrame));
            fromLogger.debug(fromMethod, "timeFrameLabel=" + fromMarketContext.timeFrameLabel);
        }

        LogUtil::printMethodEnd(fromLogger, fromMethod, true);
    }
};

#endif // MSTNG_ELLIOT_MARKET_SETUP_MQH

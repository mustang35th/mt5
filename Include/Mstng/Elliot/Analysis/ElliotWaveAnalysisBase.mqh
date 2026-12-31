//+------------------------------------------------------------------+
//|                                       ElliotWaveAnalysisBase.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_WAVE_ANALYSIS_BASE_MQH
#define MSTNG_ELLIOT_WAVE_ANALYSIS_BASE_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Elliot\WaveUtil.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Log\LogUtil.mqh>

/**
 * 再カウントと内部波動設定に必要な市場情報と作業用Wave一覧を保持する。
 */
class ElliotWaveAnalysisBase {
public:
    /** 分析対象の市場コンテキスト。 */
    MarketContext marketContext;

    /** 作業用Wave一覧。インデックス0が最新。 */
    CArrayObj waveList;

    /**
     * 作業一覧は空で開始し、所有権を後から受け取る場合は複製しない。
     */
    ElliotWaveAnalysisBase() {
        this.logger.setLevel(LOG_INFO);
    }

    /**
     * 市場情報とログの出力対象を同時に切り替える。
     */
    void setMarketContext(MarketContext &fromMarketContext) {
        this.marketContext = fromMarketContext;
        this.logger.setMarketContext(this.marketContext);
    }

protected:
    /** 処理経過およびエラー出力用ロガー。 */
    Logger logger;

    /**
     * 外部から受け取ったWave一覧を複製し、元の一覧を維持する。
     */
    void initializeWaves(MarketContext &fromMarketContext, CArrayObj &fromWaveList, const string fromMethodName) {
        this.setMarketContext(fromMarketContext);
        LogUtil::printMethodStart(this.logger, fromMethodName);

        WaveUtil::copyWaveList(fromWaveList, this.waveList);

        LogUtil::printMethodEnd(this.logger, fromMethodName, true);
    }
};

#endif // MSTNG_ELLIOT_WAVE_ANALYSIS_BASE_MQH

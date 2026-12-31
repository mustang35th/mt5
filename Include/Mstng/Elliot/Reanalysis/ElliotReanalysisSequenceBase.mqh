//+------------------------------------------------------------------+
//|                                 ElliotReanalysisSequenceBase.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_REANALYSIS_SEQUENCE_BASE_MQH
#define MSTNG_ELLIOT_REANALYSIS_SEQUENCE_BASE_MQH

#include <Mstng\Elliot\Analysis\ElliotBase.mqh>

/**
 * 連続する波動を最新側から調べ、最初の対象だけを再分析する。
 */
class ElliotReanalysisSequenceBase : public ElliotBase {
public:
    /**
     * 再分析の成否とは別に、対象を検出して試行したかを返す。
     */
    bool wasReanalysisPerformed() const {
        return this.reanalysisPerformed;
    }

protected:
    /**
     * 最新側の波動位置を基準に対象を判定する。
     */
    virtual bool isTarget(int waveIndex) = 0;

    /**
     * 対象の波動を再構成する。
     */
    virtual bool reanalyze(int waveIndex) = 0;

    /**
     * 元の波動一覧を複製し、再分析の試行状態を初期化する。
     */
    void initializeWaves(MarketContext &fromMarketContext, CArrayObj &fromWaveList,
            const string fromMethodName) {
        this.logger.setLevel(LOG_INFO);
        this.reanalysisPerformed = false;

        this.init(fromMarketContext);

        LogUtil::printMethodStart(this.logger, fromMethodName);

        WaveUtil::copyWaveList(fromWaveList, this.waveList);

        LogUtil::printMethodEnd(this.logger, fromMethodName, true);
    }

    /**
     * 指定個数の波動が揃う範囲を検索する。対象がない場合も成功とする。
     */
    bool analyzeFirst(const int fromWaveCount, const string fromMethodName) {
        this.reanalysisPerformed = false;

        LogUtil::printMethodStart(this.logger, fromMethodName);

        int waveTotal = this.waveList.Total();

        if (this.logger.isDebugOutputEnabled()) {
            this.logger.debug(fromMethodName, StringFormat("waveTotal = %d", waveTotal));
        }

        if (waveTotal < fromWaveCount) {
            this.logger.debug(fromMethodName, "対象外");
            LogUtil::printMethodEnd(this.logger, fromMethodName, true);

            return true;
        }

        for (int i = 0; i <= waveTotal - fromWaveCount; i++) {
            if (this.isTarget(i)) {
                this.reanalysisPerformed = true;

                if (!this.reanalyze(i)) {
                    this.logger.error(fromMethodName, "reanalyze false");
                    LogUtil::printMethodEnd(this.logger, fromMethodName, false);

                    return false;
                }

                break;
            }
        }

        LogUtil::printMethodEnd(this.logger, fromMethodName, true);

        return true;
    }

private:
    /** 直前の分析で再分析を試行した場合true。 */
    bool reanalysisPerformed;
};

#endif // MSTNG_ELLIOT_REANALYSIS_SEQUENCE_BASE_MQH

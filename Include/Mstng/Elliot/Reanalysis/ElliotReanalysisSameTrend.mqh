//+------------------------------------------------------------------+
//|                                    ElliotReanalysisSameTrend.mqh |
//|                                  Copyright 2025, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2025, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#include <Mstng\Elliot\Reanalysis\ElliotReanalysisSequenceBase.mqh>
#include <Mstng\Elliot\Reanalysis\ElliotReanalysisWaveList.mqh>

/**
 * 同じ方向で連続するWaveを統合して再分析するクラス。
 *
 * 対象Waveと1つ前のWaveが同方向の場合、前Wave終端の高値・安値を超えるまでの
 * 対象Waveポイントを除外し、2つのWaveを1つへ統合する。
 * 再構築後は、統合済みのWave一覧を再度ZigZagポイント列へ戻して分析し直す。
 */
class ElliotReanalysisSameTrend : public ElliotReanalysisSequenceBase {
public:
    /**
     * シンボル、時間足および元Wave一覧を指定して初期化する。
     *
     * @param fromSymbolName 分析対象シンボル
     * @param fromTimeFrame 分析対象時間足
     * @param fromWaveList 再分析対象Wave一覧
     */
    ElliotReanalysisSameTrend(string fromSymbolName, ENUM_TIMEFRAMES fromTimeFrame, CArrayObj &fromWaveList) {
        MarketContext context(fromSymbolName, fromTimeFrame);
        this.initialize(context, fromWaveList);
    }

    /**
     * 市場コンテキストおよび元Wave一覧を指定して初期化する。
     *
     * @param fromMarketContext 再分析対象の市場コンテキスト
     * @param fromWaveList 再分析対象Wave一覧
     */
    ElliotReanalysisSameTrend(MarketContext &fromMarketContext, CArrayObj &fromWaveList) {
        this.initialize(fromMarketContext, fromWaveList);
    }
    
    /**
     * デストラクタ。
     */
    ~ElliotReanalysisSameTrend() {
    }
    
    /**
     * 同方向で連続するWaveを検索し、最初に見つかった1組を再分析する。
     *
     * @return 再分析に成功した場合true。対象がない場合もtrue
     */
    bool analyze() {
        return this.analyzeFirst(2, __FUNCTION__);
    }

protected:
    /**
     * 隣接する2波の方向が一致するか判定する。
     */
    bool isTarget(int waveIndex) {
        return this.isSameTrendBeforeWave(waveIndex);
    }

    /**
     * 指定Waveと1つ前のWaveを統合するための再分析を実行する。
     *
     * 前Wave終端の高値と安値を基準に、対象Waveのポイントを除外して
     * Wave一覧を再構築する。
     *
     * @param waveIndex 新しい側の対象Wave位置
     * @return 再分析に成功した場合true
     */
    bool reanalyze(int waveIndex) {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);
        
        if (this.logger.isDebugOutputEnabled()) {
            this.logger.debug(__FUNCTION__, StringFormat("waveIndex = %d", waveIndex));
        }
        
        double high;
        double low;
        
        this.setHighLowAtBeforeWave(waveIndex, high, low);
        
        if (!this.excludePoint(waveIndex, high, low)) {
            this.logger.error(__FUNCTION__, "excludePoint false");
            LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);
            
            return false;
        }
        
        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);
        
        return true;
    }

private:
    /**
     * 市場と波動一覧を初期化する。
     */
    void initialize(MarketContext &fromMarketContext, CArrayObj &fromWaveList) {
        this.initializeWaves(fromMarketContext, fromWaveList, __FUNCTION__);
    }

    /**
     * 前Waveの値幅内にある対象Waveポイントを除外し、Wave一覧を再構築する。
     *
     * 値幅を超えるポイントがない場合は、対象Waveの最終ポイントだけを追加する。
     *
     * @param waveIndex 新しい側の対象Wave位置
     * @param high 前Wave終端の高値
     * @param low 前Wave終端の安値
     * @return Wave一覧の再構築に成功した場合true
     */
    bool excludePoint(int waveIndex, double high, double low) {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);
        
        CArrayObj analyzedZigZagPointList;
        
        Wave *waveBefore = this.waveList.At(waveIndex + 1);
        this.buildReanalysisPoints(waveIndex, waveBefore, high, low, analyzedZigZagPointList);

        ElliotReanalysisWaveList::replaceWaveRange(this.logger, this.marketContext, this.waveList,
                waveIndex, 2, analyzedZigZagPointList, waveBefore.isMotive, waveBefore.isUptrend);


        if (!this.makeZigZagPointListAndReanalyze()) {
            this.logger.error(__FUNCTION__, "makeZigZagPointListAndReanalyze false");
            LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);

            return false;
        }

        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);
        
        return true;
    }

    /**
     * 同方向Waveの統合に使用するポイント列を生成する。
     *
     * 前Waveのポイントをコピーし、対象Waveが基準値幅を超えた位置から末尾までを追加する。
     * 値幅を超える点がない場合も、対象Waveの最終ポイントを保持する。
     *
     * @param fromWaveIndex 新しい側の対象Wave位置
     * @param fromWaveBefore 統合先となる前Wave
     * @param fromHigh 前Wave終端の高値
     * @param fromLow 前Wave終端の安値
     * @param fromResult 生成先。呼び出し元が所有する空のポイント一覧
     */
    void buildReanalysisPoints(
        int fromWaveIndex,
        Wave &fromWaveBefore,
        double fromHigh,
        double fromLow,
        CArrayObj &fromResult
    ) {
        // 前Waveを統合先としてコピーする。
        ZigZagPointUtil::copyZigZagPointList(fromWaveBefore.zigZagPointList, fromResult);

        Wave *wave = this.waveList.At(fromWaveIndex);
        CArrayObj *fromZigZagPointList = &(wave.zigZagPointList);
        
        int addCount = 0;
        bool isBreak = false;
        
        for (int i = 1; i < fromZigZagPointList.Total(); i++) {
            ZigZagPoint *zigZagPoint = fromZigZagPointList.At(i);
            
            if (isBreak) {
                ZigZagPointUtil::addPoint(fromResult, zigZagPoint);
            } else {
                double rate = zigZagPoint.rate;
                
                // 前Wave終端レンジを超えた時点から、ポイントを統合リストへ移送する。
                if (rate > fromHigh || fromLow > rate) {
                    isBreak = true;
                    
                    ZigZagPointUtil::addPoint(fromResult, zigZagPoint);
                    addCount++;
                }
                
            }
        }
        
        if (addCount == 0) {
            // 追加ポイントがない場合は、対象Waveの最終ポイントだけを必ず保持する。
            ZigZagPoint *zigZagPoint = ZigZagPointUtil::getLastNode(fromZigZagPointList);
            
            ZigZagPointUtil::addPoint(fromResult, zigZagPoint);
        }
    }

};








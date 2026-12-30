//+------------------------------------------------------------------+
//|                                          ElliotWithHigherAll.mqh |
//|                                  Copyright 2025, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2025, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#include <Mstng\Elliot\Analysis\ElliotBase.mqh>
#include <Mstng\Elliot\Analysis\ElliotHigherSegmentPointListBuilder.mqh>
#include <Mstng\Elliot\Analysis\ElliotRecount.mqh>
#include <Mstng\Elliot\Analysis\ElliotSegmentCache.mqh>
#include <Mstng\Elliot\Analysis\ElliotSubwaves.mqh>
#include <Mstng\Elliot\Analysis\ElliotWithHigher.mqh>
#include <Mstng\Elliot\Analysis\ElliotWithHigherUtil.mqh>
#include <Mstng\Elliot\Analysis\ZigZagCorrector.mqh>
#include <Mstng\Elliot\Elliot.mqh>
#include <Mstng\Elliot\Profile\ZigZagElliotAnalysisProfile.mqh>

/**
 * 上位足と同期して下位足のElliott波動を総合分析するクラス。
 *
 * 上位足のWave区間ごとに下位足ポイントを抽出し、ZigZag補正、Wave生成、
 * 最新Waveの再分析、再カウント、内部波動設定を順に実行する。
 */
class ElliotWithHigherAll : public ElliotBase {
public:
    /**
     * シンボル、時間足および売買方向を指定して初期化する。
     *
     * @param fromSymbolName 分析対象シンボル
     * @param fromTimeFrame 分析対象時間足
     * @param fromIsBuy 売買方向。true: BUY、false: SELL
     * @param fromBuySellLabel 売買方向表示用ラベル
     */
    ElliotWithHigherAll(string fromSymbolName, ENUM_TIMEFRAMES fromTimeFrame, bool fromIsBuy, string fromBuySellLabel) {
        MarketContext context(fromSymbolName, fromTimeFrame);
        this.initialize(context, fromIsBuy, fromBuySellLabel);
    }

    /**
     * 市場コンテキストおよび売買方向を指定して初期化する。
     *
     * @param fromMarketContext 分析対象の市場コンテキスト
     * @param fromIsBuy 売買方向。true: BUY、false: SELL
     * @param fromBuySellLabel 売買方向表示用ラベル
     */
    ElliotWithHigherAll(MarketContext &fromMarketContext, bool fromIsBuy, string fromBuySellLabel) {
        this.initialize(fromMarketContext, fromIsBuy, fromBuySellLabel);
    }
    
    /**
     * デストラクタ。
     */
    ~ElliotWithHigherAll() {
    }

    /**
     * 通常チャートの分析中だけ時間足別の区間キャッシュを借りる。
     */
    void setSegmentCache(ElliotSegmentCache &fromCache) {
        this.segmentCache = GetPointer(fromCache);
        this.segmentCache.begin(this.marketContext.timeFrame);
    }

    /**
     * 上位足を基準に下位足の全分析処理を実行する。
     *
     * 分析範囲のZigZagポイントを取得し、上位足ポイントへ補正した後、
     * 上位足Wave区間ごとの下位足分析、必要時の最新Wave再分析、
     * 再カウント、内部波動設定を順に行う。
     *
     * @param elliotHigher 上位足Elliott分析結果
     * @return 分析に成功した場合true
     */
    bool analyze(Elliot &elliotHigher) {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);
        
        
        int bars = ElliotWithHigherUtil::getBars(this.logger, elliotHigher, this.marketContext);

        if (bars <= 0) {
            this.logger.info(__FUNCTION__, "higher range history is not ready");
            LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);

            return false;
        }

        
        if (!this.setZigZagPointList(bars)) {
            this.logger.error(__FUNCTION__, "setZigZagPointList false");
            LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);
            
            return false;
        }
        
        
        if (!this.correctZigZagPoint(elliotHigher)) {
            this.logger.error(__FUNCTION__, "correctZigZagPoint false");
            LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);

            return false;
        }
        
        
        if (!this.analyzeWithHigher(elliotHigher)) {
            this.logger.error(__FUNCTION__, "analyzeWithHigher false");
            LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);
            
            return false;
        }
        
        if (this.needsReanalyzeWave0) { // 再分析が必要
            if (!this.analyzeElliotWave0()) {
                this.logger.error(__FUNCTION__, "analyzeElliotWave0 false");
                LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);
                
                return false;
            }
        }
        
        if (this.isReanalyze) {
            if (!this.recount()) {
                this.logger.error(__FUNCTION__, "recount false");
                LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);

                return false;
            }

            if (!this.setSubwaves()) {
                this.logger.error(__FUNCTION__, "setSubwaves false");
                LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);

                return false;
            }
        }
        
        
        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);
        
        return true;
    }

private:
    /** 呼出元が保持する時間足別の区間キャッシュ。 */
    ElliotSegmentCache *segmentCache;

    /** 再分析を実行する場合true。 */
    bool isReanalyze;

    /** 最新Waveの再分析が必要な場合true。 */
    bool needsReanalyzeWave0;

    /**
     * 市場コンテキストおよび売買方向を初期化する。
     *
     * @param fromMarketContext 分析対象の市場コンテキスト
     * @param fromIsBuy 売買方向。true: BUY、false: SELL
     * @param fromBuySellLabel 売買方向表示用ラベル
     */
    void initialize(MarketContext &fromMarketContext, bool fromIsBuy, string fromBuySellLabel) {
        this.logger.setLevel(LOG_INFO);

        this.init(fromMarketContext, fromIsBuy, fromBuySellLabel);

        this.needsReanalyzeWave0 = false;
        this.segmentCache = NULL;
        this.isReanalyze = true;

        if (this.marketContext.timeFrame == PERIOD_M15) {
        }
    }
    
    /**
     * 上位足ポイントに合わせて下位足ZigZagポイントを補正する。
     *
     * 補正後のポイント列は、ZigZagCorrectorの結果を現在の分析対象へ反映する。
     *
     * @param elliotHigher 上位足Elliott分析結果
     * @return 上位足に合わせた補正に成功した場合true。
     */
    bool correctZigZagPoint(Elliot &elliotHigher) {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);
        
        ZigZagCorrector zigZagCorrector(this.marketContext);
        
        if (!zigZagCorrector.correct(elliotHigher, this.zigZagPointList, this.priceData, true)) {
            LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);

            return false;
        }

        if (!ZigZagPointUtil::takeZigZagPointList(zigZagCorrector.orgZigZagPointList, this.zigZagPointList)) {
            this.logger.error(__FUNCTION__, "Failed to transfer corrected ZigZag points.");
            LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);

            return false;
        }

        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);

        return true;
    }
    
    
    /**
     * ポイント列の終端価格を確認し、補正が必要か判定する。
     *
     * 現在方向の高値または安値と先頭ポイントの価格が異なる場合、
     * 波動分析用に先頭ポイントの価格を一時的に補正する。
     *
     * @param fromZigZagPointList 判定対象ポイント列
     * @param isUptrend true: 上昇波、false: 下降波
     * @param oldRate 補正前レート
     * @return 補正が必要な場合true
     */
    bool isCorrectionNeeded(CArrayObj &fromZigZagPointList, bool isUptrend, double &oldRate) {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);
        
        bool isCorrectionNeeded = false;
        
        
        ZigZagPoint *zigZagPoint = fromZigZagPointList.At(0);
        
        double rate = this.getBeforeRate(fromZigZagPointList, isUptrend);
        
        if (rate != zigZagPoint.rate) {
            double shiftRate = RateUtil::pipsToPrice(
                ZigZagElliotAnalysisProfile::getLatestPointCorrectionPips(),
                this.marketContext
            );
        
            if (isUptrend) {
                rate += shiftRate;
            } else {
                rate -= shiftRate;
            }
            
            oldRate = zigZagPoint.rate;
            zigZagPoint.rate = rate;
        
            isCorrectionNeeded = true;
        }
        
        if (this.logger.isDebugOutputEnabled()) {
            this.logger.debug(__FUNCTION__, StringFormat("isCorrectionNeeded = %s", (string)isCorrectionNeeded));
        }

        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);
        
        return isCorrectionNeeded;
    }
    
    
    /**
     * 上位足の各Wave区間と同期して下位足Waveを生成する。
     *
     * 上位足Waveの左右ポイントごとに下位足ポイントを抽出し、
     * 推進波または修正波としてWaveを追加する。
     *
     * @param elliotHigher 上位足Elliott分析結果
     * @return 同期分析に成功した場合true
     */
    bool analyzeWithHigher(Elliot &elliotHigher) {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);
        
        
        CArrayObj *waveListHigher = &(elliotHigher.waveList);
        int waveHigherTotal = waveListHigher.Total();
        
        if (this.logger.isDebugOutputEnabled()) {
            this.logger.debug(__FUNCTION__, StringFormat("waveListHigher.Total = %d", waveHigherTotal));
        }
        
        int waveTotal = (int)MathMin(
            ZigZagElliotAnalysisProfile::getHigherTimeFrameWaveLimit(),
            waveHigherTotal
        );
        
        int zigZagIndex = 0;    // 処理中のindex
        
        for (int i = 0; i < waveTotal; i++) {
            Wave *waveHigher = waveListHigher.At(i);
            
            if (this.logger.isDebugOutputEnabled()) {
                this.logger.debug(__FUNCTION__, waveHigher.toString());
            }
            
            CArrayObj *zigZagPointListHigher = &(waveHigher.orgZigZagPointList);
            
            int startPoint = zigZagPointListHigher.Total() - 1;
            
            for (int j = startPoint; j > 0; j--) {   // 後ろから
                if (this.logger.isDebugOutputEnabled()) {
                    this.logger.debug(__FUNCTION__, StringFormat("▼▼▼▼▼▼▼▼▼▼ j = %d START ▼▼▼▼▼▼▼▼▼▼", j));
                }
                
                ZigZagPoint *zigZagPointHigherRight = zigZagPointListHigher.At(j);    // ポイント右側
                ZigZagPoint *zigZagPointHigherLeft = zigZagPointListHigher.At(j - 1);    // ポイント左側
                
                int elliotIndex = zigZagPointHigherRight.elliotIndex;
                bool isDeletedHigherPoint = false;
                
                if (elliotIndex == Constant::DELETE_FLG) {
                    isDeletedHigherPoint = true;
                    elliotIndex = zigZagPointHigherRight.orgElliotIndex;
                }
                
                // 上位足のElliott番号から下位足Waveの種別を決める。
                bool isMotive = false;
        
                if (Util::isOdd(elliotIndex)) {  // 奇数は推進波
                    isMotive = true;
                }
                
                bool isUptrend = waveHigher.isUptrend;
                    
                if (Util::isEven(elliotIndex)) {    // 偶数は修正波
                    isUptrend = !isUptrend;
                }
                
                CArrayObj zigZagPointListWithHigher;
                
                bool result = ElliotWithHigherUtil::getZigZagPointWithHigher(this.logger, this.zigZagPointList, zigZagIndex,
                                                zigZagPointHigherLeft, zigZagPointHigherRight, 
                                                zigZagPointListWithHigher, isUptrend, 
                                                zigZagIndex);
                
                if (!result) {
                    this.logger.error(__FUNCTION__, "ElliotWithHigherUtil::getZigZagPointWithHigher false");
                    LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);
                    
                    return false;
                }
                
                if (this.logger.isDebugOutputEnabled()) {
                    this.logger.debug(__FUNCTION__, StringFormat("zigZagIndex = %d", zigZagIndex));
                    this.logger.debug(__FUNCTION__, "上位足からZigZagPointList取得");
                }

                LogUtil::printZigZagPointList(logger, __FUNCTION__, zigZagPointListWithHigher);
                
                int zigZagPointTotal = zigZagPointListWithHigher.Total();
                
                if (zigZagPointTotal >= 2) {
                    bool isLatest = false;
                
                    if (i == 0 && j == startPoint) {
                        isLatest = true;  // 最新波動
                    }

                    bool isConfirmedHigherCorrectiveSegment = false;

                    if (!isLatest
                            && !isDeletedHigherPoint
                            && !zigZagPointHigherLeft.isAddedPoint
                            && !zigZagPointHigherRight.isAddedPoint
                            && elliotIndex >= 2
                            && Util::isEven(elliotIndex)) {
                        isConfirmedHigherCorrectiveSegment = true;
                    }

                    if (this.logger.isDebugOutputEnabled()) {
                        this.logger.debug(__FUNCTION__, StringFormat("isMotive = %s", (string)isMotive));
                        this.logger.debug(__FUNCTION__, StringFormat("isUptrend = %s", (string)isUptrend));
                        this.logger.debug(__FUNCTION__, StringFormat("isLatest = %s", (string)isLatest));
                    }
                    
                    
                    // 最新ポイントを一時補正する。
                    bool isCorrect = false;
                    double oldRate = 0;
                    int totalBefore = this.waveList.Total();
                    
                    if (isLatest) {
                        ZigZagPoint *zigZagPoint0 = zigZagPointListWithHigher.At(0);
        
                        if ((isUptrend && zigZagPoint0.isPeak && this.isBuy) 
                                || (!isUptrend && !zigZagPoint0.isPeak && !this.isBuy)) {
                            isCorrect = this.isCorrectionNeeded(zigZagPointListWithHigher, isUptrend, oldRate);
                        }
                    } else {
                    }
                    
                    if (!this.getWaveWithHigher(
                            zigZagPointListWithHigher,
                            isMotive,
                            isUptrend,
                            isLatest,
                            true
                        )) {    // 波動分析
                        this.logger.error(__FUNCTION__, "getWaveWithHigher false");
                        LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);

                        return false;
                    }

                    if (isConfirmedHigherCorrectiveSegment) {
                        int totalAfter = this.waveList.Total();
                        ElliotHigherSegmentPointListBuilder pointListBuilder;
                        CArrayObj higherCorrectivePointList;

                        if (pointListBuilder.buildFromWaveRange(
                                this.marketContext,
                                this.waveList,
                                totalBefore,
                                totalAfter - 1,
                                zigZagPointHigherLeft,
                                zigZagPointHigherRight,
                                isUptrend,
                                higherCorrectivePointList
                            )) {
                            if (!this.waveList.DeleteRange(
                                    totalBefore,
                                    totalAfter - 1
                                )) {
                                this.logger.error(
                                    __FUNCTION__,
                                    "Failed to replace higher corrective segment waves"
                                );
                                LogUtil::printMethodEnd(
                                    this.logger,
                                    __FUNCTION__,
                                    false
                                );

                                return false;
                            }

                            WaveUtil::addWave(
                                this.logger,
                                this.waveList,
                                this.marketContext,
                                higherCorrectivePointList,
                                false,
                                isUptrend
                            );
                        } else {
                            if (this.logger.isDebugOutputEnabled()) {
                                this.logger.debug(
                                    __FUNCTION__,
                                    StringFormat(
                                        "Skip post-analysis higher corrective segment grouping. reason=%s",
                                        pointListBuilder.getErrorMessage()
                                    )
                                );
                            }
                        }
                    }
                    
                    if (isCorrect) {    // 一時補正したrateを戻す。
                        Wave *wave = this.waveList.At(0);
                        
                        ZigZagPoint *zigZagPointLast = ZigZagPointUtil::getLastNode(wave.zigZagPointList);
                        
                        zigZagPointLast.rate = oldRate;
                    }

                    if (!this.replaceHigherThreeWaveContinuation(
                            totalBefore,
                            zigZagPointHigherLeft,
                            zigZagPointHigherRight,
                            isMotive,
                            isUptrend
                        )) {
                        this.logger.error(
                            __FUNCTION__,
                            "replaceHigherThreeWaveContinuation false"
                        );
                        LogUtil::printMethodEnd(
                            this.logger,
                            __FUNCTION__,
                            false
                        );

                        return false;
                    }
                    
                    if (isLatest) {
                    if (elliotHigher.isBuy == this.isBuy) { // トレンド一致の場合
                        this.addPointToWave0();
                            
                        } else {
                            if (!this.addWave0()) {
                                this.logger.error(__FUNCTION__, "addWave0 false");
                                LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);
                                
                                return false;
                            }
                        }
                    }
                    
                } else {    // ポイントが2未満は分析不可
                }
                
                
                if (this.logger.isDebugOutputEnabled()) {
                    this.logger.debug(__FUNCTION__, StringFormat("▲▲▲▲▲▲▲▲▲▲ j = %d END ▲▲▲▲▲▲▲▲▲▲", j));
                    this.logger.debug(__FUNCTION__, "");
                }
            }
            
        }
    
        this.analyzeWave();
        
        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);
        
        return true;
    }

    /**
     * 親1区間内で3分割された子Waveを単一Waveへ置換する。
     *
     * 既存の修正区間統合後にWaveが厳密に3件残り、親方向・逆方向・
     * 親方向の構造、共有境界および親境界がすべて一致する場合だけ
     * 4つの境界アンカーへ再構築して置換する。条件外は既存Waveを維持する。
     *
     * @param fromWaveIndexStart 今回の親区間で追加したWaveの開始位置
     * @param fromHigherLeftPoint 親区間の古い側境界
     * @param fromHigherRightPoint 親区間の新しい側境界
     * @param fromIsMotive 親区間が推進波の場合true
     * @param fromIsUptrend 親区間が上昇方向の場合true
     * @return 置換成功または対象外の場合true。置換処理失敗時false
     */
    bool replaceHigherThreeWaveContinuation(
        const int fromWaveIndexStart,
        ZigZagPoint &fromHigherLeftPoint,
        ZigZagPoint &fromHigherRightPoint,
        const bool fromIsMotive,
        const bool fromIsUptrend
    ) {
        int waveTotal = this.waveList.Total();

        if (fromWaveIndexStart < 0
                || waveTotal - fromWaveIndexStart != 3) {
            return true;
        }

        int waveIndexEnd = waveTotal - 1;
        ElliotHigherSegmentPointListBuilder pointListBuilder;
        CArrayObj continuationAnchorPointList;

        if (!pointListBuilder.buildFromThreeWaveContinuationRange(
                this.marketContext,
                this.waveList,
                fromWaveIndexStart,
                waveIndexEnd,
                fromHigherLeftPoint,
                fromHigherRightPoint,
                fromIsUptrend,
                fromIsMotive,
                continuationAnchorPointList
            )) {
            if (this.logger.isDebugOutputEnabled()) {
                this.logger.debug(
                    __FUNCTION__,
                    StringFormat(
                        "Skip higher three wave continuation grouping. reason=%s",
                        pointListBuilder.getErrorMessage()
                    )
                );
            }

            return true;
        }

        if (!this.waveList.DeleteRange(
                fromWaveIndexStart,
                waveIndexEnd
            )) {
            this.logger.error(
                __FUNCTION__,
                "Failed to replace higher three wave continuation"
            );

            return false;
        }

        WaveUtil::addWave(
            this.logger,
            this.waveList,
            this.marketContext,
            continuationAnchorPointList,
            fromIsMotive,
            fromIsUptrend
        );

        return true;
    }

    /**
     * 上位足区間から抽出したポイント列をWaveとして分析する。
     *
     * 2点のみの場合は最小構成のWaveとして追加し、3点以上の場合は
     * ElliotWithHigherで分析したうえで必要に応じて再分析を繰り返す。
     *
     * @param fromZigZagPointList 分析対象ポイント列
     * @param isMotive true: 推進波、false: 修正波
     * @param isUptrend true: 上昇波、false: 下降波
     * @param isLatest 最新区間の場合true
     * @param fromRegularSegment 上位足から直接切り出した通常区間だけを再利用対象とする
     * @return Wave分析に成功した場合true
     */
    bool getWaveWithHigher(CArrayObj &fromZigZagPointList, bool isMotive, bool isUptrend, bool isLatest,
            const bool fromRegularSegment = false) {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);

        int total = fromZigZagPointList.Total();
        if (this.logger.isDebugOutputEnabled()) {
            this.logger.debug(__FUNCTION__, StringFormat("total = %d", total));
        }

        if (total == 2) {
            if (this.logger.isDebugOutputEnabled()) {
                this.logger.debug(__FUNCTION__, " 分析不要");
            }

            bool added = this.addWavePoint2(fromZigZagPointList, isMotive, isUptrend);
            if (!added) {
                this.logger.error(__FUNCTION__, "addWavePoint2 false");
            }

            LogUtil::printMethodEnd(this.logger, __FUNCTION__, added);

            return added;
        }

        int maxRounds = ZigZagElliotAnalysisProfile::getHigherReanalyzeMaxRounds();
        ElliotSegmentSnapshot *segment = this.selectSegmentForAnalysis(fromZigZagPointList, fromRegularSegment, isLatest);
        bool reused = this.tryReuseSegment(segment, fromZigZagPointList, isMotive, isUptrend, maxRounds, isLatest);
        if (this.segmentCache != NULL && fromRegularSegment && !isLatest) {
            DrawWorkload::recordPastSegment(this.marketContext.timeFrame, segment != NULL, reused);
        }

        if (reused) {
            LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);

            return true;
        }

        ElliotWithHigher elliotWithHigher(this.marketContext, this.isBuy, this.buySellLabel,
            fromZigZagPointList, isMotive, isLatest);
        if (!this.analyzeSegment(elliotWithHigher, maxRounds)) {
            LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);

            return false;
        }

        this.appendSegment(elliotWithHigher.waveList);
        this.storeSegment(segment, fromZigZagPointList, isMotive, isUptrend, maxRounds, elliotWithHigher.waveList);
        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);

        return true;
    }

    /**
     * 通常区間の再分析時だけ、照合と結果保存に使う区間を選択する。
     */
    ElliotSegmentSnapshot *selectSegmentForAnalysis(CArrayObj &fromPoints, const bool fromRegularSegment,
            const bool fromLatest) {
        if (!fromRegularSegment || !this.isReanalyze || this.segmentCache == NULL) {
            return NULL;
        }

        if (fromLatest) {
            return this.segmentCache.selectLatest(fromPoints);
        }

        return this.segmentCache.selectSegment(fromPoints);
    }

    /**
     * 対象区間だけ照合を計測し、入力が一致した場合は保存済みWaveから今回の結果を作る。
     */
    bool tryReuseSegment(ElliotSegmentSnapshot *fromSegment, CArrayObj &fromPoints,
            bool fromMotive, bool fromUptrend, int fromMaxRounds, const bool fromLatest) {
        if (fromSegment == NULL) {
            return false;
        }

        if (!fromSegment.matches(this.marketContext, this.isBuy, this.buySellLabel,
                fromMotive, fromUptrend, fromMaxRounds, fromPoints)) {
            if (fromLatest) {
                DrawWorkload::recordCheck(segmentLatestMiss);

                return false;
            }

            fromSegment = this.segmentCache.findOtherSegment(this.marketContext, this.isBuy, this.buySellLabel,
                    fromMotive, fromUptrend, fromMaxRounds, fromPoints);
            if (fromSegment == NULL) {
                DrawWorkload::recordCheck(segmentMiss);

                return false;
            }

            DrawWorkload::recordCheck(segmentRelocated);
        }

        if (fromLatest) {
            DrawWorkload::recordCheck(segmentLatestHit);
        } else {
            DrawWorkload::recordCheck(segmentHit);
        }

        this.appendSegment(fromSegment.waves);

        return true;
    }

    /**
     * 分析結果を追加した後でのみ、作業用Waveの所有権をキャッシュへ渡す。
     */
    void storeSegment(ElliotSegmentSnapshot *fromSegment, CArrayObj &fromPoints,
            bool fromMotive, bool fromUptrend, int fromMaxRounds, CArrayObj &fromWaves) {
        if (fromSegment != NULL) {
            fromSegment.store(this.marketContext, this.isBuy, this.buySellLabel,
                fromMotive, fromUptrend, fromMaxRounds, fromPoints, fromWaves);
        }
    }

    /**
     * 1区間の初回分析を実行し、複数のWaveが残った場合だけ再分析に進む。
     */
    bool analyzeSegment(ElliotWithHigher &fromAnalysis, const int fromMaxRounds) {
        if (!fromAnalysis.analyze()) {
            this.logger.error(__FUNCTION__, "elliotWithHigher.analyze false");

            return false;
        }

        int totalHigher = fromAnalysis.waveList.Total();
        if (this.logger.isDebugOutputEnabled()) {
            this.logger.debug(__FUNCTION__, StringFormat("elliotWithHigher.waveList.Total = %d", totalHigher));
        }

        if (!this.isReanalyze || totalHigher <= 1) {
            return true;
        }

        // 1波にまとまった時点、または1周して変化がなかった時点で終了する。
        for (int i = 0; i < fromMaxRounds; i++) {
            bool changed = false;
            if (!this.reanalyzeSegment(fromAnalysis, changed)) {
                return false;
            }

            if (fromAnalysis.waveList.Total() == 1 || !changed) {
                break;
            }
        }

        return true;
    }

    /**
     * 同方向、3波継続、左側、右側の順で1周だけ再分析する。
     *
     * @param toChanged 今回の周回でいずれかの再分析を実施した場合true
     * @return 実行した再分析がすべて成功した場合true
     */
    bool reanalyzeSegment(ElliotWithHigher &fromAnalysis, bool &toChanged) {
        if (!fromAnalysis.reanalyzeSameTrend()) {
            this.logger.error(__FUNCTION__, "elliotWithHigher.reanalyzeSameTrend false");

            return false;
        }

        toChanged = fromAnalysis.wasReanalysisPerformed();
        if (fromAnalysis.waveList.Total() == 1) {
            return true;
        }

        // 3波に満たない場合は走査対象がなく、作業用の波動・点列の複製も不要。
        if (fromAnalysis.waveList.Total() >= 3) {
            if (!fromAnalysis.reanalyzeThreeWaveContinuation()) {
                this.logger.error(__FUNCTION__, "elliotWithHigher.reanalyzeThreeWaveContinuation false");

                return false;
            }

            toChanged = fromAnalysis.wasReanalysisPerformed() || toChanged;
        }

        if (fromAnalysis.waveList.Total() == 1) {
            return true;
        }

        if (!fromAnalysis.reanalyzeNarrowWaveLeft()) {
            this.logger.error(__FUNCTION__, "elliotWithHigher.reanalyzeNarrowWaveLeft false");

            return false;
        }

        toChanged = fromAnalysis.wasReanalysisPerformed() || toChanged;
        if (fromAnalysis.waveList.Total() == 1) {
            return true;
        }

        // 右側の探索範囲は1から波動数-2まで。左側の再分析後の件数で判断する。
        if (fromAnalysis.waveList.Total() >= 3) {
            if (!fromAnalysis.reanalyzeNarrowWaveRight()) {
                this.logger.error(__FUNCTION__, "elliotWithHigher.reanalyzeNarrowWaveRight false");

                return false;
            }

            toChanged = fromAnalysis.wasReanalysisPerformed() || toChanged;
        }

        return true;
    }

    /**
     * 後続の分析で保存済みWaveが書き変わらないよう、通常時と同じ方法で点を複製する。
     */
    void appendSegment(CArrayObj &fromWaves) {
        for (int i = 0; i < fromWaves.Total(); i++) {
            Wave *wave = fromWaves.At(i);
            WaveUtil::addWave(this.logger, this.waveList, this.marketContext, wave.zigZagPointList, wave.isMotive, wave.isUptrend);
        }
    }

    /**
     * 2点を逆順の参照リストに並べ、Wave生成時だけ複製して追加する。
     *
     * @param fromZigZagPointList 追加元ポイント列
     * @param isMotive true: 推進波、false: 修正波
     * @param isUptrend true: 上昇波、false: 下降波
     * @return 逆順の参照リストの準備に成功した場合true
     */
    bool addWavePoint2(CArrayObj &fromZigZagPointList, bool isMotive, bool isUptrend) {
        CArrayObj zigZagPointListAdd;
        zigZagPointListAdd.FreeMode(false);

        // 元ポイントは所有せず、逆順化のためだけの複製を省く。
        for (int i = fromZigZagPointList.Total() - 1; i >= 0; i--) {
            ZigZagPoint *zigZagPoint = fromZigZagPointList.At(i);

            if (zigZagPoint == NULL || !zigZagPointListAdd.Add(zigZagPoint)) {
                this.logger.error(__FUNCTION__, "Failed to add reverse ZigZag point reference.");

                return false;
            }
        }

        WaveUtil::addWave(this.logger, this.waveList, this.marketContext, zigZagPointListAdd, isMotive, isUptrend);

        return true;
    }
    
    /**
     * 最新Waveを作業用リストで再分析し、妥当な結果を反映する。
     *
     * @return 再分析に成功した場合true
     */
    bool analyzeElliotWave0() {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);
        
        // 直後に破棄していた一覧の所有権を移し、過去のWaveとポイント列を複製しない。
        CArrayObj workWaveList;
        if (this.waveList.Total() == 0 || !WaveUtil::takeWaveList(this.waveList, workWaveList)) {
            this.logger.error(__FUNCTION__, "Failed to transfer working waves.");
            LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);

            return false;
        }

        Wave *wave0 = workWaveList.At(0);
        CArrayObj fromZigZagPointList;
        // 最新Waveは再分析後に破棄する。作業点の親参照を外してから価格を一時補正する。
        if (!ZigZagPointUtil::takeZigZagPointList(wave0.zigZagPointList, fromZigZagPointList)
                || fromZigZagPointList.Total() == 0) {
            this.logger.error(__FUNCTION__, "Failed to transfer latest wave points.");
            LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);

            return false;
        }
        
        double rate = this.getBeforeRate(fromZigZagPointList, wave0.isUptrend);
        double shiftRate = RateUtil::pipsToPrice(
            ZigZagElliotAnalysisProfile::getLatestPointCorrectionPips(),
            this.marketContext
        );
        
        if (wave0.isUptrend) {
            rate += shiftRate;
        } else {
            rate -= shiftRate;
        }
        
        
        ZigZagPoint *zigZagPointLast = ZigZagPointUtil::getLastNode(fromZigZagPointList);
        double workRate = zigZagPointLast.rate;
        
        zigZagPointLast.rate = rate;
        
        // 複製済みの作業ポイントを末尾から移し、再複製と先頭挿入による移動を省く。
        CArrayObj reZigZagPointList;

        for (int i = fromZigZagPointList.Total() - 1; i >= 0; i--) {
            ZigZagPoint *zigZagPoint = fromZigZagPointList.Detach(i);

            if (zigZagPoint == NULL) {
                this.logger.error(__FUNCTION__, "Failed to detach reverse ZigZag point.");
                LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);

                return false;
            }

            if (!reZigZagPointList.Add(zigZagPoint)) {
                delete zigZagPoint;
                this.logger.error(__FUNCTION__, "Failed to add reverse ZigZag point.");
                LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);

                return false;
            }
        }
        
        
        if (!this.getWaveWithHigher(reZigZagPointList, wave0.isMotive, wave0.isUptrend, false)) {
            this.logger.error(__FUNCTION__, "getWaveWithHigher false");
            
            LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);
            
            return false;
        }
        
        // 一時補正したポイントを戻す。
        wave0 = this.waveList.At(0);
        zigZagPointLast = ZigZagPointUtil::getLastNode(wave0.zigZagPointList);
        zigZagPointLast.rate = workRate;
        
        
        // 再分析前の最新Waveを除き、退避時に複製済みの過去Waveを順序どおり戻す。
        workWaveList.Delete(0);

        if (workWaveList.Total() > 0 && !this.waveList.AddArray(GetPointer(workWaveList))) {
            this.logger.error(__FUNCTION__, "Failed to transfer historical waves.");
            LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);

            return false;
        }

        // ポイントの親Wave参照は退避時に設定済み。移管後は作業リストから解放しない。
        workWaveList.FreeMode(false);

        this.analyzeWave();
        
        
        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);
        
        return true;
    }
    
    /**
     * 直近ポイント群から、現在方向に対する高値/安値を取得する。
     *
     * @param fromZigZagPointList 取得対象のポイント列
     * @param isUptrend true: 上昇トレンド方向、false: 下降トレンド方向
     * @return 方向上の高値または低値
     */
    double getBeforeRate(CArrayObj &fromZigZagPointList, bool isUptrend) {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);
        
        LogUtil::printZigZagPointList(this.logger, __FUNCTION__, fromZigZagPointList);
        
        ZigZagPoint *zigZagPoint0 = fromZigZagPointList.At(0);
        double rate = zigZagPoint0.rate;
        
        int total = fromZigZagPointList.Total();
        
        if (this.logger.isDebugOutputEnabled()) {
            this.logger.debug(__FUNCTION__, StringFormat("total = %d", total));
        }
        
        for (int i = 1; i < total - 1; i++) {
            ZigZagPoint *zigZagPoint = fromZigZagPointList.At(i);
            
            if (isUptrend) {
                if (zigZagPoint.rate > rate) {
                    rate = zigZagPoint.rate;
                }
            } else {
                if (zigZagPoint.rate < rate) {
                    rate = zigZagPoint.rate;
                }
            }
        }
        
        if (logger.isDebugOutputEnabled()) {
            logger.debug(__FUNCTION__, StringFormat("rate = %f", rate));
        }

        LogUtil::printMethodEnd(logger, __FUNCTION__, true);
        
        return rate;
    }
    
    /**
     * 上位足と異なる方向の最新Waveを追加する。
     *
     * @return 最新Waveを追加できた場合true
     */
    bool addWave0() {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);
        
        
        Wave *wave0 = this.waveList.At(0);
        
        if (this.logger.isDebugOutputEnabled()) {
            this.logger.debug(__FUNCTION__, StringFormat("wave0 = %s", wave0.toString()));
        }
        
        ZigZagPoint *latestZigZagPoint = wave0.getLatestPoint();
        
        int zigZagIndex = ZigZagPointUtil::getIndex(this.logger, this.zigZagPointList, latestZigZagPoint);
        
        if (this.logger.isDebugOutputEnabled()) {
            this.logger.debug(__FUNCTION__, StringFormat("zigZagIndex = %d", zigZagIndex));
        }
        
        if (zigZagIndex > 0) {  // 0は追加なし
            if (zigZagIndex == 1) {  // ポイント数=1
                if (this.logger.isDebugOutputEnabled()) {
                    this.logger.debug(__FUNCTION__, "zigZagIndex 1");
                }
                
                ZigZagPoint *zigZagPoint = this.zigZagPointList.At(0);
                
                ZigZagPointUtil::addPoint(wave0.zigZagPointList, zigZagPoint);
                
            } else {    // 2以上
                if (this.logger.isDebugOutputEnabled()) {
                    this.logger.debug(__FUNCTION__, "zigZagIndex 2以上");
                }
                
                CArrayObj workZigZagPointList;
        
                for (int i = 0; i <= zigZagIndex; i++) {
                    ZigZagPoint *zigZagPoint = this.zigZagPointList.At(i);
                    
                    ZigZagPointUtil::addPoint(workZigZagPointList, zigZagPoint);
                }

                
                // 直後に破棄していた一覧の所有権を移し、過去のWaveとポイント列を複製しない。
                CArrayObj workWaveList;
                if (this.waveList.Total() == 0 || !WaveUtil::takeWaveList(this.waveList, workWaveList)) {
                    this.logger.error(__FUNCTION__, "Failed to transfer working waves.");
                    LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);

                    return false;
                }

                Wave *wave0 = workWaveList.At(0);
                
                if (!this.getWaveWithHigher(workZigZagPointList, !wave0.isMotive, !wave0.isUptrend, true)) {
                    this.logger.error(__FUNCTION__, "getWaveWithHigher false");
                    
                    LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);
                    
                    return false;
                }
                
                for (int i = 0; i < workWaveList.Total(); i++) {
                    Wave *wave = workWaveList.At(i);
                    wave.index = i + 1;    // indexの再設定
                }

                // 退避時に複製・親Wave参照の設定が済んだWaveをまとめて移す。
                if (workWaveList.Total() > 0 && !this.waveList.AddArray(GetPointer(workWaveList))) {
                    this.logger.error(__FUNCTION__, "Failed to transfer historical waves.");
                    LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);

                    return false;
                }

                workWaveList.FreeMode(false);

                LogUtil::printWaveList(this.logger, __FUNCTION__, this.waveList);

            }
        }
        
        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);
        
        return true;
    }
        
    
    
    /**
     * 上位足と同方向の場合に最新ポイントをwaveList[0]へ追加する。
     *
     * Wave全体の再分析は行わず、最新Waveのポイント列だけを更新する。
     */
    void addPointToWave0() {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);
        
        Wave *wave0 = this.waveList.At(0);
        ZigZagPoint *latestZigZagPoint = wave0.getLatestPoint();
        
        int zigZagIndex = ZigZagPointUtil::getIndex(this.logger, this.zigZagPointList, latestZigZagPoint);
        
        for (int i = zigZagIndex - 1; i >= 0; i--) { // 最新より右側を追加
            ZigZagPoint *zigZagPoint = this.zigZagPointList.At(i);
            
            ZigZagPointUtil::addPoint(wave0.zigZagPointList, zigZagPoint);
            
            this.needsReanalyzeWave0 = true;    // 再分析が必要
        }
        
        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);
    }
    
    /**
     * 生成した全WaveへElliott再カウントを適用する。
     *
     * @return 再カウントと結果の引き継ぎに成功した場合true。
     */
    bool recount() {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);
        
        
        ElliotRecount elliotRecount(this.marketContext);
        if (!WaveUtil::takeWaveList(this.waveList, elliotRecount.waveList)) {
            LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);

            return false;
        }
        
        if (!elliotRecount.recount()) {
            LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);

            return false;
        }
        
        // 再カウント用の独立した一覧はここで使い終わる。
        if (!WaveUtil::takeWaveList(elliotRecount.waveList, this.waveList)) {
            LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);

            return false;
        }
        
        this.analyzeWave();
        
        
        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);

        return true;
    }
    
    /**
     * 生成した全Waveへ内部波動ラベルを設定する。
     *
     * @return ラベル設定済みの一覧を引き継げた場合true。
     */
    bool setSubwaves() {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);
        
        
        ElliotSubwaves elliotSubwaves(this.marketContext);
        if (!WaveUtil::takeWaveList(this.waveList, elliotSubwaves.waveList)) {
            LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);

            return false;
        }
        
        elliotSubwaves.setSubwaves();
        
        if (!WaveUtil::takeWaveList(elliotSubwaves.waveList, this.waveList)) {
            LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);

            return false;
        }

        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);

        return true;
    }
};    
















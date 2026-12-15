//+------------------------------------------------------------------+
//|                                                   DrawElliot.mqh |
//|                                  Copyright 2025, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+
#property copyright "Copyright 2025, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#include <Mstng\Draw\DrawChartTextBounds.mqh>
#include <Mstng\Draw\DrawElliotSummary.mqh>
#include <Mstng\Draw\DrawProperties.mqh>
#include <Mstng\Draw\DrawWaveObjectCache.mqh>
#include <Mstng\Draw\ElliotParentDisplayRange.mqh>
#include <Mstng\Draw\ElliotWaveLabelBuilder.mqh>
#include <Mstng\Draw\ElliotWaveLabelFrameCache.mqh>
#include <Mstng\Draw\ElliotWaveLabelPosition.mqh>
#include <Mstng\Draw\ElliotWaveLabelRenderer.mqh>
#include <Mstng\Draw\ElliotWaveLabelTextCache.mqh>
#include <Mstng\Draw\ElliotWaveLabelViewport.mqh>
#include <Mstng\Draw\WaveDrawTiming.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\Util\UtilAll.mqh>

/**
 * Elliotの波形と状態情報をチャート上に表形式およびラベル付きで描画するクラス。
 */
class DrawElliot {
public:
    /**
     * 通常表は使用時に列を準備するため、表示モードだけを保持する。
     *
     * @param fromSimpleDisplay 簡易表示の場合true
     * @param fromHigherTimeFrameDisplayCount 波動ラベルを表示する上位時間足数
     */
    DrawElliot(
        bool fromSimpleDisplay = false,
        int fromHigherTimeFrameDisplayCount = 2
    ) : summary(fromSimpleDisplay) {
        this.logger.setLevel(LOG_INFO);
        this.waveObjectCache = NULL;
        this.labelPositions = NULL;
        this.labelTexts = NULL;
        this.labelFrames = NULL;
        this.parentInfoVisible = false;
        this.parentDisplayRange = ELLIOT_PARENT_LATEST_POINT;
        this.clampVertical = false;
        this.reservedRightWidth = 0;
        this.adjustRightBoundary = true;
        this.higherTimeFrameDisplayCount = fromHigherTimeFrameDisplayCount;

        if (this.higherTimeFrameDisplayCount != 2
                && this.higherTimeFrameDisplayCount != 3) {
            this.higherTimeFrameDisplayCount = 2;
        }

        this.layoutHigherTimeFrameDisplayCount = 2;
    }
    
    /**
     * デストラクタ。
     */
    ~DrawElliot() {
        
    }

    /**
     * 波動文字を描かない右端の幅を設定する。0は従来の配置を使用する。
     *
     * @param fromWidth チャート右端から確保する幅。
     */
    void setReservedRightWidth(int fromWidth) {
        this.reservedRightWidth = (int)MathMax(0, fromWidth);
    }

    /**
     * 描画元が保持する座標キャッシュを今回の波動ラベル描画に使用する。
     */
    void setLabelPositions(ElliotLabelPositionCache *fromPositions) {
        this.labelPositions = fromPositions;
    }

    /**
     * 描画元が保持する本文キャッシュを今回の波動ラベル描画に使用する。
     */
    void setLabelTexts(ElliotWaveLabelTextCache *fromTexts) {
        this.labelTexts = fromTexts;
    }

    /**
     * 描画元が保持する時間足ごとの照合情報を借用する。
     */
    void setLabelFrames(ElliotWaveLabelFrameCache *fromFrames) {
        this.labelFrames = fromFrames;
    }

    /**
     * Elliot分析結果を描画する。
     *
     * @param fromElliotAll Elliot解析結果
     * @param fromIsElliotInfoVisible エリオット情報表示有無
     * @param fromClampVertical Elliottラベルを上下端へ収める場合true
     * @param fromWaveObjectCache 呼出し元が所有する差分キャッシュ。NULLは従来描画
     * @param fromParentInfoVisible 現在足・上位足の副次波に各時間足の親波情報を添える場合true
     * @param fromParentDisplayRange 親情報を表示する波動の範囲
     * @param fromTiming 波動描画の計測先。NULLの場合は計測しない
     */
    void draw(
        ElliotAll *fromElliotAll,
        bool fromIsElliotInfoVisible = true,
        bool fromClampVertical = false,
        DrawWaveObjectCache *fromWaveObjectCache = NULL,
        bool fromParentInfoVisible = false,
        ElliotParentDisplayRange fromParentDisplayRange = ELLIOT_PARENT_LATEST_POINT,
        WaveDrawTiming *fromTiming = NULL
    ) {
        this.elliotAll = fromElliotAll;
        this.clampVertical = fromClampVertical;
        this.waveObjectCache = fromWaveObjectCache;
        this.labelViewport.reset();
        this.parentInfoVisible = fromParentInfoVisible;
        this.parentDisplayRange = fromParentDisplayRange;
        if (this.waveObjectCache == NULL) {
            ObjectsDeleteAll(0, Constant::PREFIX + "ElliotParent", 0, -1);
        }

        
        this.logger.setMarketContext(this.elliotAll.marketContext);
        
        LogUtil::printMethodStart(this.logger, __FUNCTION__);
        
        if (fromIsElliotInfoVisible) {
            this.setLabel();
        }
        
        this.layoutHigherTimeFrameDisplayCount =
            this.getLayoutHigherTimeFrameDisplayCount();

        this.adjustRightBoundary = true;
        if (this.reservedRightWidth > 0) {
            this.adjustRightBoundary = DrawChartTextBounds::shouldAdjustRightBoundary(
                this.elliotAll.marketContext.symbolName,
                this.elliotAll.marketContext.timeFrame
            );
        }

        WaveDrawTiming::markLabel(fromTiming, waveLabelPrepare);
        for (int higherIndex = this.layoutHigherTimeFrameDisplayCount;
                higherIndex >= 0;
                higherIndex--) {
            Elliot *elliot = this.elliotAll.getElliot(
                this.elliotAll.marketContext.timeFrame,
                higherIndex
            );

            if (elliot == NULL) {
                WaveDrawTiming::markLabel(fromTiming, waveLabelLookup);
                continue;
            }

            int fontSizeIncrease = higherIndex * 2;
            double upLevel = 0;

            if (higherIndex > 0) {
                upLevel = (double)(higherIndex + 1);
            }

            double downLevel = (double)(higherIndex + 1) * 1.5;

            // 上位3足目は拡大フォント同士の間隔を上下で広げる。
            if (higherIndex == 3) {
                upLevel += 0.5;
                downLevel += 1.5;
            }

            int edgeLane =
                this.layoutHigherTimeFrameDisplayCount - higherIndex;

            ulong frameStart = WaveDrawTiming::markLabel(fromTiming, waveLabelLookup);
            this.setElliot(
                elliot,
                "Elliot" + IntegerToString(higherIndex),
                fontSizeIncrease,
                upLevel,
                downLevel,
                edgeLane,
                fromTiming
            );
            WaveDrawTiming::finishFrame(fromTiming, frameStart, higherIndex > 0);
        }

        if (fromIsElliotInfoVisible) {
            this.setElliotTable();
        }
        
        
        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);
    }
    
    /**
     * 指定Elliotの波形ラベルを描画する。
     *
     * @param elliot 描画対象Elliot
     * @param fromName オブジェクト名プレフィックス
     * @param fromFontSize 文字サイズ加算値
     * @param upLevel 上方向オフセット
     * @param downLevel 下方向オフセット
     * @param fromEdgeLane 上下端で使用する表示レーン
     * @param fromTiming 波動描画の計測先
     */
    void setElliot(
        Elliot &elliot,
        string fromName,
        int fromFontSize,
        double upLevel,
        double downLevel,
        int fromEdgeLane,
        WaveDrawTiming *fromTiming = NULL
    ) {
        //this.logger.setLevel(LOG_DEBUG);
        
        LogUtil::printMethodStart(this.logger, __FUNCTION__);
        
        
        int fontSize = drawProperties.elliotFontSize + fromFontSize;
        
        CArrayObj *waveList = &(elliot.waveList);
        
        int waveTotal = waveList.Total();
        
        if (this.logger.isDebugOutputEnabled()) {
            this.logger.debug(__FUNCTION__, StringFormat("waveTotal = %d", waveTotal));
        }
        
        //LogUtil::printWaveList(this.logger, __FUNCTION__, waveList);

        bool trackFrame = this.labelFrames != NULL && this.labelTexts != NULL
            && this.waveObjectCache != NULL && this.labelPositions != NULL && waveTotal > 0;
        ElliotWaveLabelLayout layout;
        int start = 0;
        int textStart = 0;
        if (trackFrame) {
            this.getFrameLayout(elliot, fromName, fontSize, upLevel, downLevel, layout);
            if (this.labelFrames.reuse(fromEdgeLane, layout, elliot, this.waveObjectCache, this.labelTexts)) {
                this.labelPositions.retainFrame(elliot.marketContext.timeFrame);
                LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);

                return;
            }

            start = this.waveObjectCache.requestCount();
            textStart = this.labelTexts.position();
        }

        DrawChartTextContext drawContext;
        drawContext.labelPositions = this.labelPositions;
        drawContext.labelTimeFrame = elliot.marketContext.timeFrame;
        
        for (int i = 0; i < waveTotal; i++) {
            Wave *wave = waveList.At(i);
            
            /*if (i == 0 || i == 1) {
                LogUtil::printZigZagPointList(this.logger, __FUNCTION__, wave.zigZagPointList);
            }*/
            
            this.setWave(wave, fromName, fontSize, upLevel, downLevel, fromEdgeLane, drawContext, fromTiming);
        }

        if (trackFrame && !this.labelPositions.hasConversionFailure()) {
            this.labelFrames.remember(fromEdgeLane, layout, elliot, start, textStart,
                this.waveObjectCache.requestCount() - start);
        }

        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);
        
        //this.logger.setLevel(LOG_INFO);
    }
    
    /**
     * 全時間足Elliotのサマリー表を描画する。
     */
    void setElliotTable() {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);
        
        int objY = 70;
        int elliotHeihgt = 40;
        
        CArrayObj *elliotList = &(this.elliotAll.elliotList);
        
        for (int i = elliotList.Total() - 1; i >= 0; i--) {
            Elliot *elliot = elliotList.At(i);
            
            this.setElliotTable(elliot, objY);
                
            objY += (int)((double)elliotHeihgt * 1.3);
        }
        
        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);
    }
    
    /**
     * 1行分のElliotサマリーを描画する。
     *
     * @param elliot 表示対象Elliot
     * @param objY Y座標
     */
    void setElliotTable(Elliot &elliot, int objY) {
        this.summary.drawRow(elliot, objY, this.drawProperties);
    }

protected:
    /** 処理経過およびエラー出力用ロガー。 */
    Logger logger;
    
    /** 描画共通設定。 */
    DrawProperties drawProperties;

    /** Elliot解析全体を保持する参照。 */
    ElliotAll *elliotAll;

    /** Elliottラベルをチャート上下端へ収める場合true。 */
    bool clampVertical;

    /** 波動文字を描かないチャート右端の予約幅。0は制限しない。 */
    int reservedRightWidth;

    /** 最新足が表示範囲内にある場合、波動文字を右側情報欄の手前へ補正する。 */
    bool adjustRightBoundary;

    /** 波動ラベルを表示する設定上の上位時間足数。 */
    int higherTimeFrameDisplayCount;

    /** 現在の描画で使用する上位時間足数。 */
    int layoutHigherTimeFrameDisplayCount;
    
    /**
     * 共通パネル未接続時の見出しを描画する。
     */
    void setLabel() {
        this.summary.drawHeader(this.drawProperties);
    }

    /**
     * 波動とポイント情報を描画する。
     *
     * @param wave 描画対象波
     * @param name 表示名
     * @param fontSize 文字サイズ
     * @param upLevel 上方向オフセット
     * @param downLevel 下方向オフセット
     * @param fromEdgeLane 上下端で使用する表示レーン
     * @param fromContext 同一時間足の描画中だけ共用する画面・フォント情報
     * @param fromTiming 波動描画の計測先
     */
    void setWave(
        Wave &wave,
        string name,
        int fontSize,
        double upLevel,
        double downLevel,
        int fromEdgeLane,
        DrawChartTextContext &fromContext,
        WaveDrawTiming *fromTiming = NULL
    ) {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);
        
        
        bool isDebugOutputEnabled = this.logger.isDebugOutputEnabled();

        if (isDebugOutputEnabled) {
            this.logger.debug(__FUNCTION__, wave.toString());
        }
        
        bool isUpper = false;
        
        if (wave.marketContext.timeFrame > Period()) {
            isUpper = true;
        }
        
        if (isDebugOutputEnabled) {
            this.logger.debug(__FUNCTION__, StringFormat("isUpper = %s", (string)isUpper));
        }
        
        
        CArrayObj *zigZagPointList = &(wave.zigZagPointList);
                        
        int total = zigZagPointList.Total();
        
        if (isDebugOutputEnabled) {
            this.logger.debug(__FUNCTION__, StringFormat("total = %d", total));
        }
        
        bool useViewport = this.reservedRightWidth > 0 && this.waveObjectCache != NULL;
        string objectPrefix = name + "_w" + StringUtil::zeroPadding(wave.index, 2) + "_i";
        for (int i = 1; i < total; i++) {  // ポイント0は対象外
            if (isDebugOutputEnabled) {
                this.logger.debug(__FUNCTION__, StringFormat("i = %d", i));
            }
            
            ZigZagPoint *zigZagPoint = zigZagPointList.At(i);
            
            if (zigZagPoint != NULL) {
                WaveDrawTiming::markLabel(fromTiming, waveLabelLookup);
                ElliotWaveLabelAnchor anchor;
                bool candidate = this.labelViewport.locate(zigZagPoint.barTime, zigZagPoint.rate,
                    this.reservedRightWidth, useViewport, fromContext, anchor);
                WaveDrawTiming::markLabel(fromTiming, waveLabelPoint);
                if (!candidate) {
                    ElliotWaveLabelRenderer::removeUncached(this.waveObjectCache, objectPrefix, i);
                    continue;
                }

                bool showParent = this.labelViewport.canShowParent(this.parentInfoVisible,
                    zigZagPoint.subElliotLabel, anchor, fromContext);
                ElliotWaveLabel label;
                ElliotWaveLabelBuilder::build(wave, zigZagPoint, i, i == total - 1, isUpper, showParent,
                    this.parentDisplayRange, this.drawProperties, upLevel, downLevel, fromTiming, label, this.labelTexts);

                string objectName = objectPrefix + StringUtil::zeroPadding(i, 2);
                
                datetime drawDatetime = zigZagPoint.barTime;
                WaveDrawTiming::markLabel(fromTiming, waveLabelText);
                if (useViewport && this.labelViewport.skipHiddenLeft(drawDatetime, anchor, this.waveObjectCache,
                        objectName, label, drawProperties.elliotFontFace, fontSize, fromContext, fromTiming)) {
                    continue;
                }

                double drawPrice = ElliotWaveLabelPosition::getDrawPrice(drawDatetime, zigZagPoint.rate,
                    label.level, fontSize, fromEdgeLane, fromContext, this.drawProperties,
                    this.clampVertical, this.layoutHigherTimeFrameDisplayCount);

                WaveDrawTiming::markLabel(fromTiming, waveLabelVertical);
                bool fits = DrawChartTextBounds::fitTime(drawDatetime, drawPrice, label.text,
                    drawProperties.elliotFontFace, fontSize, this.reservedRightWidth, true, fromContext,
                    true, this.adjustRightBoundary, fromTiming);
                WaveDrawTiming::markLabel(fromTiming, waveLabelRight);
                if (!fits) {
                    ElliotWaveLabelRenderer::removeUncached(this.waveObjectCache, objectName);
                    continue;
                }

                ElliotWaveLabelRenderer::draw(this.waveObjectCache, objectName, drawProperties.elliotFontFace,
                    fontSize, label, drawDatetime, drawPrice, fromContext.measuredRightWidth);
                WaveDrawTiming::markLabel(fromTiming, waveLabelRegister);
            }
        }
        
        
        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);
    }

private:
    /** 共通パネル未接続時に使用するサマリー表。 */
    DrawElliotSummary summary;

    /** 今回の描画で確認した左右の画面外の基準点。 */
    ElliotWaveLabelViewport labelViewport;

    /** 副次波ラベルに親情報を結合する場合true。 */
    bool parentInfoVisible;

    /** 親情報を結合するWave・ポイントの範囲。 */
    ElliotParentDisplayRange parentDisplayRange;

    /** 描画呼出し中だけ借用する波動要素の差分キャッシュ。 */
    DrawWaveObjectCache *waveObjectCache;

    /** 今回の描画中だけ借用する基準点・上下移動価格。 */
    ElliotLabelPositionCache *labelPositions;

    /** 今回の描画中だけ借用する波動ラベル本文。 */
    ElliotWaveLabelTextCache *labelTexts;

    /** 今回の描画中だけ借用する時間足ごとの照合情報。 */
    ElliotWaveLabelFrameCache *labelFrames;

    /**
     * 座標キャッシュの表示範囲とは別に、時間足ごとの配置と書式の入力を照合する。
     */
    void getFrameLayout(Elliot &fromElliot, const string fromName, const int fromFontSize,
            const double fromUpLevel, const double fromDownLevel, ElliotWaveLabelLayout &fromLayout) {
        fromLayout.name = fromName;
        fromLayout.symbolName = fromElliot.marketContext.symbolName;
        fromLayout.timeFrame = (int)fromElliot.marketContext.timeFrame;
        fromLayout.digits = fromElliot.marketContext.digits;
        fromLayout.point = fromElliot.marketContext.getPoint();

        fromLayout.higherCount = this.layoutHigherTimeFrameDisplayCount;
        fromLayout.rightWidth = this.reservedRightWidth;
        fromLayout.adjustRightBoundary = this.adjustRightBoundary;
        fromLayout.clampVertical = this.clampVertical;
        fromLayout.parentVisible = this.parentInfoVisible;
        fromLayout.parentRange = (int)this.parentDisplayRange;
        fromLayout.upLevel = fromUpLevel;
        fromLayout.downLevel = fromDownLevel;

        fromLayout.fontSize = fromFontSize;
        fromLayout.fontPixelHeight = this.drawProperties.fontPixelHeight;
        fromLayout.pixelDistance = this.drawProperties.elliotPixelDistance;
        fromLayout.upColor = this.drawProperties.elliotUpColor;
        fromLayout.downColor = this.drawProperties.elliotDownColor;
        fromLayout.pendingUpColor = this.drawProperties.elliotMikakuteiUpColor;
        fromLayout.pendingDownColor = this.drawProperties.elliotMikakuteiDownColor;
        fromLayout.baseFontSize = this.drawProperties.elliotFontSize;
        fromLayout.fontFace = this.drawProperties.elliotFontFace;
    }

    /**
     * 現在足で使用する波動ラベルの上位時間足数を取得する。
     *
     * 上位3足が存在しない場合は従来の上位2足レイアウトを維持する。
     *
     * @return 描画レイアウトへ使用する上位時間足数
     */
    int getLayoutHigherTimeFrameDisplayCount() {
        if (this.higherTimeFrameDisplayCount == 3) {
            Elliot *elliotHigher3 = this.elliotAll.getElliot(
                this.elliotAll.marketContext.timeFrame,
                3
            );

            if (elliotHigher3 != NULL) {
                return 3;
            }
        }

        return 2;
    }

};


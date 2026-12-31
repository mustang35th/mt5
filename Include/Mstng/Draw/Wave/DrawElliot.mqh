//+------------------------------------------------------------------+
//|                                                   DrawElliot.mqh |
//|                                  Copyright 2025, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2025, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Draw\Cache\DrawChartTextBounds.mqh>
#include <Mstng\Draw\DrawProperties.mqh>
#include <Mstng\Draw\Summary\DrawElliotSummary.mqh>
#include <Mstng\Draw\Wave\DrawWaveObjectCache.mqh>
#include <Mstng\Draw\Wave\ElliotParentDisplayRange.mqh>
#include <Mstng\Draw\Wave\ElliotWaveFrameLayout.mqh>
#include <Mstng\Draw\Wave\Label\ElliotWaveLabelBuilder.mqh>
#include <Mstng\Draw\Wave\Label\ElliotWaveLabelFrameCache.mqh>
#include <Mstng\Draw\Wave\Label\ElliotWaveLabelPosition.mqh>
#include <Mstng\Draw\Wave\Label\ElliotWaveLabelRenderer.mqh>
#include <Mstng\Draw\Wave\Label\ElliotWaveLabelTextCache.mqh>
#include <Mstng\Draw\Wave\Label\ElliotWaveLabelViewport.mqh>
#include <Mstng\Draw\Wave\WaveDrawTiming.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\Util\UtilAll.mqh>

/**
 * 1つの時間足内で共有する配置と、各波動の描画開始時に確定するポイント共通の設定。
 */
struct ElliotWaveDrawOptions {
    /** 上位足の加算を反映した文字サイズ。 */
    int fontSize;

    /** 高値側の表示間隔。 */
    double upLevel;

    /** 安値側の表示間隔。 */
    double downLevel;

    /** 上下端の表示レーン。 */
    int edgeLane;

    /** 表示範囲による除外を行う場合true。 */
    bool useViewport;

    /** この波動のすべての点で表示・除外のどちらかが確定した場合true。 */
    bool complete;

    /** 現在の波動が上位足ならtrue。 */
    bool isUpper;

    /** 波動内のオブジェクト名に共通する接頭辞。 */
    string objectPrefix;

    /** 未確定記号の対象になり得る最後のポイント番号。 */
    int lastIndex;
};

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
        this.labelsComplete = false;
        this.historyDeadline = 0;
        this.historyDeferred = false;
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
     * 遅延復帰時は最新波動を優先し、重い過去波動の作成を次の描画に回す。
     */
    void limitHistory() {
        this.historyDeadline = GetMicrosecondCount() + 35000;
    }

    /**
     * 過去波動の作成を中断した場合は今回の描画要求を反映しない。
     */
    bool hasDeferredHistory() const { return this.historyDeferred; }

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
        this.labelsComplete = true;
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
            ElliotWaveFrameLayout::resolveHigherCount(this.elliotAll, this.higherTimeFrameDisplayCount);

        this.adjustRightBoundary = true;
        if (this.reservedRightWidth > 0) {
            this.adjustRightBoundary = DrawChartTextBounds::shouldAdjustRightBoundary(
                this.elliotAll.marketContext.symbolName,
                this.elliotAll.marketContext.timeFrame,
                this.labelPositions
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

            ElliotWaveFrameLayout layout;
            layout.configure(higherIndex, this.layoutHigherTimeFrameDisplayCount);

            ulong frameStart = WaveDrawTiming::markLabel(fromTiming, waveLabelLookup);
            this.setElliot(
                elliot,
                "Elliot" + IntegerToString(higherIndex),
                layout.fontSizeIncrease,
                layout.upLevel,
                layout.downLevel,
                layout.edgeLane,
                fromTiming
            );
            WaveDrawTiming::finishFrame(fromTiming, frameStart, higherIndex > 0,
                PeriodSeconds(elliot.marketContext.timeFrame) / 60);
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
        LogUtil::printMethodStart(this.logger, __FUNCTION__);

        int fontSize = this.drawProperties.elliotFontSize + fromFontSize;
        CArrayObj *waveList = &(elliot.waveList);
        int waveTotal = waveList.Total();
        if (this.logger.isDebugOutputEnabled()) {
            this.logger.debug(__FUNCTION__, StringFormat("waveTotal = %d", waveTotal));
        }

        ElliotWaveFrameCapture capture;
        bool trackFrame = this.canTrackFrame(waveTotal);
        if (trackFrame) {
            capture.begin(this.labelFrames, this.labelPositions, this.waveObjectCache, this.labelTexts);
            this.getFrameLayout(elliot, fromName, fontSize, upLevel, downLevel, capture.layout);
        }

        ElliotWaveDrawOptions options;
        options.fontSize = fontSize;
        options.upLevel = upLevel;
        options.downLevel = downLevel;
        options.edgeLane = fromEdgeLane;
        options.useViewport = this.reservedRightWidth > 0 && this.waveObjectCache != NULL;

        DrawChartTextContext drawContext;
        drawContext.labelPositions = this.labelPositions;
        drawContext.labelTimeFrame = elliot.marketContext.timeFrame;
        for (int i = 0; i < waveTotal; i++) {
            if (this.waveObjectCache != NULL) {
                this.waveObjectCache.setHistoryLabels(i > 0);
            }

            if (trackFrame && capture.reuseOrStart(elliot, i, fromEdgeLane)) {
                continue;
            }

            // 再利用できるラベルは期限後も使う。各時間足の最新波動は必ず準備する。
            if (i > 0 && this.historyDeadline > 0 && GetMicrosecondCount() >= this.historyDeadline) {
                this.historyDeferred = true;
                break;
            }

            Wave *wave = waveList.At(i);
            options.complete = true;
            this.setWave(wave, fromName, options, drawContext, fromTiming);
            if (trackFrame) {
                if (!options.complete || this.labelPositions.hasConversionFailure()) {
                    this.labelsComplete = false;
                }

                capture.remember(elliot, options.complete, options.lastIndex);
            }
        }

        // 続く水平線の価格文字・FEを過去Waveとして扱わない。
        if (this.waveObjectCache != NULL) {
            this.waveObjectCache.setHistoryLabels(false);
        }

        if (trackFrame) {
            capture.finish();
        }

        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);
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

    /**
     * 時間足をまたいで再試行が必要なラベルがなかった場合true。
     */
    bool areLabelsComplete() const { return this.labelsComplete; }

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
     * @param fromName 時間足ごとのオブジェクト名の接頭辞
     * @param fromOptions 時間足の配置と、当該波動の全ポイントに渡す設定
     * @param fromContext 同一時間足の描画中だけ共用する画面・フォント情報
     * @param fromTiming 波動描画の計測先
     */
    void setWave(
        Wave &wave,
        const string &fromName,
        ElliotWaveDrawOptions &fromOptions,
        DrawChartTextContext &fromContext,
        WaveDrawTiming *fromTiming = NULL
    ) {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);

        bool isDebugOutputEnabled = this.logger.isDebugOutputEnabled();

        if (isDebugOutputEnabled) {
            this.logger.debug(__FUNCTION__, wave.toString());
        }

        fromOptions.isUpper = wave.marketContext.timeFrame > Period();

        if (isDebugOutputEnabled) {
            this.logger.debug(__FUNCTION__, StringFormat("isUpper = %s", (string)fromOptions.isUpper));
        }

        CArrayObj *zigZagPointList = &(wave.zigZagPointList);

        int total = zigZagPointList.Total();

        if (isDebugOutputEnabled) {
            this.logger.debug(__FUNCTION__, StringFormat("total = %d", total));
        }

        fromOptions.lastIndex = total - 1;
        fromOptions.objectPrefix = fromName + "_w" + StringUtil::zeroPadding(wave.index, 2) + "_i";
        for (int i = 1; i < total; i++) {  // ポイント0は対象外
            if (isDebugOutputEnabled) {
                this.logger.debug(__FUNCTION__, StringFormat("i = %d", i));
            }

            ZigZagPoint *zigZagPoint = zigZagPointList.At(i);
            if (zigZagPoint != NULL) {
                this.drawPoint(wave, zigZagPoint, i, fromOptions, fromContext, fromTiming);
            }
        }

        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);
    }

private:
    /** 描画全体で配置・変換に失敗したラベルがない場合true。 */
    bool labelsComplete;

    /** 過去波動を新規作成する期限。通常描画は0。 */
    ulong historyDeadline;

    /** 最新波動の準備を優先して過去波動を保留した場合true。 */
    bool historyDeferred;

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
     * 1ポイントの表示範囲判定から親波情報の結合、位置補正、描画登録までを行う。
     * 表示対象外のポイントは後続の座標計算を省く。
     */
    void drawPoint(Wave &fromWave, ZigZagPoint *fromPoint, const int fromIndex,
            ElliotWaveDrawOptions &fromOptions, DrawChartTextContext &fromContext,
            WaveDrawTiming *fromTiming) {
        WaveDrawTiming::markLabel(fromTiming, waveLabelLookup);
        ElliotWaveLabelAnchor anchor;
        bool candidate = this.labelViewport.locate(fromPoint.barTime, fromPoint.rate,
            this.reservedRightWidth, fromOptions.useViewport, fromContext, anchor);
        WaveDrawTiming::markLabel(fromTiming, waveLabelPoint);
        if (!candidate) {
            if (this.labelTexts != NULL) {
                this.labelTexts.rememberHidden(fromPoint, fromOptions.isUpper);
            }

            ElliotWaveLabelRenderer::removeUncached(this.waveObjectCache, fromOptions.objectPrefix, fromIndex);
            return;
        }

        bool showParent = this.labelViewport.canShowParent(this.parentInfoVisible,
            fromPoint.subElliotLabel, anchor, fromContext);
        ElliotWaveLabel label;
        ElliotWaveLabelBuilder::build(fromWave, fromPoint, fromIndex,
            fromIndex == fromOptions.lastIndex, fromOptions.isUpper, showParent,
            this.parentDisplayRange, this.drawProperties,
            fromOptions.upLevel, fromOptions.downLevel, fromTiming, label, this.labelTexts);

        string objectName = fromOptions.objectPrefix + StringUtil::zeroPadding(fromIndex, 2);

        datetime drawDatetime = fromPoint.barTime;
        WaveDrawTiming::markLabel(fromTiming, waveLabelText);
        if (fromOptions.useViewport && this.labelViewport.skipHiddenLeft(drawDatetime, fromPoint.rate, anchor,
                this.waveObjectCache,
                objectName, label, this.drawProperties.elliotFontFace, fromOptions.fontSize, fromContext, fromTiming)) {
            return;
        }

        double drawPrice = ElliotWaveLabelPosition::getDrawPrice(drawDatetime, fromPoint.rate,
            label.level, fromOptions.fontSize, fromOptions.edgeLane, fromContext, this.drawProperties,
            this.clampVertical, this.layoutHigherTimeFrameDisplayCount);

        WaveDrawTiming::markLabel(fromTiming, waveLabelVertical);
        bool fits = DrawChartTextBounds::fitTime(drawDatetime, drawPrice, label.text,
            this.drawProperties.elliotFontFace, fromOptions.fontSize, this.reservedRightWidth, true, fromContext,
            true, this.adjustRightBoundary, fromTiming);
        WaveDrawTiming::markLabel(fromTiming, waveLabelRight);
        if (!fits) {
            fromOptions.complete = false;
            ElliotWaveLabelRenderer::removeUncached(this.waveObjectCache, objectName);
            return;
        }

        ElliotWaveLabelRenderer::draw(this.waveObjectCache, objectName, this.drawProperties.elliotFontFace,
            fromOptions.fontSize, label, drawDatetime, drawPrice, fromContext.measuredRightWidth);
        WaveDrawTiming::markLabel(fromTiming, waveLabelRegister);
    }

    /**
     * ラベルの再利用に必要なキャッシュがすべて接続されているか確認する。
     */
    bool canTrackFrame(const int fromWaveTotal) {
        return this.labelFrames != NULL && this.labelTexts != NULL
            && this.waveObjectCache != NULL && this.labelPositions != NULL && fromWaveTotal > 0;
    }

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

};


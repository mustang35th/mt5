//+------------------------------------------------------------------+
//|                                                         Draw.mqh |
//|                                  Copyright 2025, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+
#property copyright "Copyright 2025, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Common\UpdateTimingStats.mqh>
#include <Mstng\Draw\DrawBidAsk.mqh>
#include <Mstng\Draw\DrawElliot.mqh>
#include <Mstng\Draw\DrawFiboExpansion.mqh>
#include <Mstng\Draw\DrawHorizontalLine.mqh>
#include <Mstng\Draw\DrawInfoLabels.mqh>
#include <Mstng\Draw\DrawProperties.mqh>
#include <Mstng\Draw\DrawRoundLines.mqh>
#include <Mstng\Draw\DrawSymbolName.mqh>
#include <Mstng\Draw\DrawUpdateTiming.mqh>
#include <Mstng\Draw\DrawWaveObjectCache.mqh>
#include <Mstng\Draw\DrawZigZag.mqh>
#include <Mstng\Draw\DrawZigZagElliotInfoLayout.mqh>
#include <Mstng\Draw\ElliotDrawOptions.mqh>
#include <Mstng\Draw\ElliotWaveLabelFrameCache.mqh>
#include <Mstng\Draw\ElliotWaveLabelTextCache.mqh>
#include <Mstng\Draw\WaveDrawTiming.mqh>
#include <Mstng\ExpertAdvisor\Common\ExpertAdvisorBuySell.mqh>
#include <Mstng\ExpertAdvisor\ExpertAdvisorEma200.mqh>
#include <Mstng\ExpertAdvisor\ExpertAdvisorOscillator.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>

#include <Mstng\Util\UtilAll.mqh>

/**
 * 描画処理の統括クラス。
 *
 * Elliotの解析結果に基づき、ZigZag、Elliottラベル、補助線、
 * レート情報、背景色などをまとめて描画する。
 * 再描画時はZigZag線・波動文字・水平線・FEを差分更新し、残る一時描画を再作成する。
 * 時計・銘柄名・当日高安の情報ラベルは専用の固定接頭辞で再利用する。
 */
class Draw {
public:
    /**
     * コンストラクタ。
     *
     * 描画処理用Loggerのログレベルを初期化する。
     */
    Draw() {
        this.logger.setLevel(LOG_INFO);
        this.roundLinesDraw = NULL;
        this.infoRightDistance = DrawZigZagElliotInfoLayout::getMinimumRightDistance();
        this.symbolDraw.reset();

        this.infoLabels.configure(this.infoRightDistance, this.drawProperties.elliotFontFace);
        this.diffJpyLabelCleared = false;
        this.timingDraw.reset();
    }
    
    /**
     * デストラクタ。
     */
    ~Draw() {
        this.clearWaveObjects();
        this.clearInfoLabels();
        this.clearRoundLines();
        if (this.roundLinesDraw != NULL) {
            delete this.roundLinesDraw;
            this.roundLinesDraw = NULL;
        }
    }
    
    /**
     * 右側情報欄の余白を設定し、変更時だけ固定座標を再反映する。
     *
     * @param fromRightDistance チャート右端から情報欄までの距離
     */
    void setInfoRightDistance(int fromRightDistance) {
        int rightDistance = fromRightDistance;
        if (rightDistance < DrawZigZagElliotInfoLayout::getMinimumRightDistance()) {
            rightDistance = DrawZigZagElliotInfoLayout::getMinimumRightDistance();
        }

        if (this.infoRightDistance == rightDistance) {
            return;
        }

        this.infoRightDistance = rightDistance;
        this.invalidateBidAskLabels();
        this.infoLabels.configure(this.infoRightDistance, this.drawProperties.elliotFontFace);
    }

    /**
     * レートラベルの作成状態を無効化し、次回描画で存在と固定設定を確認する。
     */
    void invalidateBidAskLabels() {
        this.bidAskDraw.invalidate();
    }

    /**
     * すべての描画を実行する。
     *
     * ZigZag線を保持してその他の既存描画を削除し、描画モジュールを順に更新する。
     *
     * @param fromElliotAll Elliot解析結果
     * @param fromOptions 波動と背景の表示設定
     * @param fromTiming 通常チャートの描画計測先。無効時はNULL
     */
    void drawAll(
        ElliotAll *fromElliotAll,
        const ElliotDrawOptions &fromOptions,
        WaveDrawTiming *fromTiming = NULL
    ) {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);
        
        this.elliotAll = fromElliotAll;
        
        // ZigZag線・波動文字・水平線・FEは固定接頭辞で保持し、残る一時描画だけ削除する。
        ObjectsDeleteAll(0, Constant::PREFIX, 0, -1);
        this.invalidateBidAskLabels();
        WaveDrawTiming::mark(fromTiming, waveDrawCleanup);
        
        this.drawRoundLines();
        WaveDrawTiming::mark(fromTiming, waveDrawRound);

        this.zigZagDraw.draw(this.elliotAll);
        WaveDrawTiming::mark(fromTiming, waveDrawZigZag);

        this.waveObjectCache.begin();
        DrawElliot drawElliot(
            fromOptions.simpleInfo,
            fromOptions.higherTimeFrameCount
        );
        this.drawWaveObjects(
            drawElliot,
            fromOptions,
            fromTiming,
            __FUNCTION__
        );

        this.drawTodayRate();
        WaveDrawTiming::mark(fromTiming, waveDrawToday);

        this.drawTime();
        WaveDrawTiming::mark(fromTiming, waveDrawClock);
        
        this.drawBidAsk(this.elliotAll.marketContext);
        WaveDrawTiming::mark(fromTiming, waveDrawBidAsk);
        
        //this.drawMarketActivityAnalyzer();
        
        if (fromOptions.drawBackground) {
            this.drawBgColor();
        }
        WaveDrawTiming::mark(fromTiming, waveDrawBackground);
        
        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);
    }
    
    /*void drawBidAsk(string symbolName) {
        TodayRate todayRate;
        todayRate.update(symbolName);
        
        color fontColor = clrWhite;
        string objectName = "Ask";
        string text = StringFormat("A:%s", todayRate.askLabel);        
        int fontSize = 20;
        
        DrawUtil::setLabel(objectName, drawProperties.elliotFontFace, fontColor, fontSize, text, drawProperties.objXRight, 130);
        
        objectName = "Bid";
        text = StringFormat("B:%s", todayRate.bidLabel);
        
        DrawUtil::setLabel(objectName, drawProperties.elliotFontFace, fontColor, fontSize, text, drawProperties.objXRight, 160);
        
        objectName = "Spread";
        text = StringFormat("S:%s", todayRate.spreadLabel);
        
        DrawUtil::setLabel(objectName, drawProperties.elliotFontFace, fontColor, fontSize, text, drawProperties.objXRight + 140, 145);
    }*/
    
    /**
     * シンボル名から市場コンテキストを作成し、Bid/Ask/Spreadを描画する。
     *
     * @param symbolName シンボル名
     */
    void drawBidAsk(string symbolName) {
        MarketContext context(symbolName, PERIOD_CURRENT);

        this.drawBidAsk(context);
    }

    /**
     * 市場コンテキストを使用してBid、Askおよびスプレッドを描画する。
     *
     * @param fromMarketContext 描画対象の市場コンテキスト
     */
    void drawBidAsk(MarketContext &fromMarketContext) {
        this.bidAskDraw.draw(fromMarketContext, this.infoRightDistance, this.drawProperties.elliotFontFace);
    }

    /**
     * 分析開始時の気配時刻（JST/サーバー）とJST基準の時差、実行時間を描画する。
     */
    void drawTime() {
        color fontColor = clrWhite;
        string objectName = "Sysdate";
        int fontSize = DrawZigZagElliotInfoLayout::getTimeFontSize();
        
        string text = TimeUtil::formatYyyymmddhhmiss(this.elliotAll.tradeTimeInfo.jstTime) + " JST";
        string tooltip = "分析開始時に取得した最終気配の時刻をJSTへ換算しています。";
                
        this.infoLabels.update(infoJstTitle, "JstTitle", fontColor, fontSize - 1, "分析", 0, 180, tooltip);
        this.infoLabels.update(infoJst, objectName + "JST", fontColor, fontSize, text,
            DrawZigZagElliotInfoLayout::getTimeValueLeftOffset(), 180, tooltip);
        
        int serverOffsetHour = -this.elliotAll.tradeTimeInfo.jstOffsetHour;
        text = TimeUtil::formatYyyymmddhhmiss(this.elliotAll.tradeTimeInfo.serverTime);
        tooltip = StringFormat("同じ分析開始時の最終気配時刻。サーバー時刻 = JST %+d時間", serverOffsetHour);
                
        this.infoLabels.update(infoServerTitle, "ServerTitle", fontColor, fontSize, "SRV", 0, 202, tooltip);
        this.infoLabels.update(infoServer, objectName + "GMT", fontColor, fontSize, text,
            DrawZigZagElliotInfoLayout::getTimeValueLeftOffset(), 202, tooltip);
        this.infoLabels.update(infoServerOffset, "ServerOffset", fontColor, fontSize - 2,
            StringFormat("(%+dh)", serverOffsetHour), DrawZigZagElliotInfoLayout::getWidth(), 204,
            tooltip, ANCHOR_RIGHT_UPPER);
        
        
        this.timingDraw.capture(this.elliotAll.execTime);
        this.timingDraw.draw(this.infoLabels, this.elliotAll.timerSeconds);
    }

    /**
     * 更新診断と成功からの経過を、保持済みの実行時間ラベルへ反映する。
     * 分析結果を参照せず、全体描画やChartRedrawは行わない。
     *
     * @param fromStats 更新間隔・遅延・試行結果の計測値
     * @param fromIntervalSeconds 設定された分析間隔秒
     * @param fromCurrentTick 経過秒の計算に使用する単調増加時刻
     */
    void updateTimingStatus(UpdateTimingStats &fromStats, int fromIntervalSeconds, ulong fromCurrentTick) {
        this.timingDraw.update(this.infoLabels, fromStats, fromIntervalSeconds, fromCurrentTick);
    }

    /**
     * シンボル情報と当日高値・安値を描画する。
     * 当日レートは分析結果を直接参照し、描画用の全体コピーを省く。
     */
    void drawTodayRate() {
        color fontColor = clrWhite;
        string objectName;
        string text;
        int fontSize = 30;
        
        this.symbolDraw.draw(this.infoLabels, this.elliotAll.marketContext.symbolName, this.drawProperties.elliotFontFace);
        this.infoLabels.update(infoTimeFrame, "TodayRateTimeFrame", clrWhite, fontSize,
            this.elliotAll.marketContext.timeFrameLabel,
            DrawZigZagElliotInfoLayout::getWidth(), 0, "", ANCHOR_RIGHT_UPPER);
        
        
        objectName = "High";
        text = this.elliotAll.todayRate.highLabel;
        fontSize = 20;
        
        this.infoLabels.update(infoHighTitle, "HighTitle", clrLightSkyBlue, fontSize, "H:", 0, 46);
        this.infoLabels.update(infoHigh, objectName, clrLightSkyBlue, fontSize, text,
            DrawZigZagElliotInfoLayout::getPriceValueRightOffset(), 46, "", ANCHOR_RIGHT_UPPER);
        
        
        objectName = "Low";
        text = this.elliotAll.todayRate.lowLabel;
        
        this.infoLabels.update(infoLowTitle, "LowTitle", clrLightPink, fontSize, "L:", 0, 76);
        this.infoLabels.update(infoLow, objectName, clrLightPink, fontSize, text,
            DrawZigZagElliotInfoLayout::getPriceValueRightOffset(), 76, "", ANCHOR_RIGHT_UPPER);
        
        
        objectName = "Diff";
        text = this.elliotAll.todayRate.diffLabel;
        
        this.infoLabels.update(infoDiffTitle, "DiffTitle", clrKhaki, fontSize, "D:",
            DrawZigZagElliotInfoLayout::getSecondaryTitleLeftOffset(), 46);
        this.infoLabels.update(infoDiff, objectName, clrKhaki, fontSize, text,
            DrawZigZagElliotInfoLayout::getSecondaryValueLeftOffset(), 46);
        
        if (this.elliotAll.todayRate.diffJpy > 0) {
            this.diffJpyLabelCleared = false;
            objectName = "DiffJpy";
            text = this.elliotAll.todayRate.diffJpyLabel;
            
            this.infoLabels.update(infoDiffJpyTitle, "DiffJpyTitle", fontColor, fontSize - 5, "D Jpy:",
                DrawZigZagElliotInfoLayout::getSecondaryTitleLeftOffset(), 76);
            this.infoLabels.update(infoDiffJpy, objectName, fontColor, fontSize - 5, text,
                DrawZigZagElliotInfoLayout::getJpyValueLeftOffset(), 76);
        } else if (!this.diffJpyLabelCleared) {
            bool valueCleared = this.infoLabels.remove(infoDiffJpy, "DiffJpy");
            bool titleCleared = this.infoLabels.remove(infoDiffJpyTitle, "DiffJpyTitle");

            this.diffJpyLabelCleared = valueCleared && titleCleared;
        }
    }

    /**
     * 時計・銘柄名・当日高安の情報ラベルと反映履歴を初期化する。
     * 再初期化時と終了時に、専用の固定接頭辞のオブジェクトだけを削除する。
     */
    void clearInfoLabels() {
        this.infoLabels.clear();
        this.diffJpyLabelCleared = false;
        this.symbolDraw.reset();
        this.timingDraw.reset();
    }

    /**
     * 保持するラウンドナンバー線と描画インスタンスを解放する。
     * 削除に失敗した場合は、次回に再試行できるようインスタンスを保持する。
     *
     * @return 削除済み、または解放に成功した場合true。
     */
    bool clearRoundLines() {
        if (this.roundLinesDraw != NULL) {
            if (!this.roundLinesDraw.clear()) {
                return false;
            }

            delete this.roundLinesDraw;
            this.roundLinesDraw = NULL;
        }

        return true;
    }

    /**
     * 再初期化・終了時に保持中のZigZag線を解放する。
     */
    void clearZigZagLines() {
        this.zigZagDraw.clear();
    }

    /**
     * 再初期化・終了時に保持中の波動文字・水平線・FEを解放する。
     */
    void clearWaveObjects() {
        this.waveObjectCache.clear();
        this.clearLabelPositions();
    }

    /**
     * 価格履歴の再取得で時刻と画面位置の対応が変わった場合に破棄する。
     */
    void clearLabelPositions() {
        this.labelPositions.clear();
        this.labelTexts.clear();
        this.labelFrames.clear();
        this.zigZagDraw.invalidateHistory();
    }

    /**
     * 手動編集した波動要素を次回の描画対象として記録する。
     */
    void invalidateWaveObject(const string fromName) {
        this.waveObjectCache.invalidate(fromName);
    }

private:
    /** 処理経過およびエラー出力用ロガー。 */
    Logger logger;
    
    /** 表示設定。 */
    DrawProperties drawProperties;

    /** 同じ価格区間のラウンドナンバー線を保持する描画インスタンス。 */
    DrawRoundLines *roundLinesDraw;

    /** ZigZag線の反映値を描画間で保持する。 */
    DrawZigZag zigZagDraw;

    /** 波動文字・水平線・FEを描画順に保持する。 */
    DrawWaveObjectCache waveObjectCache;

    /** 表示条件と分析点が変わらない波動ラベルの座標。 */
    ElliotLabelPositionCache labelPositions;

    /** 波動ラベルの書式化済み本文。 */
    ElliotWaveLabelTextCache labelTexts;

    /** 時間足ごとの波動ラベル要求の照合情報。 */
    ElliotWaveLabelFrameCache labelFrames;

    /** 描画対象のElliot全体データ。 */
    ElliotAll *elliotAll;

    /** 前回実行時間と更新診断の表示状態。 */
    DrawUpdateTiming timingDraw;

    /** レートラベルの差分描画と表示状態。 */
    DrawBidAsk bidAskDraw;

    /** 右上情報欄の差分描画。 */
    DrawInfoLabels infoLabels;

    /** チャート右端から共通情報欄までの余白。 */
    int infoRightDistance;

    /** 非表示の円換算値幅ラベルが存在しない、または削除要求が成功した場合true。 */
    bool diffJpyLabelCleared;

    /** 銘柄名の色分けと表示位置。 */
    DrawSymbolName symbolDraw;

    /**
     * 対象時間足ではラウンドラインを再利用し、対象外では既存の線を消去する。
     */
    void drawRoundLines() {
        ENUM_TIMEFRAMES timeFrame = this.elliotAll.marketContext.timeFrame;
        if (timeFrame > PERIOD_H1 && timeFrame != PERIOD_H4 && timeFrame != PERIOD_D1
                && timeFrame != PERIOD_W1 && timeFrame != PERIOD_MN1) {
            this.clearRoundLines();
            return;
        }

        if (this.roundLinesDraw == NULL) {
            this.roundLinesDraw = new DrawRoundLines(this.elliotAll.marketContext);
        } else {
            this.roundLinesDraw.setMarketContext(this.elliotAll.marketContext);
        }

        if (this.roundLinesDraw != NULL) {
            this.roundLinesDraw.draw();
        }
    }

    /**
     * 今回の表示範囲を基に波動ラベルの位置・時間足・本文のキャッシュを順に準備する。
     * 右側の情報欄とラベルの間には従来どおり12ピクセルの余白を確保する。
     */
    void prepareWaveLabels(DrawElliot &fromDrawElliot, WaveDrawTiming *fromTiming) {
        this.labelPositions.begin(fromTiming);
        fromDrawElliot.setLabelPositions(GetPointer(this.labelPositions));
        this.labelFrames.begin(this.labelPositions.getFrameView());
        fromDrawElliot.setLabelFrames(GetPointer(this.labelFrames));
        this.labelTexts.begin();
        fromDrawElliot.setLabelTexts(GetPointer(this.labelTexts));

        fromDrawElliot.setReservedRightWidth(
            DrawZigZagElliotInfoLayout::getXDistance(this.infoRightDistance) + 12
        );
    }

    /**
     * 波動ラベル・水平線・FEを同じキャッシュに登録し、まとめて反映する。
     * 反映に失敗した場合は次回の描画でラベルも再構築する。
     */
    void drawWaveObjects(
        DrawElliot &fromDrawElliot,
        const ElliotDrawOptions &fromOptions,
        WaveDrawTiming *fromTiming,
        const string fromMethod
    ) {
        this.prepareWaveLabels(fromDrawElliot, fromTiming);

        fromDrawElliot.draw(
            this.elliotAll,
            fromOptions.infoVisible,
            fromOptions.clampVertical,
            GetPointer(this.waveObjectCache),
            fromOptions.parentInfoVisible,
            fromOptions.parentDisplayRange,
            fromTiming
        );
        WaveDrawTiming::mark(fromTiming, waveDrawElliot);

        DrawHorizontalLine drawHorizontalLine;
        drawHorizontalLine.draw(this.elliotAll, GetPointer(this.waveObjectCache));
        WaveDrawTiming::mark(fromTiming, waveDrawHorizontal);

        DrawFiboExpansion drawFiboExpansion;
        drawFiboExpansion.draw(this.elliotAll, GetPointer(this.waveObjectCache));
        WaveDrawTiming::mark(fromTiming, waveDrawFe);

        if (!this.waveObjectCache.apply()) {
            this.labelFrames.clear();
            this.logger.error(fromMethod, "wave object drawing failed; retry on next draw");
        }

        WaveDrawTiming::mark(fromTiming, waveDrawApply);
    }

    /*void drawBgColor() {
        color bgColor = clrBlack;
    
        color upColor = clrMidnightBlue;    
        color downColor = clrMaroon;
        
        Elliot *elliotM15 = this.elliotAll.getElliot(PERIOD_M15);
        
        if (elliotM15 != NULL
                && this.elliotAll.elliotCurrent != NULL
                && this.elliotAll.elliotCurrent.marketContext.timeFrame <= PERIOD_M15) {
            bool isBuy = elliotM15.isBuy;
        
            ExpertAdvisorBuySell *expertAdvisorBuySell = new ExpertAdvisorBuySell(
                this.elliotAll.marketContext.symbolName,
                this.elliotAll.elliotCurrent.marketContext.timeFrame
            );
            
            expertAdvisorBuySell.setRank(this.elliotAll);
            
            if (expertAdvisorBuySell.rank != EXPERT_ADVISOR_ENTRY_RANK_NON) {
                if (isBuy) {
                    bgColor = upColor;
                } else {
                    bgColor = downColor;
                }
            }
            
            delete expertAdvisorBuySell;
        }
        
        DrawUtil::setBgColor(bgColor);
    }*/
    
    /**
     * 市場状況に応じた背景色を設定する。
     *
     * 上位足とEMA200条件が揃った場合に背景色を売買方向へ合わせる。
     * 通常版M1・M5の画面ではElliotEntryBackgroundが判定結果を反映するため呼び出さない。
     * 条件を満たさない場合は黒背景を設定する。
     */
    void drawBgColor() {
        color bgColor = clrBlack;
    
        color upColor = clrMidnightBlue;    
        color downColor = clrMaroon;
        
        /*ExpertAdvisorOscillator *expertAdvisorOscillator = new ExpertAdvisorOscillator(this.elliotAll.marketContext.symbolName, this.elliotAll.marketContext.timeFrame);
        
        if (expertAdvisorOscillator.isStochasticMainOrder(this.elliotAll)) {
            if (this.elliotAll.elliotCurrent.isBuy) {
                bgColor = upColor;
            } else {
                bgColor = downColor;
            }
        }*/
        
        if (this.elliotAll.marketContext.timeFrame >= PERIOD_H1) {
            DrawUtil::setBgColor(bgColor);

            return;
        }
        

        if (this.elliotAll.elliotCurrent == NULL) {
            DrawUtil::setBgColor(bgColor);

            return;
        }

        bool isBuy = this.elliotAll.elliotCurrent.isBuy;
        ExpertAdvisorEma200 expertAdvisorEma200(isBuy);

        Elliot *elliotHigher2 = this.elliotAll.getElliot(this.elliotAll.marketContext.timeFrame, 2);
        Elliot *elliotHigher1 = this.elliotAll.getElliot(this.elliotAll.marketContext.timeFrame, 1);
        Elliot *elliotCurrent = this.elliotAll.elliotCurrent;

        if (this.elliotAll.isBuySell(PERIOD_D1)
                && expertAdvisorEma200.isEma200BuySell(elliotHigher2)
                && expertAdvisorEma200.isEma200BuySell(elliotHigher1)
                && expertAdvisorEma200.isEma200BuySell(elliotCurrent)
        ) {
            if (isBuy) {
                bgColor = upColor;
            } else {
                bgColor = downColor;
            }
        }
        
        DrawUtil::setBgColor(bgColor);
    }

    /*void drawMarketActivityAnalyzer() {
        color fontColor = this.elliotAll.marketActivityAnalyzer.getLevelColor();
        string objectName = "MarketActivityAnalyzerLabel";
        string text = StringFormat("%s", this.elliotAll.marketActivityAnalyzer.getLevelLabel());
        int fontSize = 30;
        
        DrawUtil::setLabel(objectName, drawProperties.elliotFontFace, fontColor, fontSize, text, drawProperties.objXRight, 300);
    }*/
};



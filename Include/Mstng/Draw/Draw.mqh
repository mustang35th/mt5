//+------------------------------------------------------------------+
//|                                                         Draw.mqh |
//|                                  Copyright 2025, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2025, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Common\UpdateTimingStats.mqh>
#include <Mstng\Draw\Cache\DrawChartActivity.mqh>
#include <Mstng\Draw\Cache\DrawObjectCheckSchedule.mqh>
#include <Mstng\Draw\Chart\DrawHorizontalLine.mqh>
#include <Mstng\Draw\Chart\DrawRoundLines.mqh>
#include <Mstng\Draw\Chart\DrawTodayRangeLines.mqh>
#include <Mstng\Draw\DrawProperties.mqh>
#include <Mstng\Draw\Info\BidAskDrawTiming.mqh>
#include <Mstng\Draw\Info\DrawBidAsk.mqh>
#include <Mstng\Draw\Info\DrawChartInfo.mqh>
#include <Mstng\Draw\Info\DrawZigZagElliotInfoLayout.mqh>
#include <Mstng\Draw\Wave\DrawElliot.mqh>
#include <Mstng\Draw\Wave\DrawFiboExpansion.mqh>
#include <Mstng\Draw\Wave\DrawWaveObjectCache.mqh>
#include <Mstng\Draw\Wave\ElliotDrawOptions.mqh>
#include <Mstng\Draw\Wave\Label\ElliotWaveLabelCaches.mqh>
#include <Mstng\Draw\Wave\WaveDrawInputCache.mqh>
#include <Mstng\Draw\Wave\WaveDrawRecoveryState.mqh>
#include <Mstng\Draw\Wave\WaveDrawResetPolicy.mqh>
#include <Mstng\Draw\Wave\WaveDrawReuseState.mqh>
#include <Mstng\Draw\Wave\WaveDrawTiming.mqh>
#include <Mstng\Draw\Wave\ZigZag\DrawZigZag.mqh>
#include <Mstng\Draw\Wave\ZigZag\DrawZigZagLineCache.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\ExpertAdvisor\Common\ExpertAdvisorBuySell.mqh>
#include <Mstng\ExpertAdvisor\ExpertAdvisorEma200.mqh>
#include <Mstng\ExpertAdvisor\ExpertAdvisorOscillator.mqh>

#include <Mstng\Util\UtilAll.mqh>

/**
 * 描画処理の統括クラス。
 *
 * Elliotの解析結果に基づき、ZigZag、Elliottラベル、補助線、
 * レート情報、背景色などをまとめて描画する。
 * 再描画時はZigZag線・波動文字・水平線・FEを差分更新し、共通パネル未接続時の表だけを再作成する。
 * 時計・銘柄名・当日高安・気配の情報ラベルは専用の固定接頭辞で再利用する。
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
        this.temporaryCleanupPending = true;
        this.recovery.reset();
        this.roundLinesDraw = NULL;
        this.infoRightDistance = DrawZigZagElliotInfoLayout::getMinimumRightDistance();
        this.chartInfo.configure(this.infoRightDistance, this.drawProperties.elliotFontFace);
    }
    
    /**
     * デストラクタ。
     */
    ~Draw() {
        this.clearWaveObjects();
        this.clearInfoLabels();
        this.clearBidAskLabels();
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
     * @param fromWidthChanged 右余白が同じでも表示幅が変わった場合true
     */
    void setInfoRightDistance(int fromRightDistance, const bool fromWidthChanged = false) {
        int rightDistance = fromRightDistance;
        if (rightDistance < DrawZigZagElliotInfoLayout::getMinimumRightDistance()) {
            rightDistance = DrawZigZagElliotInfoLayout::getMinimumRightDistance();
        }

        if (!fromWidthChanged && this.infoRightDistance == rightDistance) {
            return;
        }

        this.infoRightDistance = rightDistance;
        this.waveReuse.invalidate();
        if (fromWidthChanged) {
            this.labelCaches.clear();
        }

        this.invalidateBidAskLabels();
        this.chartInfo.configure(this.infoRightDistance, this.drawProperties.elliotFontFace);
    }

    /**
     * レートラベルの作成状態を無効化し、次回描画で存在と固定設定を確認する。
     */
    void invalidateBidAskLabels() {
        this.bidAskDraw.invalidate();
    }

    /**
     * 終了時に固定接頭辞の気配ラベルを削除する。
     */
    void clearBidAskLabels() {
        this.bidAskDraw.clear();
    }

    /**
     * すべての描画を実行する。
     *
     * 固定接頭辞の描画を保持し、一時描画の削除が必要な場合だけ整理してから更新する。
     *
     * @param fromElliotAll Elliot解析結果
     * @param fromOptions 波動と背景の表示設定
     * @param fromTiming 通常チャートの描画計測先。無効時はNULL
     * @param fromSource チャート操作、通常分析、分析再利用、照合済みの復元のいずれか
     * @param fromWaves 判定時の比較用波動。時刻や価格には最新分析を使用する。
     * @param fromStatus 通貨名の横に表示する補正状態。
     */
    void drawAll(
        ElliotAll *fromElliotAll,
        const ElliotDrawOptions &fromOptions,
        WaveDrawTiming *fromTiming = NULL,
        const WaveDrawSource fromSource = waveSourceChart,
        ElliotAll *fromWaves = NULL,
        const string fromStatus = ""
    ) {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);
        
        this.elliotAll = fromElliotAll;
        
        bool retryPending = this.temporaryCleanupPending || this.recovery.isPending();
        this.recovery.prepare(this.temporaryCleanupPending);
        this.prepareTemporaryObjects(fromOptions.infoVisible);
        WaveDrawTiming::mark(fromTiming, waveDrawCleanup);
        
        if (!this.recovery.isPending()) {
            this.drawRoundLines();
        }
        WaveDrawTiming::mark(fromTiming, waveDrawRound);

        if (fromWaves != NULL) {
            this.elliotAll = fromWaves;
        }

        WaveDrawSource source = fromSource;
        if (fromSource == waveSourceAnalysis && !retryPending && !fromOptions.infoVisible && fromStatus == ""
                && DrawWorkload::isActive() && DrawChartActivity::behind() && !this.logger.isDebugOutputEnabled()) {
            ulong started = GetMicrosecondCount();
            if (this.waveInputs.matchesAndCapture(this.elliotAll, fromOptions.higherTimeFrameCount)) {
                source = waveSourceReuse;
                DrawWorkload::recordCheck(waveInputSame);
            } else {
                DrawWorkload::recordCheck(waveInputChanged);
            }

            DrawWorkload::recordStatus(waveInputUs, waveInputMaxUs, GetMicrosecondCount() - started);
        } else {
            this.waveInputs.invalidate();
        }

        this.renderWaves(fromOptions, source, retryPending, fromTiming, __FUNCTION__);
        this.elliotAll = fromElliotAll;
        this.chartInfo.drawCorrection(fromStatus);
        WaveDrawTiming::mark(fromTiming, waveDrawApply);

        if (!this.recovery.isPending()) {
            this.drawTodayRate();
        }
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
     * @param fromTiming 通常チャートの単独描画の計測先
     */
    void drawBidAsk(MarketContext &fromMarketContext, BidAskDrawTiming *fromTiming = NULL,
            const bool fromTimerCheck = false) {
        this.bidAskDraw.draw(fromMarketContext, this.infoRightDistance, this.drawProperties.elliotFontFace,
            fromTiming, fromTimerCheck);
    }

    /**
     * 気配ラベルの定期確認をタイマー側で実行するか設定する。
     */
    void setBidAskTimerChecks(const bool fromEnabled) {
        this.bidAskDraw.setTimerChecks(fromEnabled);
    }

    /**
     * タイマー側で気配ラベルを確認する時刻に達した場合true。
     */
    bool isBidAskCheckDue() {
        return this.bidAskDraw.isTimerCheckDue();
    }

    /**
     * 分析開始時の気配時刻（JST/サーバー）とJST基準の時差、実行時間を描画する。
     */
    void drawTime() {
        this.chartInfo.drawTime(this.elliotAll.tradeTimeInfo,
            this.elliotAll.execTime, this.elliotAll.timerSeconds);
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
        this.chartInfo.updateTimingStatus(fromStats, fromIntervalSeconds, fromCurrentTick);
    }

    /**
     * シンボル情報と当日高値・安値を描画する。
     * 当日レートは分析結果を直接参照し、描画用の全体コピーを省く。
     */
    void drawTodayRate() {
        ulong started = GetMicrosecondCount();
        this.chartInfo.drawTodayRate(this.elliotAll.marketContext, this.elliotAll.todayRate);
        DrawWorkload::recordStatus(todayInfoUs, todayInfoMaxUs, GetMicrosecondCount() - started);

        this.todayLines.draw(this.elliotAll.marketContext, this.elliotAll.todayRate,
            this.elliotAll.tradeTimeInfo.serverTime);
    }

    /**
     * 時計・銘柄名・当日高安の情報ラベルと反映履歴を初期化する。
     * 再初期化時と終了時に、専用の固定接頭辞のオブジェクトだけを削除する。
     */
    void clearInfoLabels() {
        this.chartInfo.clear();
        this.todayLines.reset();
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
        this.waveReuse.invalidate();
        this.zigZagDraw.clear();
    }

    /**
     * 再初期化・終了時に保持中の波動文字・水平線・FEを解放する。
     */
    void clearWaveObjects() {
        this.recovery.reset();
        this.temporaryCleanupPending = true;
        this.waveObjectCache.clear();
        this.clearLabelPositions();
    }

    /**
     * この描画が所有するZigZag線と波動要素だけを再構築する。
     * 手描き・パネル・アラート・分析結果には触れない。
     */
    void resetWaveDrawing(const bool fromAutomatic = false) {
        if (fromAutomatic) {
            DrawWorkload::recordCheck(waveFailureReset);
        } else {
            DrawWorkload::recordCheck(waveManualReset);
        }

        this.waveReset.clearFailures();
        this.waveInputs.invalidate();
        this.waveReuse.invalidate();
        this.labelCaches.clear();
        this.zigZagDraw.clear(true);
        this.waveObjectCache.clear(true);
    }

    /**
     * 価格履歴の再取得で時刻と画面位置の対応が変わった場合に破棄する。
     */
    void clearLabelPositions() {
        this.waveReuse.invalidate();
        this.labelCaches.clear();
        this.zigZagDraw.invalidateHistory();
    }

    /**
     * 削除イベントを受け取った節目線・波動・ZigZag線を次の描画時に優先照合する。
     */
    void noticeWaveDeletion(const string fromObjectName) {
        if (this.roundLinesDraw != NULL && StringFind(fromObjectName, Constant::PREFIX_FIXED + "ZigZagElliotRound") == 0) {
            this.roundLinesDraw.noticeDeletion(fromObjectName);
        } else if (StringFind(fromObjectName, Constant::PREFIX_FIXED + "ZigZagElliotInfo") == 0) {
            this.chartInfo.noticeDeletion(fromObjectName);
        } else if (StringFind(fromObjectName, Constant::PREFIX_FIXED + "ZigZagElliotBidAsk-") == 0) {
            this.bidAskDraw.noticeDeletion(fromObjectName);
        } else if (StringFind(fromObjectName, DrawWaveObjectCache::getPrefix()) == 0) {
            DrawObjectCheckSchedule::noticeDeletion(fromObjectName, true);
        } else if (StringFind(fromObjectName, DrawZigZagLineCache::getPrefix()) == 0) {
            DrawObjectCheckSchedule::noticeDeletion(fromObjectName, false);
        }
    }

    /**
     * 手動編集した波動要素を次回の描画対象として記録する。
     */
    void invalidateWaveObject(const string fromName) {
        this.waveReuse.invalidate();
        this.waveObjectCache.invalidate(fromName);
    }

    /**
     * 遅延からの復帰を伴う分析だけで補助描画の分散を許可する。
     */
    void setRecoveryDrawing(const bool fromDelayed) {
        this.recovery.setDelayed(fromDelayed);
    }

    /**
     * 前面復帰の計測用に、ラベルとZigZagの端点を含む描画の完了を確認する。
     */
    bool isWaveDrawComplete() const {
        return this.waveReuse.isComplete() && this.zigZagDraw.isDrawComplete();
    }

    /**
     * 待機中に消失確認、次に補助表示を更新する。照合結果は直後の描画だけに渡す。
     * @param toSource 欠落確認済みの場合は部分復元、履歴待ちの場合は通常のチャート描画
     */
    bool resumeDrawing(ElliotAll *fromElliotAll, WaveDrawSource &toSource) {
        toSource = waveSourceChart;
        if (fromElliotAll == NULL || !fromElliotAll.isAnalysisSucceeded) {
            return false;
        }

        if (!this.recovery.isPending()) {
            if (!DrawObjectCheckSchedule::hasPendingDeletion() || !this.needsWaveRepair(true)) {
                return false;
            }

            toSource = waveSourceRepair;

            return true;
        }

        ulong started = GetMicrosecondCount();
        if (this.recovery.hasDeferredHistory()) {
            return true;
        }

        if (this.recovery.takeWaveCheck()) {
            bool repair = this.needsWaveRepair();
            if (repair) {
                toSource = waveSourceRepair;
                this.waveReuse.invalidate();
            }

            DrawWorkload::recordStatus(statusWaveUs, statusWaveMaxUs, GetMicrosecondCount() - started);

            return repair;
        }

        this.recovery.complete();
        this.elliotAll = fromElliotAll;
        this.drawRoundLines();
        DrawWorkload::recordStatus(statusRoundUs, statusRoundMaxUs, GetMicrosecondCount() - started);

        started = GetMicrosecondCount();
        this.drawTodayRate();
        DrawWorkload::recordStatus(statusTodayUs, statusTodayMaxUs, GetMicrosecondCount() - started);

        return false;
    }

    /**
     * 描画経路を受け取らない呼出元向けに、再描画の要否を返す。
     */
    bool resumeDrawing(ElliotAll *fromElliotAll) {
        WaveDrawSource source;

        return this.resumeDrawing(fromElliotAll, source);
    }

private:
    /** タイマー遅延からの復帰時に保留した描画の進行状態。 */
    WaveDrawRecoveryState recovery;

    /** 処理経過およびエラー出力用ロガー。 */
    Logger logger;
    
    /** 表示設定。 */
    DrawProperties drawProperties;

    /** 同じ価格区間のラウンドナンバー線を保持する描画インスタンス。 */
    DrawRoundLines *roundLinesDraw;

    /** ZigZag線の反映値を描画間で保持する。 */
    DrawZigZag zigZagDraw;

    /** 初回・一時表の描画後・削除失敗後に一括削除が必要な場合true。 */
    bool temporaryCleanupPending;

    /** 前回の波動描画の反映状態と表示条件。 */
    WaveDrawReuseState waveReuse;

    /** 通常分析の波動入力を前回描画と比較する。 */
    WaveDrawInputCache waveInputs;

    /** 波動書込の連続失敗と自動復旧の待機期限。 */
    WaveDrawResetPolicy waveReset;

    /** ラベルだけを再配置するとき、前回の反映値から水平線・FEの先頭を求める波動文字数。 */
    int waveLabelCount;

    /** 波動文字・水平線・FEを描画順に保持する。 */
    DrawWaveObjectCache waveObjectCache;

    /** 波動ラベルの描画開始と破棄を管理する。 */
    ElliotWaveLabelCaches labelCaches;

    /** 描画対象のElliot全体データ。 */
    ElliotAll *elliotAll;

    /** レートラベルの差分描画と表示状態。 */
    DrawBidAsk bidAskDraw;

    /** 銘柄・当日レート・時計の固定情報欄。 */
    DrawChartInfo chartInfo;

    /** 右上の当日高安と同じ分析結果で更新する水平線。 */
    DrawTodayRangeLines todayLines;

    /** チャート右端から共通情報欄までの余白。 */
    int infoRightDistance;

    /**
     * 旧版の残存物と共通パネル未接続時の表を整理する。
     * 通常の差分描画では固定接頭辞の要素だけを使うため、毎回の一括削除を省く。
     *
     * @param fromTableVisible 今回の波動描画で一時表を作成する場合true
     */
    void prepareTemporaryObjects(const bool fromTableVisible) {
        if (!this.temporaryCleanupPending && !fromTableVisible) {
            return;
        }

        int deleted = ObjectsDeleteAll(0, Constant::PREFIX, 0, -1);
        this.temporaryCleanupPending = deleted < 0 || fromTableVisible;
    }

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
     * 波動の描画理由を記録し、必要な回だけZigZag線と波動を順に反映する。
     * 消失確認の予算は両方で共有し、照合済みの要素は同じ回に再確認しない。
     */
    void renderWaves(const ElliotDrawOptions &fromOptions, const WaveDrawSource fromSource,
            const bool fromRetryPending, WaveDrawTiming *fromTiming, const string fromMethod) {
        // 一過性の失敗は通常の差分再試行に任せ、失敗が続いた場合だけ次の描画で再構築する。
        if (this.waveReset.takeAutomatic()) {
            this.resetWaveDrawing(true);
        }

        ENUM_DRAW_CHECK_DETAIL reason = this.resolveWaveRender(fromOptions, fromSource, fromRetryPending);
        DrawWorkload::recordCheck(reason);
        if (reason == waveRenderSkipped || reason == waveLabelWait) {
            return;
        }

        // 再利用できなかった直接の理由は一つ、描画後の未完了箇所はすべて記録する。
        if (reason == waveRenderRetry) {
            if (fromOptions.infoVisible) {
                DrawWorkload::recordCheck(waveRetryTable);
            } else if (fromRetryPending || this.recovery.isPending()) {
                DrawWorkload::recordCheck(waveRetryPending);
            } else {
                DrawWorkload::recordCheck(waveRetryIncomplete);
            }
        }

        WaveObjectCheckMode check = waveCheckNormal;
        if (reason == waveRenderRepair || reason == waveRenderZigZag || reason == waveRenderLabels) {
            check = waveCheckDone;
        } else if (this.recovery.hasWaveCheck()) {
            check = waveCheckDeferred;
        }

        if (check != waveCheckDone) {
            DrawObjectCheckSchedule::beginPair();
        }

        bool labelsOnly = reason == waveRenderLabels;
        // ラベルと端点が同時に未確定なら両方を更新し、反映済みの水平線とFEは再利用する。
        if (!labelsOnly || !this.zigZagDraw.isDrawComplete()) {
            this.zigZagDraw.draw(this.elliotAll, check != waveCheckNormal);
        }

        WaveDrawTiming::mark(fromTiming, waveDrawZigZag);
        WaveDrawCompletion completion;
        bool writeFailed = false;
        completion.objectsApplied = true;
        completion.labelsPending = false;
        if (reason != waveRenderZigZag) {
            this.waveObjectCache.begin();
            DrawElliot drawElliot(fromOptions.simpleInfo, fromOptions.higherTimeFrameCount);
            completion.objectsApplied = this.drawWaveObjects(drawElliot, fromOptions, fromTiming, fromMethod, check,
                labelsOnly, completion.labelsPending, writeFailed);
        }

        if (check != waveCheckDone) {
            DrawObjectCheckSchedule::endPair();
        }

        completion.linesApplied = this.zigZagDraw.hasAppliedLines();
        completion.linesComplete = this.zigZagDraw.isDrawComplete();
        if (!completion.linesComplete) {
            DrawWorkload::recordCheck(waveIncompleteZigZag);
            if (completion.linesApplied) {
                DrawWorkload::recordCheck(waveEndpointPending);
            }
        }

        this.waveReset.recordResult(completion.linesApplied && !writeFailed);
        this.waveReuse.finishRender(fromOptions, reason, completion, this.temporaryCleanupPending, this.recovery);
    }

    /**
     * 省略候補だけを通常と同じ予算で照合し、欠落があれば今回の描画で復旧する。
     */
    ENUM_DRAW_CHECK_DETAIL resolveWaveRender(const ElliotDrawOptions &fromOptions, const WaveDrawSource fromSource,
            const bool fromRetryPending) {
        ENUM_DRAW_CHECK_DETAIL reason = this.waveReuse.evaluate(fromSource, fromOptions,
            fromRetryPending || this.recovery.isPending(), this.waveObjectCache, this.labelCaches);
        // 購読確認の有効期限内で、未処理の通知がない背面だけ照合を省く。
        if (reason == waveRenderSkipped && DrawChartActivity::behind()
                && this.zigZagDraw.isDrawComplete() && DrawObjectCheckSchedule::canSkipBackgroundAudit()) {
            DrawWorkload::recordCheck(backgroundReuseSkip);

            return reason;
        }

        if (reason != waveRenderSkipped && reason != waveRenderLabels) {
            return reason;
        }

        if (this.needsWaveRepair(true)) {
            return waveRenderRepair;
        }

        if (reason == waveRenderLabels && !this.labelCaches.waitForRange()) {
            return waveRenderLabels;
        }

        if (!this.zigZagDraw.isDrawComplete()) {
            return waveRenderZigZag;
        }

        if (reason == waveRenderLabels) {
            return waveLabelWait;
        }

        return reason;
    }

    /**
     * 片方が欠けていても両方のキャッシュを順に確認する。
     */
    bool needsWaveRepair(const bool fromIdle = false) {
        DrawSyncScope syncScope(syncWave);

        DrawObjectCheckSchedule::beginPair(fromIdle);
        bool repairLines = this.zigZagDraw.needsRepair();
        DrawObjectCheckSchedule::beginWaves();
        bool repairWaves = this.waveObjectCache.needsRepair();

        DrawObjectCheckSchedule::endPair();

        return repairLines || repairWaves;
    }

    /**
     * 波動ラベルのキャッシュと右側の余白を設定する。
     * 右側の情報欄とラベルの間には従来どおり12ピクセルの余白を確保する。
     */
    void prepareWaveLabels(DrawElliot &fromDrawElliot, WaveDrawTiming *fromTiming) {
        this.labelCaches.prepare(fromDrawElliot, fromTiming);
        fromDrawElliot.setReservedRightWidth(
            DrawZigZagElliotInfoLayout::getXDistance(this.infoRightDistance) + 12
        );
    }

    /**
     * 波動ラベル・水平線・FEを同じキャッシュに登録し、まとめて反映する。
     * 反映に失敗した場合は次回の描画でラベルも再構築する。
     * @param fromLabelsOnly 照合済みの線を再利用し、波動文字だけを再配置する場合true。
     * @param toLabelsPending 波動文字の再配置が必要な場合true。
     * @param toWriteFailed 履歴待ちを除き、描画要求の反映に失敗した場合true。
     * @return オブジェクトの反映と水平線の端点検索が成功した場合true。
     */
    bool drawWaveObjects(
        DrawElliot &fromDrawElliot,
        const ElliotDrawOptions &fromOptions,
        WaveDrawTiming *fromTiming,
        const string fromMethod,
        const WaveObjectCheckMode fromCheck,
        const bool fromLabelsOnly,
        bool &toLabelsPending,
        bool &toWriteFailed
    ) {
        toWriteFailed = false;
        DrawSyncScope syncScope(syncWave);
        if (fromCheck == waveCheckDeferred && !fromOptions.infoVisible) {
            fromDrawElliot.limitHistory();
        }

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

        if (fromDrawElliot.hasDeferredHistory()) {
            // 部分的な要求を適用すると、未作成分の既存ラベル・水平線が削除される。
            this.labelCaches.invalidateFrames();
            this.recovery.deferHistory();
            DrawWorkload::recordCheck(waveHistoryDeferred);
            toLabelsPending = true;

            return false;
        }

        int labelCount = this.waveObjectCache.requestCount();
        bool reusedLines = fromLabelsOnly && this.waveObjectCache.reuseLines(this.waveLabelCount);
        bool horizontalComplete = true;
        if (!reusedLines) {
            DrawHorizontalLine drawHorizontalLine;
            drawHorizontalLine.draw(this.elliotAll, GetPointer(this.waveObjectCache));
            horizontalComplete = drawHorizontalLine.hasResolvedEndpoints();
        }

        WaveDrawTiming::mark(fromTiming, waveDrawHorizontal);
        if (!reusedLines) {
            DrawFiboExpansion drawFiboExpansion;
            drawFiboExpansion.draw(this.elliotAll, GetPointer(this.waveObjectCache));
        }

        WaveDrawTiming::mark(fromTiming, waveDrawFe);

        if (fromCheck != waveCheckDone) {
            DrawObjectCheckSchedule::beginWaves();
        }

        bool applied = this.waveObjectCache.apply(fromCheck);
        if (!applied) {
            toWriteFailed = true;
            DrawWorkload::recordCheck(waveIncompleteObjects);
            this.labelCaches.invalidateFrames();
            this.logger.error(fromMethod, "wave object drawing failed; retry on next draw");
        }

        this.waveLabelCount = labelCount;
        toLabelsPending = !fromDrawElliot.areLabelsComplete();
        if (toLabelsPending) {
            DrawWorkload::recordCheck(waveIncompleteLabels);
        }
        if (!horizontalComplete) {
            DrawWorkload::recordCheck(waveIncompleteHorizontal);
        }

        return applied && horizontalComplete;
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



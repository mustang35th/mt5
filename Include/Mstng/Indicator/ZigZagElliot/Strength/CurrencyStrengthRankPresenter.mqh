//+------------------------------------------------------------------+
//|                                CurrencyStrengthRankPresenter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_CURRENCY_STRENGTH_RANK_PRESENTER_MQH
#define MSTNG_INDICATOR_CURRENCY_STRENGTH_RANK_PRESENTER_MQH

#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Draw\Cache\DrawLayerOrder.mqh>
#include <Mstng\Draw\Chart\DrawChartRedrawBatch.mqh>
#include <Mstng\Draw\Info\DrawZigZagElliotInfoLayout.mqh>
#include <Mstng\Draw\Strength\DrawCurrencyStrengthPairRank.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthPairInfo.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthRankDisplayState.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Strength\CurrencyStrengthExecutionInfo.mqh>

/**
 * 順位パネルの描画と前回表示値を管理する。順位の照会は行わない。
 */
class CurrencyStrengthRankPresenter {
public:
    /**
     * パネル未生成の状態で開始する。
     */
    CurrencyStrengthRankPresenter() {
        this.pairRankDraw = NULL;
        this.displayState.reset();
    }

    /**
     * 呼び出し元で未解放の描画を回収する。
     */
    ~CurrencyStrengthRankPresenter() {
        if (this.pairRankDraw != NULL) {
            this.release();
        }
    }

    /**
     * 順位パネルを作成する。
     */
    void createView(MarketContext &fromMarketContext, const CurrencyStrengthPairInfo &fromPair,
            const bool fromVisible, const int fromPanelXDistance, const CurrencyStrengthVoteWeightMode fromVoteWeightMode) {
        if (this.pairRankDraw != NULL) {
            this.release();
        }

        if (!fromVisible) {
            return;
        }

        this.logger.setLevel(LOG_INFO);
        this.logger.setMarketContext(fromMarketContext);
        this.pair = fromPair;

        int panelXDistance = MathMax(fromPanelXDistance, DrawZigZagElliotInfoLayout::getMinimumRightDistance());
        this.pairRankDraw = new DrawCurrencyStrengthPairRank(
            0,
            panelXDistance,
            fromVoteWeightMode,
            fromMarketContext.timeFrame
        );

        if (this.pairRankDraw == NULL) {
            this.logger.error(
                __FUNCTION__,
                "currency strength rank draw allocation failed"
            );

            return;
        }

        if (!this.pairRankDraw.drawUnavailable(
            this.pair.baseCurrency,
            this.pair.quoteCurrency
        )) {
            this.displayState.invalidate();
        }
    }

    /**
     * 順位パネルの部品が欠落した場合だけ、次回の表示更新を必須とする。
     */
    void noticeRankDeletion(const string fromObjectName) {
        if (this.pairRankDraw != NULL && this.pairRankDraw.noticeRankDeletion(fromObjectName)) {
            this.displayState.invalidate();
        }
    }

    /**
     * 順位パネルの表示が有効な場合だけ取得結果に応じて描画する。
     */
    void updateRankDisplay(const ENUM_CURRENCY_STRENGTH_EXECUTION_STATUS fromStatus,
            CurrencyStrengthExecutionInfo &fromInfo) {
        if (this.pairRankDraw == NULL) {
            return;
        }

        ulong started = DrawWorkload::startStrengthPart();
        if (fromStatus == CURRENCY_STRENGTH_EXECUTION_STATUS_ERROR) {
            this.updateError();
        } else if (fromStatus != CURRENCY_STRENGTH_EXECUTION_STATUS_FOUND) {
            this.updateUnavailable(fromStatus);
        } else {
            this.updateFound(fromInfo);
        }

        DrawWorkload::recordStrengthPart(workloadStrengthPanel, started);
    }

    /**
     * 順位パネルの再描画要求をまとめる処理を開始する。
     */
    void beginRedrawBatch() {
        if (this.pairRankDraw != NULL) {
            this.pairRankDraw.beginRedrawBatch();
        }
    }

    /**
     * 保留した再描画要求をまとめ、最外側の終了時に一度だけ反映する。
     *
     * @param fromForceRedraw パネル以外の変更でも再描画する場合true。
     */
    void endRedrawBatch(bool fromForceRedraw = false) {
        if (this.pairRankDraw != NULL) {
            this.pairRankDraw.endRedrawBatch(fromForceRedraw);
        } else if (fromForceRedraw) {
            DrawChartRedrawBatch::request(0);
        }
    }

    /**
     * チャートサイズに合わせて順位パネルを再配置する。
     */
    void reposition() {
        if (this.pairRankDraw != NULL) {
            this.pairRankDraw.reposition();
        }
    }

    /**
     * 他の表示用の予約領域を、作成済み順位パネルへ渡す。
     *
     * @param fromLeft チャート左端からの予約領域左辺
     * @param fromTop チャート上端からの予約領域上辺
     * @param fromRight チャート左端からの予約領域右辺
     * @param fromBottom チャート上端からの予約領域下辺
     */
    void setReservedArea(int fromLeft, int fromTop, int fromRight, int fromBottom) {
        if (this.pairRankDraw != NULL) {
            this.pairRankDraw.setReservedArea(fromLeft, fromTop, fromRight, fromBottom);
        }
    }

    /**
     * 通常描画後に順位パネルを最前面へ再生成する。
     */
    void redrawOnTop() {
        if (this.pairRankDraw == NULL) {
            return;
        }

        if (!this.pairRankDraw.redrawOnTop()) {
            this.displayState.invalidate();
            DrawLayerOrder::invalidate(frontRetry);
            this.logger.error(
                __FUNCTION__,
                "currency strength rank foreground redraw failed"
            );
        }
    }

    /**
     * パネルと残存オブジェクトを削除し、表示状態を初期化する。
     */
    void release() {
        if (this.pairRankDraw != NULL) {
            this.pairRankDraw.clear();
            delete this.pairRankDraw;
            this.pairRankDraw = NULL;
        }

        ObjectsDeleteAll(
            0,
            Constant::PREFIX_FIXED + "CurrencyStrengthPairRank",
            0,
            -1
        );

        this.displayState.reset();
    }

private:
    /** 表示用ロガー。 */
    Logger logger;

    /** 未取得時に表示する通貨。 */
    CurrencyStrengthPairInfo pair;

    /** 順位パネル描画。非表示または生成失敗時はNULL。 */
    DrawCurrencyStrengthPairRank *pairRankDraw;

    /** 前回描画した順位と状態。 */
    CurrencyStrengthRankDisplayState displayState;

    /**
     * エラー状態の表示を更新する。
     */
    void updateError() {
        if (!this.displayState.isErrorDisplayed()
                && !this.pairRankDraw.drawError()) {
            this.displayState.invalidate();
            this.logger.error(
                __FUNCTION__,
                "currency strength error status draw failed"
            );

            return;
        }

        this.displayState.markError();
    }

    /**
     * データ未取得状態の表示を更新する。
     *
     * @param fromExecutionStatus 実行状態
     */
    void updateUnavailable(
        ENUM_CURRENCY_STRENGTH_EXECUTION_STATUS fromExecutionStatus
    ) {
        if (this.displayState.isUnavailableDisplayed(fromExecutionStatus)) {
            return;
        }

        if (!this.pairRankDraw.drawUnavailable(
                this.pair.baseCurrency,
                this.pair.quoteCurrency)) {
            this.displayState.invalidate();
            this.logger.error(
                __FUNCTION__,
                "currency strength unavailable rank draw failed"
            );

            return;
        }

        this.displayState.reset(fromExecutionStatus);
    }

    /**
     * 取得済み順位の変更を検知して表示を更新する。
     */
    void updateFound(CurrencyStrengthExecutionInfo &fromInfo) {
        if (this.displayState.hasChanged(fromInfo)
                && !this.pairRankDraw.draw(fromInfo)) {
            this.displayState.invalidate();
            this.logger.error(
                __FUNCTION__,
                "currency strength rank draw failed"
            );

            return;
        }

        this.displayState.accept(fromInfo);
    }
};

#endif // MSTNG_INDICATOR_CURRENCY_STRENGTH_RANK_PRESENTER_MQH

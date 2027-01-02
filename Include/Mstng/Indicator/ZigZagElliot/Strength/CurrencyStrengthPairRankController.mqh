//+------------------------------------------------------------------+
//|                           CurrencyStrengthPairRankController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_ZIGZAG_CURRENCY_STRENGTH_CONTROLLER_MQH
#define MSTNG_ZIGZAG_CURRENCY_STRENGTH_CONTROLLER_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthGapDirectionUpdater.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthGapRequirements.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthRankPresenter.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthRankProviders.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthReadSettings.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\ZigZagElliotEntryRanks.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Strength\CurrencyStrengthExecutionInfo.mqh>
#include <Mstng\Strength\CurrencyStrengthPairInfo.mqh>

/**
 * 通貨強弱の順位と増減方向を取得し、分析用の結果を保持して表示へ渡す。
 */
class CurrencyStrengthPairRankController {
public:
    /**
     * 保持オブジェクトとキャッシュを初期化する。
     */
    CurrencyStrengthPairRankController() {
        this.resetState();
    }

    /**
     * 保持リソースを解放する。
     */
    ~CurrencyStrengthPairRankController() {
        this.destroy();
    }

    /**
     * 市場コンテキストと設定を使用して初期化する。
     *
     * @param fromMarketContext 市場コンテキスト
     * @param fromConfig インジケータ設定
     */
    void initialize(
        MarketContext &fromMarketContext,
        ZigZagElliotConfig &fromConfig
    ) {
        this.destroy();

        this.marketContext = fromMarketContext;
        this.longMediumOnly = fromConfig.h1D1ToH1EntryPolicyEnabled
            && ZigZagElliotEntryRanks::longMediumOnly(fromMarketContext.timeFrame);
        this.gapRequirements.initialize(fromConfig, this.marketContext.timeFrame);

        CurrencyStrengthReadSettings settings;
        settings.initialize(fromConfig);
        CurrencyStrengthPairInfo pair;
        pair.load(this.marketContext.symbolName);

        this.presenter.createView(this.marketContext, pair, fromConfig.currencyStrengthRankVisible,
            fromConfig.currencyStrengthRankPanelXDistance, settings.voteWeightMode);

        Logger logger(this.marketContext, LOG_INFO);
        this.providers.createProvider(fromConfig.currencyStrengthEnabled, settings, pair,
            this.gapRequirements, logger);
    }

    /**
     * 現在時刻の通貨強弱情報を取得し、表示を更新する。
     */
    void update() {
        if (this.providers.getExecutionInfoProvider() == NULL) {
            this.executionInfo.reset();
            this.updateGapDirection();

            return;
        }

        ENUM_CURRENCY_STRENGTH_EXECUTION_STATUS status = this.loadExecutionInfo();
        this.updateGapDirection();
        this.presenter.updateRankDisplay(status, this.executionInfo);
    }

    /**
     * チャート上の削除通知を順位パネルへ渡す。
     */
    void noticeRankDeletion(const string fromObjectName) {
        this.presenter.noticeRankDeletion(fromObjectName);
    }

    /**
     * 初期化時に決めた条件を分析側の待機判定へ渡す。
     */
    CurrencyStrengthGapRequirements getGapRequirements() const {
        return this.gapRequirements;
    }

    /**
     * 最新の通貨強弱実行情報を取得する。
     *
     * @return 通貨強弱実行情報
     */
    CurrencyStrengthExecutionInfo getExecutionInfo() {
        return this.executionInfo;
    }

    /**
     * 最新の取得結果が対象M5と一致するか確認する。進捗表示のための順位配列の複製を避ける。
     * 通常版H1は長中期、M1は中短期、それ以外は両期間を確認する。
     */
    bool hasExactEntryRanks() const {
        return ZigZagElliotEntryRanks::hasExact(this.executionInfo, this.marketContext.timeFrame, this.longMediumOnly);
    }

    /**
     * 順位パネルの再描画要求をまとめる処理を開始する。
     */
    void beginRedrawBatch() {
        this.presenter.beginRedrawBatch();
    }

    /**
     * 保留した再描画要求をまとめ、最外側の終了時に一度だけ反映する。
     *
     * @param fromForceRedraw パネル以外の変更でも再描画する場合true。
     */
    void endRedrawBatch(bool fromForceRedraw = false) {
        this.presenter.endRedrawBatch(fromForceRedraw);
    }

    /**
     * チャートサイズに合わせて順位パネルを再配置する。
     */
    void reposition() {
        this.presenter.reposition();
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
        this.presenter.setReservedArea(fromLeft, fromTop, fromRight, fromBottom);
    }

    /**
     * 通常描画後に順位パネルを最前面へ再生成する。
     */
    void redrawOnTop() {
        this.presenter.redrawOnTop();
    }

    /**
     * Provider、表示オブジェクトおよびキャッシュを解放する。
     */
    void destroy() {
        this.providers.release();

        this.presenter.release();
        this.resetState();
    }

private:
    /** 市場コンテキスト。 */
    MarketContext marketContext;

    /** 通常版H1の長中期順位だけを必須にする場合true。 */
    bool longMediumOnly;

    /** 順位パネルの表示制御。 */
    CurrencyStrengthRankPresenter presenter;

    /** 現在順位と増減方向の取得先。 */
    CurrencyStrengthRankProviders providers;

    /** 履歴取得とエントリー待機の期間設定。 */
    CurrencyStrengthGapRequirements gapRequirements;

    /** 最新の通貨強弱実行情報。 */
    CurrencyStrengthExecutionInfo executionInfo;

    /**
     * 現在時刻が未取得の場合は表示足の開始時刻で順位を照会する。
     */
    datetime resolveExecutionTime() {
        datetime executionTime = TimeCurrent();
        if (executionTime <= 0) {
            executionTime = iTime(this.marketContext.symbolName, this.marketContext.timeFrame, 0);
        }

        return executionTime;
    }

    /**
     * パネルの表示状態に関係なく、分析・アラートで使う順位を取得する。
     */
    ENUM_CURRENCY_STRENGTH_EXECUTION_STATUS loadExecutionInfo() {
        datetime executionTime = this.resolveExecutionTime();

        return this.providers.getExecutionInfoProvider().load(this.marketContext, executionTime,
            this.executionInfo, ZigZagElliotEntryRanks::mediumShortOnly(this.marketContext.timeFrame), this.longMediumOnly,
            ZigZagElliotEntryRanks::retryIncomplete(this.marketContext.timeFrame));
    }

    /**
     * 順位取得先が未準備の場合も、同じ設定で増減方向の待機状態を反映する。
     */
    void updateGapDirection() {
        CurrencyStrengthGapDirectionUpdater::apply(this.executionInfo, this.gapRequirements,
            this.providers.getGapDirectionProvider());
    }

    /**
     * 全状態を初期値へ戻す。
     */
    void resetState() {
        this.longMediumOnly = false;
        this.gapRequirements.reset();
        this.executionInfo.reset();
    }
};

#endif // MSTNG_ZIGZAG_CURRENCY_STRENGTH_CONTROLLER_MQH

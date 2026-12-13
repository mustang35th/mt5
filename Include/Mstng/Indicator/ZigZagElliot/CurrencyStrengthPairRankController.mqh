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
#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Database\Service\CurrencyStrengthExecutionInfoProvider.mqh>
#include <Mstng\Draw\DrawChartRedrawBatch.mqh>
#include <Mstng\Draw\DrawCurrencyStrengthPairRank.mqh>
#include <Mstng\Draw\DrawZigZagElliotInfoLayout.mqh>
#include <Mstng\Indicator\ZigZagElliot\CurrencyStrengthRankDisplayState.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Strength\CurrencyStrengthExecutionInfo.mqh>
#include <Mstng\Strength\CurrencyStrengthRankGapDirectionProvider.mqh>
#include <Mstng\Strength\CurrencyStrengthRankQueryMode.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 通貨強弱情報の取得、変更検知および順位パネル表示を管理するクラス。
 */
class CurrencyStrengthPairRankController {
public:
    /**
     * 保持オブジェクトとキャッシュを初期化する。
     */
    CurrencyStrengthPairRankController() {
        this.pairRankDraw = NULL;
        this.executionInfoProvider = NULL;
        this.gapDirectionProvider = NULL;
        this.gapDirectionEnabled = false;
        this.mediumShortGapDirectionEnabled = false;
        this.gapMailEnabled = false;
        this.enabled = false;
        this.rankVisible = false;
        this.panelXDistance = 48;
        this.refreshSeconds = 15;
        this.databaseProfile =
            CURRENCY_STRENGTH_RANK_DATABASE_PROFILE_LIVE_THEN_TESTER;
        this.voteWeightMode = CURRENCY_STRENGTH_VOTE_WEIGHT_WEIGHTED;
        this.databaseFileName = "";
        this.databaseSplitByYear = true;
        this.databaseUseCommonFolder = true;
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
        this.logger.setLevel(LOG_INFO);
        this.logger.setMarketContext(this.marketContext);
        this.enabled = fromConfig.currencyStrengthEnabled;
        this.gapDirectionEnabled = fromConfig.isLongMediumGapDirectionEnabled(this.marketContext.timeFrame);
        this.mediumShortGapDirectionEnabled = fromConfig.isMediumShortGapDirectionEnabled(this.marketContext.timeFrame);
        this.gapMailEnabled = this.enabled && fromConfig.currencyStrengthGapMailEnabled;
        this.rankVisible = fromConfig.currencyStrengthRankVisible;
        this.panelXDistance =
            fromConfig.currencyStrengthRankPanelXDistance;
        this.refreshSeconds = fromConfig.currencyStrengthRefreshSeconds;
        this.databaseProfile =
            fromConfig.currencyStrengthDatabaseProfile;
        this.voteWeightMode = fromConfig.currencyStrengthVoteWeightMode;
        this.databaseFileName =
            fromConfig.currencyStrengthDatabaseFileName;
        this.databaseSplitByYear =
            fromConfig.currencyStrengthDatabaseSplitByYear;
        this.databaseUseCommonFolder =
            fromConfig.currencyStrengthDatabaseUseCommonFolder;
        this.baseCurrency = SymbolInfoString(
            this.marketContext.symbolName,
            SYMBOL_CURRENCY_BASE
        );
        this.quoteCurrency = SymbolInfoString(
            this.marketContext.symbolName,
            SYMBOL_CURRENCY_PROFIT
        );

        this.createView();
        this.createProvider();
    }

    /**
     * 現在時刻の通貨強弱情報を取得し、表示を更新する。
     */
    void update() {
        if (!this.enabled || this.executionInfoProvider == NULL) {
            this.executionInfo.reset();
            this.updateGapDirection();

            return;
        }

        datetime executionTime = TimeCurrent();

        if (executionTime <= 0) {
            executionTime = iTime(
                this.marketContext.symbolName,
                this.marketContext.timeFrame,
                0
            );
        }

        ENUM_CURRENCY_STRENGTH_EXECUTION_STATUS executionStatus =
            this.executionInfoProvider.load(
                this.marketContext,
                executionTime,
                this.executionInfo,
                this.marketContext.timeFrame == PERIOD_M1
            );

        this.updateGapDirection();
        if (!this.rankVisible || this.pairRankDraw == NULL) {
            return;
        }

        if (executionStatus == CURRENCY_STRENGTH_EXECUTION_STATUS_ERROR) {
            this.updateError();

            return;
        }

        if (executionStatus != CURRENCY_STRENGTH_EXECUTION_STATUS_FOUND) {
            this.updateUnavailable(executionStatus);

            return;
        }

        this.updateFound();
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
        if (!this.rankVisible || this.pairRankDraw == NULL) {
            return;
        }

        if (!this.pairRankDraw.redrawOnTop()) {
            this.logger.error(
                __FUNCTION__,
                "currency strength rank foreground redraw failed"
            );
        }
    }

    /**
     * Provider、表示オブジェクトおよびキャッシュを解放する。
     */
    void destroy() {
        if (this.gapDirectionProvider != NULL) {
            delete this.gapDirectionProvider;
            this.gapDirectionProvider = NULL;
        }

        if (this.executionInfoProvider != NULL) {
            this.executionInfoProvider.close();
            delete this.executionInfoProvider;
            this.executionInfoProvider = NULL;
        }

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

        this.mediumShortGapDirectionEnabled = false;
        this.resetState();
    }

private:
    /** 市場コンテキスト。 */
    MarketContext marketContext;

    /** ロガー。 */
    Logger logger;

    /** 順位パネル描画。 */
    DrawCurrencyStrengthPairRank *pairRankDraw;

    /** 通貨強弱実行情報Provider。 */
    CurrencyStrengthExecutionInfoProvider *executionInfoProvider;

    /** 増減フィルタまたはメール表示が有効な場合だけ作成する履歴取得先。 */
    CurrencyStrengthRankGapDirectionProvider *gapDirectionProvider;

    /** 通貨強弱の既存条件へ長中期の増減方向を追加する場合true。 */
    bool gapDirectionEnabled;

    /** 通貨強弱の既存条件へ中短期の増減方向を追加する場合true。 */
    bool mediumShortGapDirectionEnabled;

    /** 長中期・中短期の増減情報をメール本文へ表示する場合true。 */
    bool gapMailEnabled;

    /** 最新の通貨強弱実行情報。 */
    CurrencyStrengthExecutionInfo executionInfo;

    /** 通貨強弱を利用する場合true。 */
    bool enabled;

    /** 順位パネルを表示する場合true。 */
    bool rankVisible;

    /** 順位パネルの右端からの距離。 */
    int panelXDistance;

    /** DB再取得間隔秒。 */
    int refreshSeconds;

    /** DB参照プロファイル。 */
    CurrencyStrengthRankDatabaseProfile databaseProfile;

    /** 投票ウェイト方式。 */
    CurrencyStrengthVoteWeightMode voteWeightMode;

    /** DBファイル名。 */
    string databaseFileName;

    /** DBを年単位で分割する場合true。 */
    bool databaseSplitByYear;

    /** DBで共通フォルダを使用する場合true。 */
    bool databaseUseCommonFolder;

    /** 基軸通貨。 */
    string baseCurrency;

    /** 決済通貨。 */
    string quoteCurrency;

    /** 順位パネルの前回表示状態。 */
    CurrencyStrengthRankDisplayState displayState;

    /**
     * 順位パネルを作成する。
     */
    void createView() {
        if (!this.rankVisible) {
            return;
        }

        int minimumPanelXDistance = DrawZigZagElliotInfoLayout::getMinimumRightDistance();

        if (this.panelXDistance < minimumPanelXDistance) {
            this.panelXDistance = minimumPanelXDistance;
        }

        this.pairRankDraw = new DrawCurrencyStrengthPairRank(
            0,
            this.panelXDistance,
            this.voteWeightMode,
            this.marketContext.timeFrame
        );

        if (this.pairRankDraw == NULL) {
            this.logger.error(
                __FUNCTION__,
                "currency strength rank draw allocation failed"
            );

            return;
        }

        this.pairRankDraw.drawUnavailable(
            this.baseCurrency,
            this.quoteCurrency
        );
    }

    /**
     * 通貨強弱実行情報Providerを作成する。
     */
    void createProvider() {
        if (!this.enabled) {
            return;
        }

        if (this.databaseFileName == ""
                || this.baseCurrency == ""
                || this.quoteCurrency == "") {
            this.logger.error(
                __FUNCTION__,
                StringFormat(
                    "currency strength rank setting is invalid. file=%s base=%s quote=%s",
                    this.databaseFileName,
                    this.baseCurrency,
                    this.quoteCurrency
                )
            );

            return;
        }

        this.executionInfoProvider =
            new CurrencyStrengthExecutionInfoProvider(
                this.databaseFileName,
                this.databaseSplitByYear,
                this.databaseUseCommonFolder,
                this.databaseProfile,
                CURRENCY_STRENGTH_RANK_QUERY_MODE_LATEST_AT_OR_BEFORE,
                this.refreshSeconds,
                this.voteWeightMode
            );

        if (this.executionInfoProvider == NULL) {
            this.logger.error(
                __FUNCTION__,
                "currency strength execution info provider allocation failed"
            );
        }

        if (this.needsGapDirection()) {
            this.gapDirectionProvider = new CurrencyStrengthRankGapDirectionProvider(
                this.databaseFileName, this.databaseSplitByYear, this.databaseUseCommonFolder,
                this.databaseProfile, this.voteWeightMode, Util::isStrategyTester(),
                this.baseCurrency, this.quoteCurrency, this.refreshSeconds);
            if (this.gapDirectionProvider == NULL) {
                this.logger.error(__FUNCTION__, "currency strength gap direction provider allocation failed");
            }
        }
    }

    /**
     * 増減フィルタまたはメール用に履歴の取得が必要か判定する。
     */
    bool needsGapDirection() const {
        return this.gapDirectionEnabled || this.needsMediumShortGapDirection();
    }

    /**
     * 長中期に加えて中短期の増減情報も取得するか判定する。
     */
    bool needsMediumShortGapDirection() const {
        return this.mediumShortGapDirectionEnabled || this.gapMailEnabled;
    }

    /**
     * 取得先が未準備でも必要な期間は対象M5時刻で待機させる。
     */
    void prepareGapDirection(CurrencyStrengthRankGapDirectionInfo &fromResult, const bool fromRequired) const {
        fromResult.reset();
        if (fromRequired) {
            fromResult.enabled = true;
            fromResult.waiting = true;
            fromResult.targetM5BarTime = this.executionInfo.targetM5BarTime;
        }
    }

    /**
     * 現在の分析順位を変更せず、必要な場合だけ過去M5から増減方向を付加する。
     */
    void updateGapDirection() {
        this.executionInfo.longMediumGapDirectionFilterEnabled = this.gapDirectionEnabled;
        this.executionInfo.mediumShortGapDirectionFilterEnabled = this.mediumShortGapDirectionEnabled;
        this.executionInfo.gapDirectionMailEnabled = this.gapMailEnabled;

        if (!this.needsGapDirection()) {
            return;
        }

        bool isMediumShortRequired = this.needsMediumShortGapDirection();
        CurrencyStrengthRankGapDirectionInfo result;
        CurrencyStrengthRankGapDirectionInfo mediumShortResult;
        this.prepareGapDirection(result, true);
        this.prepareGapDirection(mediumShortResult, isMediumShortRequired);

        if (this.gapDirectionProvider != NULL) {
            if (isMediumShortRequired) {
                this.gapDirectionProvider.load(this.executionInfo, result, mediumShortResult);
            } else {
                this.gapDirectionProvider.load(this.executionInfo, result);
            }
        }

        this.executionInfo.longMediumGapDirection = result;
        this.executionInfo.mediumShortGapDirection = mediumShortResult;
    }

    /**
     * エラー状態の表示を更新する。
     */
    void updateError() {
        if (!this.displayState.isErrorDisplayed()
                && !this.pairRankDraw.drawError()) {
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
                this.baseCurrency,
                this.quoteCurrency)) {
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
    void updateFound() {
        if (this.displayState.hasChanged(this.executionInfo)
                && !this.pairRankDraw.draw(this.executionInfo)) {
            this.logger.error(
                __FUNCTION__,
                "currency strength rank draw failed"
            );

            return;
        }

        this.displayState.accept(this.executionInfo);
    }

    /**
     * 全状態を初期値へ戻す。
     */
    void resetState() {
        this.baseCurrency = "";
        this.quoteCurrency = "";
        this.executionInfo.reset();
        this.displayState.reset();
    }
};

#endif // MSTNG_ZIGZAG_CURRENCY_STRENGTH_CONTROLLER_MQH

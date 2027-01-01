//+------------------------------------------------------------------+
//|                               CurrencyStrengthPairRankLabels.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_PAIR_RANK_LABELS_MQH
#define MSTNG_CURRENCY_STRENGTH_PAIR_RANK_LABELS_MQH

#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Constant\ConstantCurrency.mqh>
#include <Mstng\Draw\Strength\DrawCurrencyStrengthRankReloadButton.mqh>
#include <Mstng\Draw\Strength\Label\DrawCurrencyStrengthLatestRankLabels.mqh>
#include <Mstng\Draw\Strength\Label\DrawCurrencyStrengthRankPeriodLabel.mqh>
#include <Mstng\Draw\Strength\Label\DrawCurrencyStrengthRankSignalLabel.mqh>
#include <Mstng\Draw\Strength\Label\DrawCurrencyStrengthRankSourceLabel.mqh>
#include <Mstng\Indicator\CurrencyStrengthRankHistory\CurrencyStrengthPairRankBuffers.mqh>
#include <Mstng\Indicator\CurrencyStrengthRankHistory\CurrencyStrengthPairRankContext.mqh>
#include <Mstng\Indicator\CurrencyStrengthRankHistory\CurrencyStrengthPairRankHistoryProvider.mqh>
#include <Mstng\Strength\CurrencyStrengthCalculationProfile.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 通貨ペアの最新順位、期間、取得元と再読込ボタンを管理する。
 */
class CurrencyStrengthPairRankLabels {
public:
    /** 表示期間全体を再読込する通常チャート専用ボタン。 */
    DrawCurrencyStrengthRankReloadButton *rankReloadButtonDraw;

    /** 再読込ボタンの生成・設定が完了した場合true。 */
    bool rankReloadButtonReady;

    /** 再読込ボタンの説明と前回操作の結果。 */
    string rankReloadTooltip;

    /** 前回の手動再読込結果を示すボタン文字色。 */
    color rankReloadColor;

    /** 期間ラベル準備済みの場合true。 */
    bool rankPeriodLabelReady;

    /** ラベルの初期整理が完了した場合true。 */
    bool rankLabelObjectsPrepared;

    /** 最新順位ラベルが参照するチャート足の開始時刻。 */
    datetime latestRankBarTime;

    /** 最新順位ラベルに表示する基軸通貨順位。 */
    int latestBaseRank;

    /** 最新順位ラベルに表示する決済通貨順位。 */
    int latestQuoteRank;

    /** 最新順位ラベルが参照する履歴の取得元。 */
    string latestRankSourceMode;

    /** 最新順位ラベルの再配置または描画再試行が必要な場合true。 */
    bool latestRankLabelsDirty;

    /** 座標変換に成功した最新順位ラベルの画面条件。未確認・変換失敗時は空。 */
    string latestRankPositionKey;

    /** 同じ画面条件で再利用する基軸通貨ラベルの配置時刻。 */
    datetime cachedBaseLabelTime;

    /** 同じ画面条件で再利用する決済通貨ラベルの配置時刻。 */
    datetime cachedQuoteLabelTime;

    /**
     * 初回取得前と初期化失敗時の状態を設定する。
     */
    CurrencyStrengthPairRankLabels() {
        this.latestRankLabelsDraw = NULL;
        this.rankPeriodLabelDraw = NULL;
        this.rankSignalLabelDraw = NULL;
        this.rankSourceLabelDraw = NULL;
        this.rankReloadButtonDraw = NULL;
        this.rankReloadButtonReady = false;
        this.rankReloadTooltip = "";
        this.rankReloadColor = clrSilver;
        this.rankPeriodLabelReady = false;
        this.rankLabelObjectsPrepared = false;
        this.latestRankBarTime = 0;
        this.latestBaseRank = 0;
        this.latestQuoteRank = 0;
        this.latestRankSourceMode = "";
        this.latestRankLabelsDirty = false;
        this.latestRankPositionKey = "";
        this.cachedBaseLabelTime = 0;
        this.cachedQuoteLabelTime = 0;
    }

    /**
     * コントローラーが所有するインスタンスを参照する。
     */
    void bind(
        CurrencyStrengthPairRankContext *fromContext,
        CurrencyStrengthPairRankHistoryProvider *fromProvider,
        CurrencyStrengthPairRankBuffers *fromBuffers
    ) {
        this.context = fromContext;
        this.provider = fromProvider;
        this.buffers = fromBuffers;
    }

    /**
     * 最新順位、期間、方向、取得元のラベルを準備する。
     */
    bool createLabels(const string fromSuffix, const bool fromTester) {
        this.rankPeriodLabelDraw = new DrawCurrencyStrengthRankPeriodLabel(
            ChartID(),
            fromSuffix,
            GetPointer(context.chartRedrawRequest)
        );

        if (this.rankPeriodLabelDraw == NULL) {
            return false;
        }

        this.latestRankLabelsDraw = new DrawCurrencyStrengthLatestRankLabels(
            ChartID(),
            fromSuffix,
            GetPointer(context.chartRedrawRequest)
        );

        if (this.latestRankLabelsDraw == NULL) {
            return false;
        }

        this.rankSignalLabelDraw = new DrawCurrencyStrengthRankSignalLabel(
            ChartID(),
            fromSuffix,
            GetPointer(context.chartRedrawRequest)
        );

        if (this.rankSignalLabelDraw == NULL) {
            return false;
        }

        this.rankSourceLabelDraw = new DrawCurrencyStrengthRankSourceLabel(
            ChartID(),
            fromSuffix,
            GetPointer(context.chartRedrawRequest)
        );

        if (this.rankSourceLabelDraw == NULL) {
            return false;
        }

        if (!fromTester) {
            this.rankReloadButtonDraw = new DrawCurrencyStrengthRankReloadButton(
                ChartID(), fromSuffix, GetPointer(context.chartRedrawRequest)
            );
            if (this.rankReloadButtonDraw == NULL) {
                return false;
            }
        }

        return true;
    }

    /**
     * 作成途中の失敗時も、生成済みのラベルだけを解放する。
     */
    void releaseLabels() {
        if (this.rankSourceLabelDraw != NULL) {
            delete this.rankSourceLabelDraw;
            this.rankSourceLabelDraw = NULL;
        }

        if (this.rankSignalLabelDraw != NULL) {
            delete this.rankSignalLabelDraw;
            this.rankSignalLabelDraw = NULL;
        }

        if (this.latestRankLabelsDraw != NULL) {
            delete this.latestRankLabelsDraw;
            this.latestRankLabelsDraw = NULL;
        }

        if (this.rankPeriodLabelDraw != NULL) {
            delete this.rankPeriodLabelDraw;
            this.rankPeriodLabelDraw = NULL;
        }
    }

    /**
     * 手動再読込ボタンの共通説明を取得する。
     *
     * @return ボタン操作の対象と失敗時の動作。
     */
    string getRankReloadDescription() {
        return "このパネルの表示期間全体をDBから再読込します。"
            + "\n後から補完・訂正した履歴も反映します。"
            + "\nDB・チャート足の取得失敗時は現在の順位表示を維持します。";
    }

    /**
     * 通常チャートの再読込ボタンを描画し、必要な場合だけ前回結果を反映する。
     *
     * @param fromSubWindow 同じイベント内で取得したサブウィンドウ番号。0以下は再取得する。
     * @return 描画成功、またはテスターで表示対象外の場合true。
     */
    bool drawRankReloadButton(const int fromSubWindow = -1) {
        if (Util::isStrategyTester()) {
            return true;
        }

        if (this.rankReloadButtonDraw == NULL) {
            return false;
        }

        int subWindow = fromSubWindow;
        if (subWindow <= 0) {
            subWindow = ChartWindowFind();
        }

        return this.rankReloadButtonDraw.draw(
            subWindow, this.rankReloadTooltip, this.rankReloadColor
        );
    }

    /**
     * 現在のサブパネルに残っている旧順位ラベルを削除する。
     *
     * @return サブウィンドウを特定して削除処理を実行した場合true。
     */
    bool clearStaleRankLabelObjects() {
        int subWindow = ChartWindowFind();

        if (subWindow <= 0) {
            return false;
        }

        bool isDeleted = true;
        context.chartRedrawRequest.request();

        if (ObjectsDeleteAll(
            ChartID(),
            Constant::PREFIX_FIXED + "CurrencyStrengthLatestBase_",
            subWindow,
            OBJ_TEXT
        ) < 0) {
            isDeleted = false;
        }
        if (ObjectsDeleteAll(
            ChartID(),
            Constant::PREFIX_FIXED + "CurrencyStrengthLatestQuote_",
            subWindow,
            OBJ_TEXT
        ) < 0) {
            isDeleted = false;
        }
        if (ObjectsDeleteAll(
            ChartID(),
            Constant::PREFIX_FIXED + "CurrencyStrengthRankAlignment_",
            subWindow,
            OBJ_LABEL
        ) < 0) {
            isDeleted = false;
        }
        if (ObjectsDeleteAll(
            ChartID(),
            Constant::PREFIX_FIXED + "CurrencyStrengthRankPeriod_",
            subWindow,
            OBJ_LABEL
        ) < 0) {
            isDeleted = false;
        }
        if (ObjectsDeleteAll(
            ChartID(),
            Constant::PREFIX_FIXED + "CurrencyStrengthRankSignal_",
            subWindow,
            OBJ_LABEL
        ) < 0) {
            isDeleted = false;
        }
        if (ObjectsDeleteAll(
            ChartID(),
            Constant::PREFIX_FIXED + "CurrencyStrengthRankSource_",
            subWindow,
            OBJ_LABEL
        ) < 0) {
            isDeleted = false;
        }

        if (ObjectsDeleteAll(
            ChartID(),
            Constant::PREFIX_FIXED + "CurrencyStrengthRankReload_",
            subWindow,
            OBJ_BUTTON
        ) < 0) {
            isDeleted = false;
        }

        if (!isDeleted) {
            context.logger.error(__FUNCTION__, "stale rank label cleanup failed");

            return false;
        }

        return true;
    }

    /**
     * 選択中の順位期間をサブパネル右上へ描画する。
     *
     * @param fromSubWindow 同じイベント内で取得したサブウィンドウ番号。0以下は再取得する。
     * @return 描画に成功した場合true。
     */
    bool drawRankPeriodLabel(const int fromSubWindow = -1) {
        if (this.rankPeriodLabelDraw == NULL) {
            return false;
        }

        int subWindow = fromSubWindow;
        if (subWindow <= 0) {
            subWindow = ChartWindowFind();
        }

        if (subWindow <= 0) {
            return false;
        }

        string labelText = context.getRankPeriodDisplayLabel()
            + " / "
            + CurrencyStrengthCalculationProfile::getVoteWeightModeText(
                context.weightMode
            );

        return this.rankPeriodLabelDraw.draw(
            subWindow,
            labelText
        );
    }

    /**
     * 最新順位線の右側へ順位と通貨名を描画する。
     * 表示開始時刻より古い足に達したら、最新順位の探索を終了する。
     *
     * @param fromRatesTotal チャートのバー総数。
     * @param fromTime チャートバー時刻配列。
     * @param fromDisplayStartM5BarTime M5境界に揃えた表示開始時刻。
     */
    void drawLatestRankLabels(
        const int fromRatesTotal,
        const datetime &fromTime[],
        const datetime fromDisplayStartM5BarTime
    ) {
        this.latestRankBarTime = 0;
        this.latestBaseRank = 0;
        this.latestQuoteRank = 0;
        this.latestRankSourceMode = "";
        this.latestRankLabelsDirty = true;
        int latestBufferIndex = -1;

        if (provider.getRankPointCount() > 0) {
            for (int i = 0; i < fromRatesTotal; i++) {
                if (fromTime[i] < fromDisplayStartM5BarTime) {
                    break;
                }

                if (isActualRankBufferValue(buffers.baseActualRankBuffer[i])
                        && isActualRankBufferValue(buffers.quoteActualRankBuffer[i])) {
                    latestBufferIndex = i;

                    break;
                }
            }
        }

        if (latestBufferIndex >= 0) {
            this.latestBaseRank = (int)MathRound(buffers.baseActualRankBuffer[latestBufferIndex]);
            this.latestQuoteRank = (int)MathRound(buffers.quoteActualRankBuffer[latestBufferIndex]);
            this.latestRankBarTime = fromTime[latestBufferIndex];
            int pointIndex = provider.findRankPointIndex(context.floorToM5(this.latestRankBarTime));

            if (pointIndex >= 0) {
                this.latestRankSourceMode = provider.rankPoints[pointIndex].sourceMode;
            }
        }

        drawCachedLatestRankLabels();
    }

    /**
     * 保持した最新順位の時刻から取得元・参照時刻・DB取得状態だけを更新する。
     * 未完了のラベル描画がある場合は、取得元の反映後に全ラベルを再試行する。
     *
     * @param fromSubWindow 同じイベント内で取得したサブウィンドウ番号。0以下は再取得する。
     */
    void drawLatestRankSourceLabel(const int fromSubWindow = -1) {
        string sourceMode = "";

        if (this.latestRankBarTime > 0) {
            int pointIndex = provider.findRankPointIndex(context.floorToM5(this.latestRankBarTime));

            if (pointIndex >= 0) {
                sourceMode = provider.rankPoints[pointIndex].sourceMode;
            }
        }

        bool sourceChanged = this.latestRankSourceMode != sourceMode;
        this.latestRankSourceMode = sourceMode;

        if (this.latestRankLabelsDirty) {
            drawCachedLatestRankLabels(fromSubWindow);

            return;
        }

        if (!sourceChanged && !provider.rankSourceStatusDirty) {
            return;
        }

        int subWindow = fromSubWindow;
        if (subWindow <= 0) {
            subWindow = ChartWindowFind();
        }

        if (subWindow <= 0 || !drawRankSourceLabel(subWindow, this.latestRankSourceMode)) {
            provider.rankSourceStatusDirty = true;
        }
    }

    /**
     * 保持した最新順位を使ってラベルを再配置する。画面変更時も履歴を走査しない。
     * 同じ画面条件では座標変換に成功した配置時刻を再利用する。
     * 描画または座標変換に失敗した場合は更新待ち状態を維持し、次のイベントで再試行する。
     *
     * @param fromSubWindow 同じイベント内で取得したサブウィンドウ番号。0以下は再取得する。
     */
    void drawCachedLatestRankLabels(const int fromSubWindow = -1) {
        if (this.latestRankLabelsDraw == NULL) {
            this.latestRankPositionKey = "";

            return;
        }

        int subWindow = fromSubWindow;
        if (subWindow <= 0) {
            subWindow = ChartWindowFind();
        }

        if (subWindow <= 0) {
            this.latestRankPositionKey = "";

            return;
        }

        bool signalDrawn = drawRankSignalLabel(subWindow, this.latestBaseRank, this.latestQuoteRank);
        bool sourceDrawn = drawRankSourceLabel(subWindow, this.latestRankSourceMode);

        if (this.latestRankBarTime <= 0) {
            this.latestRankPositionKey = "";
            this.latestRankLabelsDraw.clear();
            this.latestRankLabelsDirty = !signalDrawn || !sourceDrawn;

            return;
        }

        int baseRank = this.latestBaseRank;
        int quoteRank = this.latestQuoteRank;
        int basePixelOffset = 18;
        int quotePixelOffset = 18;

        if (baseRank == quoteRank) {
            quotePixelOffset = 66;
        }

        string positionKey = getLatestRankLabelPositionKey(subWindow);
        bool reusePosition = positionKey != "" && positionKey == this.latestRankPositionKey;
        bool basePositionResolved = reusePosition;
        bool quotePositionResolved = reusePosition;
        datetime baseLabelTime = this.cachedBaseLabelTime;
        datetime quoteLabelTime = this.cachedQuoteLabelTime;
        if (!reusePosition) {
            this.latestRankPositionKey = "";
            baseLabelTime = getLatestRankLabelTime(
                subWindow,
                this.latestRankBarTime,
                (double)(0 - baseRank),
                basePixelOffset,
                basePositionResolved
            );
            quoteLabelTime = baseLabelTime;
            quotePositionResolved = basePositionResolved;

            // 同じ横位置は成功した配置時刻を共用し、位置ずらしや失敗時だけ個別に計算する。
            if (quotePixelOffset != basePixelOffset || !basePositionResolved) {
                quoteLabelTime = getLatestRankLabelTime(
                    subWindow,
                    this.latestRankBarTime,
                    (double)(0 - quoteRank),
                    quotePixelOffset,
                    quotePositionResolved
                );
            }

            if (positionKey != "" && basePositionResolved && quotePositionResolved) {
                this.latestRankPositionKey = positionKey;
                this.cachedBaseLabelTime = baseLabelTime;
                this.cachedQuoteLabelTime = quoteLabelTime;
            }
        }

        if (!this.latestRankLabelsDraw.draw(
            subWindow,
            baseLabelTime,
            context.baseCurrency,
            baseRank,
            ConstantCurrency::getColor(context.baseCurrency),
            quoteLabelTime,
            context.quoteCurrency,
            quoteRank,
            ConstantCurrency::getColor(context.quoteCurrency)
        )) {
            this.latestRankLabelsDirty = true;
            context.logger.error(__FUNCTION__, "latest rank label draw failed");

            return;
        }

        this.latestRankLabelsDirty = !signalDrawn || !sourceDrawn
            || !basePositionResolved || !quotePositionResolved;
    }

private:
    /** 取得元ラベル。 */
    DrawCurrencyStrengthRankSourceLabel *rankSourceLabelDraw;

    /** 方向ラベル。 */
    DrawCurrencyStrengthRankSignalLabel *rankSignalLabelDraw;

    /** 期間ラベル。 */
    DrawCurrencyStrengthRankPeriodLabel *rankPeriodLabelDraw;

    /** 最新順位ラベル。 */
    DrawCurrencyStrengthLatestRankLabels *latestRankLabelsDraw;

    /** 順位バッファ。 */
    CurrencyStrengthPairRankBuffers *buffers;

    /** 順位履歴。 */
    CurrencyStrengthPairRankHistoryProvider *provider;

    /** 設定と共有状態。 */
    CurrencyStrengthPairRankContext *context;

    /**
     * 最新順位ラベルの配置時刻を再利用できる画面条件を取得する。
     * 特殊な横縮尺や画面情報の取得失敗時は、従来の座標変換で確認し直す。
     *
     * @param fromSubWindow 描画対象サブウィンドウ番号。
     * @return 画面条件の識別文字列。再利用対象外の場合は空。
     */
    string getLatestRankLabelPositionKey(const int fromSubWindow) {
        long chartId = ChartID();
        long scaleFix11 = 0;
        long scalePointsPerBar = 0;
        if (!ChartGetInteger(chartId, CHART_SCALEFIX_11, 0, scaleFix11)
                || !ChartGetInteger(chartId, CHART_SCALE_PT_PER_BAR, 0, scalePointsPerBar)
                || scaleFix11 != 0 || scalePointsPerBar != 0) {
            return "";
        }

        long firstVisibleBar = 0;
        long visibleBars = 0;
        long chartWidth = 0;
        long chartScale = 0;
        long chartShift = 0;
        long windowHeight = 0;
        long windowYDistance = 0;
        double shiftSize = 0.0;
        double priceMin = 0.0;
        double priceMax = 0.0;
        if (!ChartGetInteger(chartId, CHART_FIRST_VISIBLE_BAR, 0, firstVisibleBar)
                || !ChartGetInteger(chartId, CHART_VISIBLE_BARS, 0, visibleBars)
                || !ChartGetInteger(chartId, CHART_WIDTH_IN_PIXELS, 0, chartWidth)
                || !ChartGetInteger(chartId, CHART_SCALE, 0, chartScale)
                || !ChartGetInteger(chartId, CHART_SHIFT, 0, chartShift)
                || !ChartGetInteger(chartId, CHART_HEIGHT_IN_PIXELS, fromSubWindow, windowHeight)
                || !ChartGetInteger(chartId, CHART_WINDOW_YDISTANCE, fromSubWindow, windowYDistance)
                || !ChartGetDouble(chartId, CHART_PRICE_MIN, fromSubWindow, priceMin)
                || !ChartGetDouble(chartId, CHART_PRICE_MAX, fromSubWindow, priceMax)) {
            return "";
        }

        if (chartShift != 0 && !ChartGetDouble(chartId, CHART_SHIFT_SIZE, 0, shiftSize)) {
            return "";
        }

        datetime latestBarTime = iTime(_Symbol, _Period, 0);
        int totalBars = Bars(_Symbol, _Period);
        if (firstVisibleBar < 0 || visibleBars <= 0 || chartWidth <= 0
                || chartScale < 0 || windowHeight <= 0 || windowYDistance < 0
                || latestBarTime <= 0 || totalBars <= 0
                || !MathIsValidNumber(priceMin) || !MathIsValidNumber(priceMax)
                || priceMax <= priceMin || !MathIsValidNumber(shiftSize)) {
            return "";
        }

        return StringFormat(
            "%d/%I64d/%d/%d/%I64d/%d/%I64d/%I64d/%I64d/%I64d/%I64d/%I64d/%I64d/%.17g/%.17g/%.17g",
            fromSubWindow, (long)this.latestRankBarTime, this.latestBaseRank, this.latestQuoteRank,
            (long)latestBarTime, totalBars, firstVisibleBar, visibleBars, chartWidth,
            chartScale, chartShift, windowHeight, windowYDistance, shiftSize, priceMin, priceMax
        );
    }

    /**
     * 基軸通貨と決済通貨の順位差から売買方向を描画する。
     *
     * 基軸通貨の順位が上の場合はBUY、決済通貨の順位が上の場合はSELLとする。
     * 選択期間の共通強調条件を満たす場合は先頭へ◆を付け、理由をツールチップで示す。
     *
     * @param fromSubWindow 描画対象サブウィンドウ番号。
     * @param fromBaseRank 基軸通貨の順位。
     * @param fromQuoteRank 決済通貨の順位。
     * @return 描画に成功した場合true。
     */
    bool drawRankSignalLabel(
        const int fromSubWindow,
        const int fromBaseRank,
        const int fromQuoteRank
    ) {
        if (this.rankSignalLabelDraw == NULL) {
            return false;
        }

        string signalText = "-";
        color signalColor = clrSilver;

        if (fromBaseRank >= 1
                && fromBaseRank <= 8
                && fromQuoteRank >= 1
                && fromQuoteRank <= 8) {
            int rankDifference = fromQuoteRank - fromBaseRank;
            CurrencyStrengthRankSignal rankSignal = context.getRankSignal(
                fromBaseRank,
                fromQuoteRank
            );
            signalText = "NON";
            signalColor = clrDimGray;

            if (rankSignal == CURRENCY_STRENGTH_RANK_SIGNAL_BUY) {
                signalText = StringFormat("BUY +%d", rankDifference);
                signalColor = clrAqua;
            } else if (rankSignal == CURRENCY_STRENGTH_RANK_SIGNAL_SELL) {
                signalText = StringFormat("SELL %d", rankDifference);
                signalColor = clrHotPink;
            }

            if (context.isRankSignalHighlighted(fromBaseRank, fromQuoteRank)) {
                signalText = "◆ " + signalText;
            }
        }

        if (!this.rankSignalLabelDraw.draw(
            fromSubWindow,
            signalText,
            signalColor,
            getRankSignalTooltip(fromBaseRank, fromQuoteRank)
        )) {
            context.logger.error(__FUNCTION__, "rank signal label draw failed");

            return false;
        }

        return true;
    }

    /**
     * 表示用のSERVER日時を取得する。
     *
     * @param fromTime 表示する日時。未取得は0。
     * @return 完全な日時、または未取得を示すハイフン。
     */
    string getRankQueryTimeText(const datetime fromTime) {
        if (fromTime <= 0) {
            return "-";
        }

        return TimeToString(fromTime, TIME_DATE | TIME_SECONDS);
    }

    /**
     * 直近のDB取得結果と表示キャッシュへの反映結果を説明する。
     *
     * @return SOURCEツールチップへ表示する結果。
     */
    string getRankQueryStatusText() {
        if (!provider.rankQueryAttempted) {
            return "未取得";
        }

        if (provider.rankCacheUpdateFailed) {
            return "DB取得成功・表示キャッシュへの反映失敗（旧履歴を保持）";
        }

        if (provider.lastRankQueryStatus == CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR) {
            return "DB取得エラー（旧履歴を保持）";
        }

        if (provider.lastRankQueryStatus == CURRENCY_STRENGTH_PAIR_RANK_QUERY_DATABASE_NOT_FOUND) {
            return "今回の検索範囲の参照DBがありません";
        }

        if (provider.lastRankQueryStatus == CURRENCY_STRENGTH_PAIR_RANK_QUERY_RECORD_NOT_FOUND) {
            return "取得成功（今回の検索範囲に該当レコードなし）";
        }

        return "取得成功";
    }

    /**
     * 表示中の順位の時刻とDB取得状態を説明する。
     *
     * @param fromSourceMode 表示中順位の取得元。
     * @param fromM5BarTime 表示中順位が参照するM5時刻。
     * @return 日付を含むSERVER日時と直近取得結果。
     */
    string getRankSourceTooltip(const string fromSourceMode, const datetime fromM5BarTime) {
        string sourceMode = fromSourceMode;
        if (sourceMode == "") {
            sourceMode = "-";
        }

        string tooltip = "表示順位の参照元：" + sourceMode
            + "\n表示順位のM5時刻 SERVER：" + getRankQueryTimeText(fromM5BarTime)
            + "\n直近DB取得結果：" + getRankQueryStatusText()
            + "\n直近DB取得試行 SERVER：" + getRankQueryTimeText(provider.lastRankQueryAttemptAt)
            + "\n最終DB取得成功 SERVER：" + getRankQueryTimeText(provider.lastRankQuerySuccessAt);
        if (provider.rankQueryAttempted) {
            tooltip += "\n直近検索範囲 SERVER：" + getRankQueryTimeText(provider.lastRankQueryStartM5BarTime)
                + " ～ " + getRankQueryTimeText(provider.lastRankQueryEndM5BarTime);
        }

        tooltip += "\nM1は同じM5内の順位を共用し、H1以上はチャート足開始のM5順位を表示します。";

        return tooltip;
    }

    /**
     * 最新順位点の取得元・参照時刻・DB取得状態を描画する。
     *
     * @param fromSubWindow 描画対象サブウィンドウ番号。
     * @param fromSourceMode 最新順位点の集計実行モード。
     * @return 描画に成功した場合true。
     */
    bool drawRankSourceLabel(
        const int fromSubWindow,
        const string fromSourceMode
    ) {
        provider.rankSourceStatusDirty = true;
        if (this.rankSourceLabelDraw == NULL) {
            return false;
        }

        string sourceText = "SOURCE: -";
        color sourceColor = clrDimGray;
        string liveSourceMode =
            CurrencyStrengthCalculationProfile::getSourceMode(false);
        string testerSourceMode =
            CurrencyStrengthCalculationProfile::getSourceMode(true);

        if (fromSourceMode == liveSourceMode) {
            sourceText = "SOURCE: LIVE";
            sourceColor = clrLime;
        } else if (fromSourceMode == testerSourceMode) {
            sourceText = "SOURCE: TESTER";
            sourceColor = clrSilver;
        }

        datetime sourceM5BarTime = context.floorToM5(this.latestRankBarTime);
        if (sourceM5BarTime > 0 && fromSourceMode != "") {
            sourceText += " / " + TimeToString(sourceM5BarTime, TIME_MINUTES);
        }

        if (provider.rankCacheUpdateFailed) {
            sourceText += " [反映エラー]";
            sourceColor = clrOrange;
        } else if (provider.rankQueryAttempted
                && provider.lastRankQueryStatus == CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR) {
            sourceText += " [取得エラー]";
            sourceColor = clrOrange;
        } else if (provider.rankQueryAttempted
                && provider.lastRankQueryStatus == CURRENCY_STRENGTH_PAIR_RANK_QUERY_DATABASE_NOT_FOUND) {
            sourceText += " [DBなし]";
            sourceColor = clrOrange;
        }

        if (!this.rankSourceLabelDraw.draw(
            fromSubWindow,
            sourceText,
            sourceColor,
            getRankSourceTooltip(fromSourceMode, sourceM5BarTime)
        )) {
            context.logger.error(__FUNCTION__, "rank source label draw failed");

            return false;
        }

        provider.rankSourceStatusDirty = false;

        return true;
    }

    /**
     * 最新足から指定ピクセル数だけ右側となる時刻を取得する。
     *
     * @param fromSubWindow 描画対象サブウィンドウ番号。
     * @param fromBarTime 最新順位を持つバー時刻。
     * @param fromDisplayPosition 順位線の表示位置。
     * @param fromPixelOffset 最新足から右へ離すピクセル数。
     * @param fromPositionResolved 座標変換で配置時刻を取得できた場合true。
     * @return ラベル配置時刻。
     */
    datetime getLatestRankLabelTime(
        const int fromSubWindow,
        const datetime fromBarTime,
        const double fromDisplayPosition,
        const int fromPixelOffset,
        bool &fromPositionResolved
    ) {
        fromPositionResolved = false;
        int barX = 0;
        int barY = 0;

        if (ChartTimePriceToXY(
            ChartID(),
            fromSubWindow,
            fromBarTime,
            fromDisplayPosition,
            barX,
            barY
        )) {
            int resolvedSubWindow = -1;
            datetime resolvedTime = 0;
            double resolvedPosition = 0.0;

            if (ChartXYToTimePrice(
                ChartID(),
                barX + fromPixelOffset,
                barY,
                resolvedSubWindow,
                resolvedTime,
                resolvedPosition
            ) && resolvedSubWindow == fromSubWindow
                    && resolvedTime > fromBarTime) {
                fromPositionResolved = true;

                return resolvedTime;
            }
        }

        int periodSeconds = PeriodSeconds(_Period);

        if (periodSeconds <= 0) {
            periodSeconds = 60;
        }

        return fromBarTime + periodSeconds;
    }

    /**
     * データウィンドウ用順位バッファの値が有効か判定する。
     *
     * @param fromValue 判定対象値。
     * @return 1～8の順位の場合true。
     */
    bool isActualRankBufferValue(const double fromValue) {
        return fromValue != EMPTY_VALUE
            && fromValue >= 1.0
            && fromValue <= 8.0;
    }

    /**
     * 最新の順位と、選択期間の強調条件・成立理由をツールチップへまとめる。
     *
     * @param fromBaseRank 基軸通貨の順位。
     * @param fromQuoteRank 決済通貨の順位。
     * @return 塗り・方向バー・◆に共通する強調条件と最新順位の理由。
     */
    string getRankSignalTooltip(const int fromBaseRank, const int fromQuoteRank) {
        string tooltip = context.getRankPeriodLabel() + "の塗り・方向バー・◆：順位差"
            + (string)rankSignalHighlightDifference + "以上";
        if (context.periodMode == CURRENCY_STRENGTH_RANK_PERIOD_LONG_MEDIUM) {
            tooltip += "、または強い通貨が1位、または弱い通貨が8位";
        }

        if (fromBaseRank < 1 || fromBaseRank > 8
                || fromQuoteRank < 1 || fromQuoteRank > 8) {
            return tooltip + "\n順位未取得";
        }

        int rankDifference = fromQuoteRank - fromBaseRank;
        tooltip += StringFormat("\n%s %d位 / %s %d位（順位差の大きさ%d）",
            context.baseCurrency, fromBaseRank, context.quoteCurrency, fromQuoteRank,
            (int)MathAbs(rankDifference));
        if (!context.isRankSignalHighlighted(fromBaseRank, fromQuoteRank)) {
            if (rankDifference == 0) {
                return tooltip + "\n同順位のため強調なし";
            }

            return tooltip + "\n強調条件未達";
        }

        if (MathAbs(rankDifference) >= rankSignalHighlightDifference) {
            return tooltip + "\n強調理由：順位差" + (string)rankSignalHighlightDifference + "以上";
        }

        string strongCurrency = context.baseCurrency;
        string weakCurrency = context.quoteCurrency;
        int strongRank = fromBaseRank;
        int weakRank = fromQuoteRank;
        if (rankDifference < 0) {
            strongCurrency = context.quoteCurrency;
            weakCurrency = context.baseCurrency;
            strongRank = fromQuoteRank;
            weakRank = fromBaseRank;
        }

        if (strongRank == 1) {
            tooltip += "\n強調理由：強い通貨（買う" + strongCurrency + "）が1位";
        }
        if (weakRank == 8) {
            tooltip += "\n強調理由：弱い通貨（売る" + weakCurrency + "）が8位";
        }

        return tooltip;
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_PAIR_RANK_LABELS_MQH

//+------------------------------------------------------------------+
//|                                CurrencyStrengthAllRankLabels.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_ALL_RANK_LABELS_MQH
#define MSTNG_CURRENCY_STRENGTH_ALL_RANK_LABELS_MQH

#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Draw\Cache\DrawChartVisibility.mqh>
#include <Mstng\Draw\Chart\ChartRedrawRequest.mqh>
#include <Mstng\Draw\Strength\DrawCurrencyStrengthRankReloadButton.mqh>
#include <Mstng\Draw\Strength\Label\DrawCurrencyStrengthAllLatestRankLabels.mqh>
#include <Mstng\Draw\Strength\Label\DrawCurrencyStrengthAllRankSummaryLabel.mqh>
#include <Mstng\Draw\Strength\Label\DrawCurrencyStrengthRankPeriodLabel.mqh>
#include <Mstng\Draw\Strength\Label\DrawCurrencyStrengthRankSourceLabel.mqh>
#include <Mstng\Draw\Strength\RankGap\DrawCurrencyStrengthRankGapSchedule.mqh>
#include <Mstng\Indicator\CurrencyStrengthAllRankHistory\CurrencyStrengthAllRankBuffers.mqh>
#include <Mstng\Util\TimeJapanUtil.mqh>

/**
 * 最新順位を保持し、表示中のサブウィンドウのラベルと再描画予約を管理する。
 */
class CurrencyStrengthAllRankLabels {
public:
    /**
     * 初期化途中の終了でも所有しているリソースだけを解放する。
     */
    CurrencyStrengthAllRankLabels() {
        timerActive = false;
        reloadButton = NULL;
        rankPeriodLabelDraw = NULL;
        latestRankLabelsDraw = NULL;
        rankSummaryLabelDraw = NULL;
        rankSourceLabelDraw = NULL;
    }

    /**
     * ラベルと再読込ボタンを準備する。
     */
    bool initialize(CurrencyStrengthAllRankContext *fromContext, CurrencyStrengthAllRankHistoryProvider *fromProvider,
            CurrencyStrengthAllRankBuffers *fromBuffers, const int fromSourceId) {
        context = fromContext;
        provider = fromProvider;
        buffers = fromBuffers;
        bool isTester = context.tester;

        string drawObjectSuffix = StringFormat("%d_%d", (int)context.periodMode, fromSourceId);
        rankPeriodLabelDraw = new DrawCurrencyStrengthRankPeriodLabel(
            ChartID(),
            drawObjectSuffix,
            GetPointer(chartRedrawRequest)
        );
        latestRankLabelsDraw = new DrawCurrencyStrengthAllLatestRankLabels(
            ChartID(),
            drawObjectSuffix,
            GetPointer(chartRedrawRequest)
        );
        rankSummaryLabelDraw = new DrawCurrencyStrengthAllRankSummaryLabel(
            ChartID(),
            drawObjectSuffix,
            GetPointer(chartRedrawRequest)
        );
        rankSourceLabelDraw = new DrawCurrencyStrengthRankSourceLabel(
            ChartID(),
            drawObjectSuffix,
            GetPointer(chartRedrawRequest)
        );

        if (!isTester) {
            reloadButton = new DrawCurrencyStrengthRankReloadButton(
                ChartID(), "AllRank_" + drawObjectSuffix, GetPointer(chartRedrawRequest)
            );
        }

        if ((!isTester && reloadButton == NULL)
                || rankPeriodLabelDraw == NULL
                || latestRankLabelsDraw == NULL
                || rankSummaryLabelDraw == NULL
                || rankSourceLabelDraw == NULL) {
            shutdown();

            return false;
        }

        rankPeriodLabelReady = false;
        rankLabelObjectsPrepared = false;

        lastCalculatedBarTime = 0;
        latestRankBarTime = 0;
        ArrayInitialize(latestRanks, 0);
        latestRankSourceMode = "";
        latestRankLabelsDirty = false;

        reloadPending = false;
        visibility.reset();
        schedule.reset(GetTickCount64());
        retryAt = 0;
        timerActive = !isTester && EventSetMillisecondTimer(100);
        if (!isTester && !timerActive) {
            context.logger.error(__FUNCTION__, "all-rank redraw timer unavailable");
        }

        return true;
    }

    /**
     * タイマーを解除して自分のラベルを回収する。
     */
    void shutdown() {
        if (timerActive) {
            EventKillTimer();
            timerActive = false;
        }

        if (reloadButton != NULL) {
            delete reloadButton;
            reloadButton = NULL;
        }

        if (rankSourceLabelDraw != NULL) {
            delete rankSourceLabelDraw;
            rankSourceLabelDraw = NULL;
        }

        if (rankSummaryLabelDraw != NULL) {
            delete rankSummaryLabelDraw;
            rankSummaryLabelDraw = NULL;
        }

        if (latestRankLabelsDraw != NULL) {
            delete latestRankLabelsDraw;
            latestRankLabelsDraw = NULL;
        }

        if (rankPeriodLabelDraw != NULL) {
            delete rankPeriodLabelDraw;
            rankPeriodLabelDraw = NULL;
        }

        chartRedrawRequest.flush(ChartID());
    }

    /**
     * 自分の再読込ボタンだけ受け付ける。
     */
    bool takeReload(const string fromName) {
        if (reloadButton == NULL || !reloadButton.handleClick(fromName)) {
            return false;
        }

        visibility.reset();
        schedule.reset(GetTickCount64());
        retryAt = 0;

        return true;
    }

    /**
     * 読込待ちや取得結果だけが変わった場合に表示を更新する。
     */
    void updateStatus(const bool fromPending) {
        reloadPending = fromPending;
        latestRankLabelsDirty = true;
        drawCachedLatestRankLabels();
        chartRedrawRequest.flush(ChartID());
    }

    /**
     * タイマー未登録時は計算イベントで描画を再試行する。
     */
    void retry() {
        if (!timerActive && latestRankLabelsDirty) {
            drawCachedLatestRankLabels();
        }
    }

    /**
     * スクロール中は先頭の変更時刻を基準にまとめて再配置する。
     */
    void onChartChange() {
        if (timerActive) {
            schedule.request(GetTickCount64());

            return;
        }

        rankPeriodLabelReady = false;
        latestRankLabelsDirty = true;
        retryAt = 0;
        drawCachedLatestRankLabels();
    }

    /**
     * 画面変更・前面復帰・未解決の描画だけを扱い、DB照会は行わない。
     */
    void onTimer() {
        if (!timerActive) {
            return;
        }

        ulong now = GetTickCount64();
        bool wasHidden = visibility.canDefer();
        visibility.refresh(now);
        if (visibility.canDefer()) {
            return;
        }

        if (wasHidden || (schedule.isPending() && schedule.takeDue(now))) {
            schedule.reset(now);
            rankPeriodLabelReady = false;
            latestRankLabelsDirty = true;
            retryAt = 0;
        }

        if (latestRankLabelsDirty && now >= retryAt && !schedule.isPending()) {
            drawCachedLatestRankLabels();
        }
    }

    /**
     * 最新有効バーの全通貨順位と取得元を保持し、ラベルと概要を描画する。
     *
     * @param fromRatesTotal チャートバー総数。
     * @param fromTime チャートバー時刻配列。
     * @param fromDisplayStartM5BarTime M5境界に揃えた表示開始時刻。
     */
    void drawLatestRankLabels(
        const int fromRatesTotal,
        const datetime &fromTime[],
        const datetime fromDisplayStartM5BarTime
    ) {
        lastCalculatedBarTime = fromTime[0];
        reloadPending = false;
        latestRankBarTime = 0;
        ArrayInitialize(latestRanks, 0);
        latestRankSourceMode = "";
        latestRankLabelsDirty = true;
        int latestBufferIndex = buffers.findLatestRankBufferIndex(
            fromRatesTotal, fromTime, fromDisplayStartM5BarTime
        );

        if (latestBufferIndex >= 0) {
            for (int i = 0; i < 8; i++) {
                latestRanks[i] = (int)MathRound(
                    buffers.getActualRankBufferValue(i, latestBufferIndex)
                );
            }

            latestRankBarTime = fromTime[latestBufferIndex];
            CurrencyStrengthAllRankPoint point;
            int pointIndex = provider.readPoint(context.floorToM5(latestRankBarTime), point);

            if (pointIndex >= 0) {
                latestRankSourceMode = point.sourceMode;
            }
        }

        drawCachedLatestRankLabels();
    }

private:
    /** インスタンス共通の設定と計測先。 */
    CurrencyStrengthAllRankContext *context;

    /** 参照する順位履歴。 */
    CurrencyStrengthAllRankHistoryProvider *provider;

    /** 最新順位の参照元。 */
    CurrencyStrengthAllRankBuffers *buffers;

    /** 再描画要求の集約先。 */
    ChartRedrawRequest chartRedrawRequest;

    /** 8通貨の最新順位ラベル。 */
    DrawCurrencyStrengthAllLatestRankLabels *latestRankLabelsDraw;

    /** 最上位・最下位の要約。 */
    DrawCurrencyStrengthAllRankSummaryLabel *rankSummaryLabelDraw;

    /** 集計期間ラベル。 */
    DrawCurrencyStrengthRankPeriodLabel *rankPeriodLabelDraw;

    /** 取得元と取得状態。 */
    DrawCurrencyStrengthRankSourceLabel *rankSourceLabelDraw;

    /** 手動再読込ボタン。 */
    DrawCurrencyStrengthRankReloadButton *reloadButton;

    /** 前回の残存オブジェクトを回収済みの場合true。 */
    bool rankLabelObjectsPrepared;

    /** 期間とボタンの描画に成功した場合true。 */
    bool rankPeriodLabelReady;

    /** 最新チャート足の開始時刻。 */
    datetime lastCalculatedBarTime;

    /** 最新有効順位を表示する足の時刻。 */
    datetime latestRankBarTime;

    /** 最新有効順位。 */
    int latestRanks[8];

    /** 最新有効順位の取得元。 */
    string latestRankSourceMode;

    /** 再描画が必要な場合true。 */
    bool latestRankLabelsDirty;

    /** チャートの表示状態。 */
    DrawChartVisibility visibility;

    /** 画面変更の描画予約。 */
    DrawCurrencyStrengthRankGapSchedule schedule;

    /** 描画の再試行時刻（ミリ秒）。 */
    ulong retryAt;

    /** 描画タイマーが稼働している場合true。 */
    bool timerActive;

    /** 手動再読込の反映待ち。 */
    bool reloadPending;

    /**
     * 保持した最新順位を使ってラベルを再配置し、履歴の探索を省く。
     * 描画または座標変換に失敗した場合は、タイマーまたは画面変更で再試行する。
     */
    void drawCachedLatestRankLabels() {
        ulong now = GetTickCount64();
        if (timerActive) {
            visibility.refresh(now);
            if (visibility.canDefer() || schedule.isPending()) {
                context.timing.deferred++;

                return;
            }
        }

        if (now < retryAt) {
            return;
        }

        ulong displayStart = GetMicrosecondCount();
        if (!rankLabelObjectsPrepared) {
            rankLabelObjectsPrepared = clearStaleRankLabelObjects();
        }

        if (rankLabelObjectsPrepared) {
            if (!rankPeriodLabelReady) {
                rankPeriodLabelReady = drawRankPeriodLabel();
            }

            renderLatestRankLabels();
        }

        latestRankLabelsDirty = latestRankLabelsDirty || !rankPeriodLabelReady;
        retryAt = 0;
        if (latestRankLabelsDirty) {
            retryAt = now + 1000;
        }

        chartRedrawRequest.flush(ChartID());
        context.timing.display.record(displayStart);
    }

    /**
     * 最新順位・取得元・要約を描画する。
     */
    void renderLatestRankLabels() {
        if (latestRankLabelsDraw == NULL) {
            return;
        }

        int subWindow = ChartWindowFind();

        if (subWindow <= 0) {
            return;
        }

        bool sourceDrawn = drawRankSourceLabel(subWindow, latestRankSourceMode);

        if (latestRankBarTime <= 0) {
            int emptyRanks[];
            latestRankLabelsDraw.clear();
            bool summaryDrawn = drawRankSummaryLabel(subWindow, emptyRanks);
            latestRankLabelsDirty = !sourceDrawn || !summaryDrawn;

            return;
        }

        bool summaryDrawn = drawRankSummaryLabel(subWindow, latestRanks);
        ulong positionStart = GetMicrosecondCount();
        datetime labelTimes[8];
        bool positionsResolved = resolveLabelTimes(subWindow, labelTimes);
        context.timing.positions.record(positionStart);
        if (!latestRankLabelsDraw.draw(subWindow, labelTimes, latestRanks)) {
            context.logger.error(__FUNCTION__, "latest all-rank label draw failed");

            return;
        }

        latestRankLabelsDirty = !sourceDrawn || !summaryDrawn || !positionsResolved;
    }

    /**
     * 同順位の出現順ごとに1回だけ時刻を変換し、全通貨に割り当てる。
     */
    bool resolveLabelTimes(const int fromSubWindow, datetime &fromTimes[]) {
        int rankOccurrences[9];
        datetime offsetTimes[8];
        ArrayInitialize(offsetTimes, 0);
        bool positionsResolved = true;
        ArrayInitialize(rankOccurrences, 0);

        for (int i = 0; i < 8; i++) {
            int rank = latestRanks[i];
            // 同一時刻の横座標は順位によらず共通。同順位のみ右へずらす。
            int level = rankOccurrences[rank]++;
            if (offsetTimes[level] == 0) {
                bool resolved = false;
                offsetTimes[level] = getLatestRankLabelTime(
                    fromSubWindow, latestRankBarTime, -4.5, 18 + level * 48, resolved
                );
                positionsResolved = positionsResolved && resolved;
            }

            fromTimes[i] = offsetTimes[level];
        }

        return positionsResolved;
    }

    /**
     * 現在のサブパネルに残っている全通貨順位ラベルを削除する。
     *
     * @return 削除処理に成功した場合true。
     */
    bool clearStaleRankLabelObjects() {
        int subWindow = ChartWindowFind();

        if (subWindow <= 0) {
            return false;
        }

        bool isDeleted = true;
        chartRedrawRequest.request();

        if (ObjectsDeleteAll(
            ChartID(),
            Constant::PREFIX_FIXED + "CurrencyStrengthAllLatest_",
            subWindow,
            OBJ_TEXT
        ) < 0) {
            isDeleted = false;
        }

        if (ObjectsDeleteAll(
            ChartID(),
            Constant::PREFIX_FIXED + "CurrencyStrengthAllRankSummary_",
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
            Constant::PREFIX_FIXED + "CurrencyStrengthRankSource_",
            subWindow,
            OBJ_LABEL
        ) < 0) {
            isDeleted = false;
        }

        if (ObjectsDeleteAll(ChartID(), Constant::PREFIX_FIXED + "CurrencyStrengthRankReload_AllRank_",
                subWindow, OBJ_BUTTON) < 0) {
            isDeleted = false;
        }

        if (!isDeleted) {
            context.logger.error(__FUNCTION__, "stale all-rank label cleanup failed");

            return false;
        }

        return true;
    }

    /**
     * 選択中の順位期間をサブパネル右上へ描画する。
     *
     * @return 描画に成功した場合true。
     */
    bool drawRankPeriodLabel() {
        if (rankPeriodLabelDraw == NULL) {
            return false;
        }

        int subWindow = ChartWindowFind();

        if (subWindow <= 0) {
            return false;
        }

        string labelText = context.getRankPeriodDisplayLabel()
            + " / "
            + CurrencyStrengthCalculationProfile::getVoteWeightModeText(
                context.weightMode
            );

        if (reloadButton != NULL && !reloadButton.draw(subWindow, "表示期間の順位を再読込", clrWhiteSmoke)) {
            return false;
        }

        return rankPeriodLabelDraw.draw(
            subWindow,
            labelText
        );
    }

    /**
     * 最新順位の最上位と最下位を概要ラベルへ描画する。
     *
     * @param fromSubWindow 描画対象サブウィンドウ番号。
     * @param fromRanks 全通貨順位。指定されない場合は未取得表示。
     * @return 描画に成功した場合true。
     */
    bool drawRankSummaryLabel(
        const int fromSubWindow,
        const int &fromRanks[]
    ) {
        if (rankSummaryLabelDraw == NULL) {
            return false;
        }

        string summaryText = "TOP: - / BOTTOM: -";

        if (ArraySize(fromRanks) >= 8) {
            int topRank = 9;
            int bottomRank = 0;

            for (int i = 0; i < 8; i++) {
                if (fromRanks[i] < topRank) {
                    topRank = fromRanks[i];
                }

                if (fromRanks[i] > bottomRank) {
                    bottomRank = fromRanks[i];
                }
            }

            string topCurrencies = "";
            string bottomCurrencies = "";

            for (int i = 0; i < 8; i++) {
                if (fromRanks[i] == topRank) {
                    topCurrencies = appendCurrencyName(
                        topCurrencies,
                        context.getCurrencyName(i)
                    );
                }

                if (fromRanks[i] == bottomRank) {
                    bottomCurrencies = appendCurrencyName(
                        bottomCurrencies,
                        context.getCurrencyName(i)
                    );
                }
            }

            summaryText = "TOP: " + topCurrencies
                + " / BOTTOM: " + bottomCurrencies;
        }

        if (!rankSummaryLabelDraw.draw(
            fromSubWindow,
            summaryText,
            clrWhiteSmoke
        )) {
            context.logger.error(__FUNCTION__, "all-rank summary label draw failed");

            return false;
        }

        return true;
    }

    /**
     * 通貨名一覧へ区切り付きで通貨名を追加する。
     *
     * @param fromCurrentText 現在の一覧文字列。
     * @param fromCurrencyName 追加する通貨名。
     * @return 追加後の文字列。
     */
    string appendCurrencyName(
        const string fromCurrentText,
        const string fromCurrencyName
    ) {
        if (fromCurrentText == "") {
            return fromCurrencyName;
        }

        return fromCurrentText + "," + fromCurrencyName;
    }

    /**
     * 最新順位の取得元を描画する。
     *
     * @param fromSubWindow 描画対象サブウィンドウ番号。
     * @param fromSourceMode 最新順位点の実行モード。
     * @return 描画に成功した場合true。
     */
    bool drawRankSourceLabel(
        const int fromSubWindow,
        const string fromSourceMode
    ) {
        if (rankSourceLabelDraw == NULL) {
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

        datetime basis = context.floorToM5(latestRankBarTime);
        if (basis > 0) {
            sourceText += "  " + TimeToString(TimeJapanUtil::getJapanTime(basis), TIME_DATE | TIME_MINUTES) + " JST";
        }

        if (reloadPending) {
            sourceText += "  再読込待ち";
            sourceColor = clrGold;
        } else if (provider.problem() != "") {
            sourceText += "  " + provider.problem();
            if (basis > 0) {
                sourceText += "（前回値保持）";
            }
            sourceColor = clrOrange;
        } else if (basis <= 0) {
            sourceText += "  順位なし";
        } else if (basis < context.floorToM5(lastCalculatedBarTime)) {
            sourceText += "  最新順位待ち";
            sourceColor = clrGold;
        }

        if (!rankSourceLabelDraw.draw(
            fromSubWindow,
            sourceText,
            sourceColor
        )) {
            context.logger.error(__FUNCTION__, "all-rank source label draw failed");

            return false;
        }

        return true;
    }

    /**
     * 最新足から指定ピクセル数だけ右側となるラベル時刻を取得する。
     *
     * @param fromSubWindow 描画対象サブウィンドウ番号。
     * @param fromBarTime 最新順位を持つバー時刻。
     * @param fromDisplayPosition 時刻変換に使うサブパネル中央の順位位置。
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

        int fallbackBarOffset = 1 + (fromPixelOffset / 48);

        return fromBarTime + (periodSeconds * fallbackBarOffset);
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_ALL_RANK_LABELS_MQH

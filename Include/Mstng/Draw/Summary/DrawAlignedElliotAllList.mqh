//+------------------------------------------------------------------+
//|                                     DrawAlignedElliotAllList.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_DRAW_DRAW_ALIGNED_ELLIOT_ALL_LIST_MQH
#define MSTNG_DRAW_DRAW_ALIGNED_ELLIOT_ALL_LIST_MQH

#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Constant\SymbolNameInfoAll.mqh>
#include <Mstng\Draw\Chart\DrawChartRedrawBatch.mqh>
#include <Mstng\Elliot\Decision\D1ElliotEmaSortDecision.mqh>
#include <Mstng\Elliot\Decision\ElliotDirectionAlignmentDecision.mqh>
#include <Mstng\Elliot\Decision\H1D1EntrySortDecision.mqh>
#include <Mstng\Elliot\Decision\M15ElliotAlignmentDecision.mqh>
#include <Mstng\Elliot\Decision\M15ElliotEmaSortDecision.mqh>
#include <Mstng\Elliot\ElliotAllList.mqh>
#include <Mstng\Elliot\ElliotListSortType.mqh>
#include <Mstng\Elliot\ElliotTimeFrameRange.mqh>
#include <Mstng\ExpertAdvisor\Entry\Mtf3In3EntryPriorityDecision.mqh>
#include <Mstng\ExpertAdvisor\H1\H1Ema200ConfirmationDecision.mqh>
#include <Mstng\Util\TimeJapanUtil.mqh>
#include <Mstng\Util\TimeUtil.mqh>
#include <Mstng\Util\Util.mqh>

enum DrawAlignedElliotAllListColumn {
    drawAlignedElliotAllListColumnSymbol = 0,
    drawAlignedElliotAllListColumnEntryPriority = 1,
    drawAlignedElliotAllListColumnTimeFrameStart = 2
};

/**
 * 一覧セルのラベルへ反映済みの値と、成功した文字サイズ計測結果を保持する。
 */
struct DrawAlignedElliotAllListCellCache {
    /** 文字を反映済みの場合true。 */
    bool textReady;

    /** 反映済みの文字。 */
    string text;

    /** 色を反映済みの場合true。 */
    bool colorReady;

    /** 反映済みの文字色。 */
    color textColor;

    /** ツールチップを反映済みの場合true。 */
    bool tooltipReady;

    /** 反映済みのツールチップ。 */
    string tooltip;

    /** 反映済みの文字サイズ。未反映は-1。 */
    int fontSize;

    /** 波動文字のサイズ計測と反映が成功した場合true。 */
    bool waveFontReady;

    /** サイズ計測と反映が成功した波動文字。 */
    string waveText;

    /**
     * 新しく作成したラベルへ全項目を反映できるよう保持値を初期化する。
     */
    void reset() {
        this.textReady = false;
        this.text = "";
        this.colorReady = false;
        this.textColor = clrNONE;
        this.tooltipReady = false;
        this.tooltip = "";
        this.fontSize = -1;
        this.waveFontReady = false;
        this.waveText = "";
    }
};

/**
 * 時間足セルの説明文と、その生成に使用した値だけを保持する。
 * 分析オブジェクトへの参照は更新をまたいで保持しない。
 */
struct DrawAlignedElliotAllListWaveTooltipCache {
    /** 説明文を生成済みの場合true。 */
    bool ready;

    /** Elliot・最新Wave・最新ポイントが揃っている場合true。 */
    bool hasData;

    /** 生成済みの説明文。ラベルへの反映成功とは別に保持する。 */
    string text;

    /** M15分類の説明を付加する場合true。 */
    bool m15Group;

    /** 列の表示対象時間足。MN1ではM15分類の対象外説明を付加する。 */
    ENUM_TIMEFRAMES displayTimeFrame;

    /** 分析対象の実シンボル名。 */
    string symbolName;

    /** 分析対象時間足。 */
    ENUM_TIMEFRAMES timeFrame;

    /** 分析対象時間足の表示名。 */
    string timeFrameLabel;

    /** 推進波の場合true。 */
    bool isMotive;

    /** 確定波の場合true。 */
    bool isConfirmed;

    /** 直前波動のラベル。 */
    string previousLastElliotLabel;

    /** 最新ポイントの主波ラベル。 */
    string elliotLabel;

    /** 最新ポイントの副波ラベル。 */
    string subElliotLabel;

    /** 最新ポイントの元ラベル。 */
    string orgElliotLabel;

    /** FとFEの表示を決める元波番号。 */
    int orgElliotIndex;

    /** 補完ポイントの場合true。 */
    bool isAddedPoint;

    /** 補正済みポイントの場合true。 */
    bool isCorrect;

    /** 表示可能なFibonacci比率。非表示値は0。 */
    double fibonacciPercent;

    /** 表示可能なFibonacci拡張比率。非表示値は0。 */
    double fibonacciExpansionPercent;

    /** 押し戻り深度の表示名。 */
    string fiboDepthZoneLabel;

    /** 表示可能な値幅。非表示値は0。 */
    double pipsDiff;

    /** 波動開始からの経過本数。 */
    int waveBarsFromStart;

    /** 最新ポイントのサーバー時刻。 */
    datetime barTime;

    /** 表示可能な価格。非表示値は0。 */
    double rate;

    /** ポイント価格の表示桁数。 */
    int pointDigits;

    /**
     * パネル再生成時に説明文の保持状態を初期化する。
     */
    void reset() {
        this.ready = false;
        this.hasData = false;
        this.text = "";
    }

    /**
     * 現在の表示用データが保持値と一致するか判定する。
     *
     * @param fromElliot 対象時間足の分析結果。
     * @param fromM15Group M15分類の説明を付加する場合true。
     * @param fromDisplayTimeFrame 列の表示対象時間足。
     * @return 同じ説明文を再利用できる場合true。
     */
    bool matches(Elliot *fromElliot, const bool fromM15Group,
            const ENUM_TIMEFRAMES fromDisplayTimeFrame) {
        if (!this.ready || this.m15Group != fromM15Group
                || this.displayTimeFrame != fromDisplayTimeFrame) {
            return false;
        }

        if (fromElliot == NULL) {
            return !this.hasData;
        }

        Wave *latestWave = fromElliot.getLatestWave();
        ZigZagPoint *latestPoint = fromElliot.getLatestPoint();
        if (latestWave == NULL || latestPoint == NULL) {
            return !this.hasData;
        }

        return this.hasData
            && this.symbolName == fromElliot.marketContext.symbolName
            && this.timeFrame == fromElliot.marketContext.timeFrame
            && this.timeFrameLabel == fromElliot.marketContext.timeFrameLabel
            && this.isMotive == latestWave.isMotive
            && this.isConfirmed == latestWave.isConfirmed
            && this.previousLastElliotLabel == latestWave.previousLastElliotLabel
            && this.elliotLabel == latestPoint.elliotLabel
            && this.subElliotLabel == latestPoint.subElliotLabel
            && this.orgElliotLabel == latestPoint.orgElliotLabel
            && this.orgElliotIndex == latestPoint.orgElliotIndex
            && this.isAddedPoint == latestPoint.isAddedPoint
            && this.isCorrect == latestPoint.isCorrect
            && this.fibonacciPercent == this.normalizeNumber(latestPoint.fibonacciPercent)
            && this.fibonacciExpansionPercent == this.normalizeNumber(latestPoint.fibonacciExpansionPercent)
            && this.fiboDepthZoneLabel == latestPoint.fiboDepthZoneLabel
            && this.pipsDiff == this.normalizeNumber(latestPoint.pipsDiff)
            && this.waveBarsFromStart == latestPoint.waveBarsFromStart
            && this.barTime == latestPoint.barTime
            && this.rate == this.normalizeNumber(latestPoint.rate)
            && this.pointDigits == latestPoint.marketContext.digits;
    }

    /**
     * 説明文と生成に使った値を保存する。
     *
     * @param fromElliot 対象時間足の分析結果。
     * @param fromM15Group M15分類の説明を付加する場合true。
     * @param fromDisplayTimeFrame 列の表示対象時間足。
     * @param fromText 生成済みの説明文。
     */
    void store(Elliot *fromElliot, const bool fromM15Group,
            const ENUM_TIMEFRAMES fromDisplayTimeFrame, const string fromText) {
        this.ready = true;
        this.hasData = false;
        this.text = fromText;
        this.m15Group = fromM15Group;
        this.displayTimeFrame = fromDisplayTimeFrame;

        if (fromElliot == NULL) {
            return;
        }

        Wave *latestWave = fromElliot.getLatestWave();
        ZigZagPoint *latestPoint = fromElliot.getLatestPoint();
        if (latestWave == NULL || latestPoint == NULL) {
            return;
        }

        this.hasData = true;
        this.symbolName = fromElliot.marketContext.symbolName;
        this.timeFrame = fromElliot.marketContext.timeFrame;
        this.timeFrameLabel = fromElliot.marketContext.timeFrameLabel;
        this.isMotive = latestWave.isMotive;
        this.isConfirmed = latestWave.isConfirmed;
        this.previousLastElliotLabel = latestWave.previousLastElliotLabel;
        this.elliotLabel = latestPoint.elliotLabel;
        this.subElliotLabel = latestPoint.subElliotLabel;
        this.orgElliotLabel = latestPoint.orgElliotLabel;
        this.orgElliotIndex = latestPoint.orgElliotIndex;
        this.isAddedPoint = latestPoint.isAddedPoint;
        this.isCorrect = latestPoint.isCorrect;
        this.fibonacciPercent = this.normalizeNumber(latestPoint.fibonacciPercent);
        this.fibonacciExpansionPercent = this.normalizeNumber(latestPoint.fibonacciExpansionPercent);
        this.fiboDepthZoneLabel = latestPoint.fiboDepthZoneLabel;
        this.pipsDiff = this.normalizeNumber(latestPoint.pipsDiff);
        this.waveBarsFromStart = latestPoint.waveBarsFromStart;
        this.barTime = latestPoint.barTime;
        this.rate = this.normalizeNumber(latestPoint.rate);
        this.pointDigits = latestPoint.marketContext.digits;
    }

    /**
     * 説明文に表示しない数値を同じ比較値へそろえる。
     *
     * @param fromValue Fibonacci比率、値幅または価格。
     * @return 表示可能な正数は元の値、無効数・EMPTY_VALUE・0以下は0。
     */
    double normalizeNumber(const double fromValue) {
        if (!MathIsValidNumber(fromValue) || fromValue == EMPTY_VALUE || fromValue <= 0.0) {
            return 0.0;
        }

        return fromValue;
    }
};

/**
 * 指定開始足から表示時間足まで売買方向が一致した複数シンボルを描画するクラス。
 *
 * BUYを左、SELLを右のパネルに分け、MN1から各時間足の最新Elliott波動、
 * Fibonacci比率およびEMA200方向を固定一覧へ表示する。
 * 分析結果と判定クラスへの参照は保持しない。
 */
class DrawAlignedElliotAllList {
public:
    /**
     * 描画対象チャートとインスタンス番号を指定して初期化する。
     *
     * @param fromChartId 描画対象チャートID。0の場合はカレントチャート。
     * @param fromInstanceIndex 同一チャート内でオブジェクト名を分離する番号。
     * @param fromSortType 一覧の並び替え基準。
     */
    DrawAlignedElliotAllList(
        long fromChartId = 0,
        int fromInstanceIndex = 0,
        ElliotListSortType fromSortType = ELLIOT_LIST_SORT_ENTRY_PRIORITY
    ) {
        this.chartId = fromChartId;

        if (this.chartId == 0) {
            this.chartId = ChartID();
        }

        ulong instanceToken = GetMicrosecondCount();

        this.objectPrefix = Constant::PREFIX_FIXED
            + "ZzElList_"
            + IntegerToString(fromInstanceIndex)
            + "_" + StringFormat("%I64u", instanceToken) + "_";

        this.created = false;
        this.cellCacheColumnCount = 0;
        this.createdRowCount = 0;
        this.createdBuyCount = 0;
        this.createdSellCount = 0;
        this.createdH1RunnerUpCount = 0;
        this.createdH1RunnerUpBuyCount = 0;
        this.createdH1RunnerUpSellCount = 0;
        this.createdH1RunnerUpPanelEnabled = false;
        this.createdCurrentTimeFrame = PERIOD_CURRENT;
        this.supplementalPanelTopOffset = 0;
        this.renderedHeight = 0;
        this.lastCompletedTitleText = "";
        this.lastCompletedTitleTimeText = "";
        this.lastCompletedTitleTimeTooltip = "";
        this.updateTimeFrame = PERIOD_CURRENT;
        this.updateBarTime = 0;
        this.sortType = fromSortType;
        this.gmoSymbolNameInfoAll.setGmo();

        this.corner = CORNER_LEFT_UPPER;
        this.xDistance = 12;
        this.yDistance = 12;
        this.panelWidth = 800;
        this.minimumPanelWidth = 0;
        this.sectionTitle = "";
        this.entryLegendEnabled = true;
        this.h1RunnerUpEnabled = true;
        this.m15AlignmentGroup = m15ElliotAlignmentNone;
        this.showUpdateSchedule = true;
        this.headerHeight = 45;
        this.columnHeaderYDistance = 59;
        this.separatorYDistance = 78;
        this.firstGroupYDistance = 86;
        this.groupHeight = 20;
        this.rowHeight = 36;
        this.emaRowOffset = 16;
        this.sectionGap = 8;
        this.bottomPadding = 10;
        this.tableLeftOffset = 12;
        this.cellLeftPadding = 12;
        this.columnWidth = 108;
        this.fibonacciRightPadding = 18;
        this.entryLegendGap = 8;
        this.entryLegendHeaderHeight = 26;
        this.entryLegendHeight = 56;
        this.entryLegendRowHeight = 18;
        this.h1RunnerUpGroupHeight = 18;

        this.fontName = "MS Gothic";
        this.titleFontSize = 11;
        this.bodyFontSize = 10;

        this.panelBackgroundColor = C'18,18,18';
        this.headerBackgroundColor = C'56,74,104';
        this.borderColor = clrDimGray;
        this.titleColor = clrWhite;
        this.headerColor = C'180,180,180';
        this.normalColor = clrWhiteSmoke;
        this.mutedColor = C'130,130,130';
        this.buyColor = clrAqua;
        this.sellColor = clrHotPink;
        this.overlapBuyBackgroundColor = C'20,70,130';
        this.overlapSellBackgroundColor = C'130,35,45';
        this.overlapTextColor = clrWhite;
        this.entryReadyColor = clrLime;
        this.entryNearColor = clrGold;
        this.entrySetupColor = clrOrange;
        this.entryErrorColor = clrRed;
    }

    /**
     * 保持しているチャートオブジェクトを破棄する。
     */
    ~DrawAlignedElliotAllList() {
        this.destroyObjects();
    }

    /**
     * 売買方向が完全一致した複数シンボルを一覧表示する。
     *
     * @param fromElliotAllList 描画対象の分析結果一覧。
     * @param fromDecision 完全一致および分析準備状態の判定クラス。
     * @return 描画に成功した場合true。
     */
    bool draw(
        ElliotAllList *fromElliotAllList,
        ElliotDirectionAlignmentDecision *fromDecision
    ) {
        if (fromElliotAllList == NULL) {
            return false;
        }

        return this.draw(
            fromElliotAllList,
            fromDecision,
            fromElliotAllList.marketContext.timeFrame
        );
    }

    /**
     * 指定時間足を基準に売買方向が完全一致した複数シンボルを一覧表示する。
     *
     * @param fromElliotAllList 描画対象の分析結果一覧。
     * @param fromDecision 完全一致および分析準備状態の判定クラス。
     * @param fromCurrentTimeFrame 表示基準の時間足。
     * @return 描画に成功した場合true。
     */
    bool draw(
        ElliotAllList *fromElliotAllList,
        ElliotDirectionAlignmentDecision *fromDecision,
        ENUM_TIMEFRAMES fromCurrentTimeFrame
    ) {
        return this.draw(
            fromElliotAllList,
            fromDecision,
            fromCurrentTimeFrame,
            NULL,
            PERIOD_CURRENT
        );
    }

    /**
     * 指定時間足の一覧を描画し、別一覧にも存在する行を強調する。
     *
     * @param fromElliotAllList 描画対象の分析結果一覧。
     * @param fromDecision 完全一致および分析準備状態の判定クラス。
     * @param fromCurrentTimeFrame 表示基準の時間足。
     * @param fromOverlapDecision 重複確認先の完全一致判定クラス。
     * @param fromOverlapTimeFrame 重複確認先の表示基準時間足。
     * @return 描画に成功した場合true。
     */
    bool draw(
        ElliotAllList *fromElliotAllList,
        ElliotDirectionAlignmentDecision *fromDecision,
        ENUM_TIMEFRAMES fromCurrentTimeFrame,
        ElliotDirectionAlignmentDecision *fromOverlapDecision,
        ENUM_TIMEFRAMES fromOverlapTimeFrame
    ) {
        if (fromElliotAllList == NULL || fromDecision == NULL) {
            return false;
        }

        ENUM_TIMEFRAMES currentTimeFrame = fromCurrentTimeFrame;
        ENUM_TIMEFRAMES displayTimeFrames[];

        if (!ElliotTimeFrameRange::build(
            PERIOD_MN1,
            currentTimeFrame,
            displayTimeFrames
        )) {
            return false;
        }

        int buyCount = 0;
        int sellCount = 0;
        int errorCount = 0;

        this.countRows(
            fromElliotAllList,
            fromDecision,
            currentTimeFrame,
            buyCount,
            sellCount,
            errorCount
        );

        int targetCount = fromElliotAllList.targetCount;
        int analyzedCount = fromElliotAllList.elliotAllList.Total();
        bool analysisCompleted = targetCount == 28
            && analyzedCount == targetCount
            && errorCount == 0;
        int rowCount = buyCount + sellCount;
        bool h1RunnerUpPanelEnabled = this.h1RunnerUpEnabled
            && currentTimeFrame == PERIOD_H1
            && fromDecision.getAlignmentRule()
                == ELLIOT_DIRECTION_ALIGNMENT_RULE_H1_W1_WITH_MN1_OR_EMA200;
        int h1RunnerUpIndexes[];
        H1ElliotAlignmentRunnerUpResult h1RunnerUpResults[];
        int h1RunnerUpBuyCount = 0;
        int h1RunnerUpSellCount = 0;
        int h1RunnerUpCount = 0;

        if (h1RunnerUpPanelEnabled) {
            h1RunnerUpCount = this.buildH1RunnerUpOrder(
                fromElliotAllList,
                fromDecision,
                currentTimeFrame,
                h1RunnerUpIndexes,
                h1RunnerUpResults,
                h1RunnerUpBuyCount,
                h1RunnerUpSellCount
            );
        }

        if (!this.created
                || this.createdRowCount != rowCount
                || this.createdBuyCount != buyCount
                || this.createdSellCount != sellCount
                || this.createdH1RunnerUpCount != h1RunnerUpCount
                || this.createdH1RunnerUpBuyCount != h1RunnerUpBuyCount
                || this.createdH1RunnerUpSellCount != h1RunnerUpSellCount
                || this.createdH1RunnerUpPanelEnabled
                    != h1RunnerUpPanelEnabled
                || this.createdCurrentTimeFrame != currentTimeFrame) {
            if (!this.create(
                buyCount,
                sellCount,
                currentTimeFrame,
                displayTimeFrames,
                h1RunnerUpPanelEnabled,
                h1RunnerUpBuyCount,
                h1RunnerUpSellCount
            )) {
                return false;
            }

            this.restoreLastCompletedTitle();
        }

        string currentTimeFrameText = TimeUtil::convertTimeFrameToString(currentTimeFrame);

        if (currentTimeFrameText == "") {
            currentTimeFrameText = fromElliotAllList.marketContext.timeFrameLabel;
        }

        if (currentTimeFrameText == "") {
            currentTimeFrameText = "CUR";
        }

        ENUM_TIMEFRAMES alignmentStartTimeFrame =
            fromDecision.getAlignmentStartTimeFrame();
        string alignmentStartTimeFrameText =
            TimeUtil::convertTimeFrameToString(alignmentStartTimeFrame);

        if (currentTimeFrame == PERIOD_H1
                && fromDecision.getAlignmentRule()
                    == ELLIOT_DIRECTION_ALIGNMENT_RULE_D1_W1_AND_H4_OR_H1) {
            alignmentStartTimeFrameText = "W1-D1&(H4|H1)";
        } else if (currentTimeFrame == PERIOD_H1
                && fromDecision.getAlignmentRule()
                    == ELLIOT_DIRECTION_ALIGNMENT_RULE_D1_MN1_W1_AND_H4_OR_H1) {
            alignmentStartTimeFrameText = "MN1-D1&(H4|H1)";
        } else if (currentTimeFrame == PERIOD_H1
                && fromDecision.getAlignmentRule()
                    == ELLIOT_DIRECTION_ALIGNMENT_RULE_D1_W1_MN1_OR_EMA_AND_H4_OR_H1) {
            alignmentStartTimeFrameText =
                "W1-D1&(MN1|W1EMA)&(H4|H1)";
        } else if (currentTimeFrame == PERIOD_H1
                && fromDecision.getAlignmentRule()
                    == ELLIOT_DIRECTION_ALIGNMENT_RULE_H1_W1_WITH_MN1_OR_EMA200) {
            alignmentStartTimeFrameText = "W1-H1&(MN1|W1EMA)";
        } else if (currentTimeFrame == PERIOD_H4
                && fromDecision.getAlignmentRule()
                    == ELLIOT_DIRECTION_ALIGNMENT_RULE_H4_W1_WITH_MN1_OR_EMA200) {
            alignmentStartTimeFrameText = "W1-H4&(MN1|W1EMA)";
        } else if (currentTimeFrame == PERIOD_D1
                && fromDecision.getAlignmentRule()
                    == ELLIOT_DIRECTION_ALIGNMENT_RULE_D1_W1_WITH_MN1_OR_EMA200) {
            alignmentStartTimeFrameText = "W1&(MN1|W1EMA)";
        } else if (currentTimeFrame == PERIOD_D1
                && alignmentStartTimeFrame == PERIOD_MN1) {
            alignmentStartTimeFrameText = "MN1+W1";
        } else if (currentTimeFrame == PERIOD_H4
                && alignmentStartTimeFrame == PERIOD_D1) {
            alignmentStartTimeFrameText = "D1-H4";
        } else if (currentTimeFrame == PERIOD_H4
                && alignmentStartTimeFrame == PERIOD_W1) {
            alignmentStartTimeFrameText = "W1-H4";
        } else if (currentTimeFrame == PERIOD_H4
                && alignmentStartTimeFrame == PERIOD_MN1) {
            alignmentStartTimeFrameText = "MN1-H4";
        } else if (currentTimeFrame == PERIOD_H1
                && alignmentStartTimeFrame == PERIOD_D1) {
            alignmentStartTimeFrameText = "D1-H1";
        } else if (currentTimeFrame == PERIOD_H1
                && alignmentStartTimeFrame == PERIOD_MN1) {
            alignmentStartTimeFrameText = "MN1-H1";
        } else if (currentTimeFrame == PERIOD_M15
                && fromDecision.getAlignmentRule()
                    == ELLIOT_DIRECTION_ALIGNMENT_RULE_M15_W1_WITH_EMA200) {
            alignmentStartTimeFrameText = "W1=M15&2/3&EMA4";
        } else if (currentTimeFrame == PERIOD_M15
                && fromDecision.getAlignmentRule()
                    == ELLIOT_DIRECTION_ALIGNMENT_RULE_M15_MN1_WITH_EMA200) {
            alignmentStartTimeFrameText = "isBuy MN1-M15 / EMA W1-M15";
        } else if (currentTimeFrame == PERIOD_M5
                && fromDecision.getAlignmentRule()
                    == ELLIOT_DIRECTION_ALIGNMENT_RULE_M5_D1_M15_WITH_H4_OR_H1) {
            alignmentStartTimeFrameText = "D1=M15=M5&(H4|H1)&EMA5";
        } else if (currentTimeFrame == PERIOD_M5
                && alignmentStartTimeFrame == PERIOD_D1) {
            alignmentStartTimeFrameText = "D1-M5";
        }

        if (alignmentStartTimeFrameText == "") {
            alignmentStartTimeFrameText = "CUR";
        }

        if (currentTimeFrame == PERIOD_D1
                && fromDecision.isD1Ema200Required()) {
            alignmentStartTimeFrameText += "&D1EMA";
        }

        if (currentTimeFrame == PERIOD_H1
                && fromDecision.isH1D1ConditionRequired()) {
            string d1ConditionText = "W1";

            if (fromDecision.getH1D1AlignmentRule()
                    == ELLIOT_DIRECTION_ALIGNMENT_RULE_D1_W1_WITH_MN1_OR_EMA200) {
                d1ConditionText = "W1&(MN1|W1EMA)";
            } else if (fromDecision.getH1D1AlignmentStartTimeFrame() == PERIOD_MN1) {
                d1ConditionText = "MN1+W1";
            }

            alignmentStartTimeFrameText += "&D1[" + d1ConditionText + "+EMA]";
        }

        if (analysisCompleted) {
            this.updateTitle(
                currentTimeFrameText,
                alignmentStartTimeFrameText,
                buyCount,
                sellCount,
                targetCount,
                errorCount
            );
        }
        this.updateGroupHeaders(buyCount, sellCount);
        if (this.m15AlignmentGroup != m15ElliotAlignmentNone) {
            this.updateM15GroupTitle(buyCount, sellCount);
        }

        this.drawRows(
            fromElliotAllList,
            fromDecision,
            currentTimeFrame,
            displayTimeFrames,
            fromOverlapDecision,
            fromOverlapTimeFrame,
            trendAlignBuy,
            0
        );
        this.drawRows(
            fromElliotAllList,
            fromDecision,
            currentTimeFrame,
            displayTimeFrames,
            fromOverlapDecision,
            fromOverlapTimeFrame,
            trendAlignSell,
            buyCount
        );

        if (h1RunnerUpPanelEnabled) {
            this.drawH1RunnerUpRows(
                fromElliotAllList,
                h1RunnerUpIndexes,
                h1RunnerUpResults,
                h1RunnerUpBuyCount,
                h1RunnerUpSellCount
            );
        }

        DrawChartRedrawBatch::request(this.chartId);

        return true;
    }

    /**
     * 一覧パネル専用のチャートオブジェクトを削除する。
     */
    void clear() {
        this.destroyObjects();
        DrawChartRedrawBatch::request(this.chartId);
    }

    /**
     * 一覧パネル上端のY位置を設定する。
     *
     * @param fromYDistance チャート上端からの距離。
     */
    void setYDistance(int fromYDistance) {
        if (fromYDistance < 0 || this.yDistance == fromYDistance) {
            return;
        }

        this.destroyObjects();
        this.yDistance = fromYDistance;
    }

    /**
     * BUYまたはSELLの片側パネル最小横幅を設定する。
     *
     * @param fromMinimumPanelWidth 片側パネルの最小横幅。0は自動幅。
     */
    void setMinimumPanelWidth(int fromMinimumPanelWidth) {
        if (fromMinimumPanelWidth < 0
                || this.minimumPanelWidth == fromMinimumPanelWidth) {
            return;
        }

        this.destroyObjects();
        this.minimumPanelWidth = fromMinimumPanelWidth;
    }

    /**
     * 一覧パネルの識別タイトルを設定する。
     *
     * @param fromSectionTitle 識別タイトル。空文字列は既定タイトル。
     */
    void setSectionTitle(string fromSectionTitle) {
        if (this.sectionTitle == fromSectionTitle) {
            return;
        }

        this.destroyObjects();
        this.sectionTitle = fromSectionTitle;
    }

    /**
     * M15の表示分類と更新時刻の表示有無を設定する。
     *
     * @param fromGroup 表示するM15分類。
     * @param fromShowUpdateSchedule 共通更新時刻を表示する先頭表の場合true。
     */
    void setM15AlignmentGroup(
        M15ElliotAlignmentGroup fromGroup,
        bool fromShowUpdateSchedule = true
    ) {
        if (fromGroup < m15ElliotAlignmentAll
                || fromGroup > m15ElliotAlignmentBoth) {
            return;
        }

        this.destroyObjects();
        this.m15AlignmentGroup = fromGroup;
        this.showUpdateSchedule = fromShowUpdateSchedule;
        this.entryLegendEnabled = false;
        this.h1RunnerUpEnabled = false;
        this.headerHeight = 25;
        if (fromShowUpdateSchedule) {
            this.headerHeight = 45;
        }

        this.columnHeaderYDistance = this.headerHeight + 8;
        this.separatorYDistance = this.headerHeight + 25;
        this.firstGroupYDistance = this.headerHeight + 31;
        if (fromGroup == m15ElliotAlignmentAll) {
            this.sectionTitle = "(1) 全一致  isBuy 6/6・EMA 5/5";
        } else if (fromGroup == m15ElliotAlignmentAnalysisOpposite) {
            this.sectionTitle = "(2) isBuyが1足逆  isBuy 5/6・EMA 5/5";
        } else if (fromGroup == m15ElliotAlignmentEmaMismatch) {
            this.sectionTitle = "(3) EMAが1足逆/NONE  isBuy 6/6・EMA 4/5";
        } else {
            this.sectionTitle = "(4) 両方1足不一致  isBuy 5/6・EMA 4/5";
        }
    }

    /**
     * ENTRY凡例の表示有無を設定する。
     *
     * @param fromEnabled 表示する場合true。
     */
    void setEntryLegendEnabled(bool fromEnabled) {
        if (this.entryLegendEnabled == fromEnabled) {
            return;
        }

        this.destroyObjects();
        this.entryLegendEnabled = fromEnabled;
    }

    /**
     * H1次点候補パネルの表示有無を設定する。
     *
     * @param fromEnabled 表示する場合true。
     */
    void setH1RunnerUpEnabled(bool fromEnabled) {
        if (this.h1RunnerUpEnabled == fromEnabled) {
            return;
        }

        this.destroyObjects();
        this.h1RunnerUpEnabled = fromEnabled;
    }

    /**
     * Controllerが使用する更新時間足と対象バー開始時刻を保存する。
     *
     * このメソッドでは再描画や分析を開始しない。
     *
     * @param fromUpdateTimeFrame 実際の更新判定に使用する時間足。
     * @param fromUpdateBarTime 更新対象バーのサーバー開始時刻。
     */
    void setUpdateSchedule(
        ENUM_TIMEFRAMES fromUpdateTimeFrame,
        datetime fromUpdateBarTime
    ) {
        this.updateTimeFrame = fromUpdateTimeFrame;
        this.updateBarTime = fromUpdateBarTime;
    }

    /**
     * 現在生成されている一覧全体の縦幅を取得する。
     *
     * @return 一覧と補助パネルを含む縦幅。
     */
    int getRenderedHeight() {
        return this.renderedHeight;
    }

private:
    /** 行・列ごとの上段、EMA200、Fibonacciの順で保持する反映済み状態。 */
    DrawAlignedElliotAllListCellCache cellCache[];

    /** 行・列ごとに、説明文と生成に使った値を保持する。 */
    DrawAlignedElliotAllListWaveTooltipCache waveTooltipCache[];

    /** セル状態の位置計算に使用する生成済みの列数。 */
    int cellCacheColumnCount;

    /** 描画対象チャートID。 */
    long chartId;

    /** 一覧パネル専用オブジェクト名プレフィックス。 */
    string objectPrefix;

    /** パネル生成済みの場合true。 */
    bool created;

    /** 生成済みのデータ行数。 */
    int createdRowCount;

    /** 生成済みのBUY行数。 */
    int createdBuyCount;

    /** 生成済みのSELL行数。 */
    int createdSellCount;

    /** 生成済みのH1次点候補行数。 */
    int createdH1RunnerUpCount;

    /** 生成済みのH1 BUY次点候補行数。 */
    int createdH1RunnerUpBuyCount;

    /** 生成済みのH1 SELL次点候補行数。 */
    int createdH1RunnerUpSellCount;

    /** H1次点候補パネルを生成済みの場合true。 */
    bool createdH1RunnerUpPanelEnabled;

    /** 生成済み列の基準時間足。 */
    ENUM_TIMEFRAMES createdCurrentTimeFrame;

    /** 一覧の並び替え基準。 */
    ElliotListSortType sortType;

    /** GMO取引対象の判別用シンボル一覧。 */
    SymbolNameInfoAll gmoSymbolNameInfoAll;

    /** パネル配置基準の角。 */
    ENUM_BASE_CORNER corner;

    /** チャート左端からの距離。 */
    int xDistance;

    /** チャート上端からの距離。 */
    int yDistance;

    /** BUYまたはSELLの片側パネル横幅。 */
    int panelWidth;

    /** 一覧下側の補助パネル上端位置。 */
    int supplementalPanelTopOffset;

    /** 一覧と補助パネルを含む生成済み縦幅。 */
    int renderedHeight;

    /** BUYまたはSELLの片側パネル最小横幅。 */
    int minimumPanelWidth;

    /** 一覧パネルの識別タイトル。 */
    string sectionTitle;

    /** ENTRY凡例を表示する場合true。 */
    bool entryLegendEnabled;

    /** H1次点候補パネルを表示する場合true。 */
    bool h1RunnerUpEnabled;

    /** M15で表示する分類。Noneの場合は従来の一覧表示。 */
    M15ElliotAlignmentGroup m15AlignmentGroup;

    /** 共通の更新時刻行を表示する場合true。 */
    bool showUpdateSchedule;

    /** タイトル背景の高さ。 */
    int headerHeight;

    /** 列ヘッダーのY位置。 */
    int columnHeaderYDistance;

    /** 区切り線のY位置。 */
    int separatorYDistance;

    /** BUY・SELLグループ見出しのY位置。 */
    int firstGroupYDistance;

    /** グループ見出しの高さ。 */
    int groupHeight;

    /** データ行の高さ。 */
    int rowHeight;

    /** EMA200表示段の上段からの位置。 */
    int emaRowOffset;

    /** BUYとSELLパネル間の横余白。 */
    int sectionGap;

    /** パネル下余白。 */
    int bottomPadding;

    /** 表のパネル左端からの位置。 */
    int tableLeftOffset;

    /** セル左端から文字列までの余白。 */
    int cellLeftPadding;

    /** 一覧の共通列幅。 */
    int columnWidth;

    /** Fibonacci表示の時間足列右端からの余白。 */
    int fibonacciRightPadding;

    /** 一覧と下側補助パネルの間隔。 */
    int entryLegendGap;

    /** ENTRY凡例の高さ。 */
    int entryLegendHeight;

    /** ENTRY凡例タイトル背景の高さ。 */
    int entryLegendHeaderHeight;

    /** ENTRY凡例1行の高さ。 */
    int entryLegendRowHeight;

    /** H1次点候補のグループ見出し高さ。 */
    int h1RunnerUpGroupHeight;

    /** 表示フォント名。 */
    string fontName;

    /** タイトルのフォントサイズ。 */
    int titleFontSize;

    /** 本文のフォントサイズ。 */
    int bodyFontSize;

    /** パネル背景色。 */
    color panelBackgroundColor;

    /** タイトル背景色。 */
    color headerBackgroundColor;

    /** パネル枠線色。 */
    color borderColor;

    /** タイトル文字色。 */
    color titleColor;

    /** 最後に28通貨の分析が完了したタイトル文字列。 */
    string lastCompletedTitleText;

    /** 最後に28通貨の分析が完了した更新予定文字列。 */
    string lastCompletedTitleTimeText;

    /** 最後に28通貨の分析が完了した日時と実行モードの説明。 */
    string lastCompletedTitleTimeTooltip;

    /** Controllerが実際の更新判定に使用する時間足。 */
    ENUM_TIMEFRAMES updateTimeFrame;

    /** 更新対象バーのサーバー開始時刻。 */
    datetime updateBarTime;

    /** 列ヘッダー文字色。 */
    color headerColor;

    /** 通常文字色。 */
    color normalColor;

    /** 取得不能時の文字色。 */
    color mutedColor;

    /** BUY文字色。 */
    color buyColor;

    /** SELL文字色。 */
    color sellColor;

    /** H1・M5共通BUY候補のSYMBOL背景色。 */
    color overlapBuyBackgroundColor;

    /** H1・M5共通SELL候補のSYMBOL背景色。 */
    color overlapSellBackgroundColor;

    /** H1・M5共通候補のSYMBOL文字色。 */
    color overlapTextColor;

    /** エントリーREADY文字色。 */
    color entryReadyColor;

    /** エントリーNEAR文字色。 */
    color entryNearColor;

    /** エントリーSETUP文字色。 */
    color entrySetupColor;

    /** エントリーERROR文字色。 */
    color entryErrorColor;

    /**
     * 表示対象件数と分析エラー件数を集計する。
     *
     * @param fromElliotAllList 分析結果一覧。
     * @param fromDecision 完全一致判定クラス。
     * @param fromCurrentTimeFrame 表示時間足。
     * @param fromBuyCount BUY件数の格納先。
     * @param fromSellCount SELL件数の格納先。
     * @param fromErrorCount エラー件数の格納先。
     */
    void countRows(
        ElliotAllList *fromElliotAllList,
        ElliotDirectionAlignmentDecision *fromDecision,
        ENUM_TIMEFRAMES fromCurrentTimeFrame,
        int &fromBuyCount,
        int &fromSellCount,
        int &fromErrorCount
    ) {
        fromBuyCount = 0;
        fromSellCount = 0;
        fromErrorCount = 0;

        int total = fromElliotAllList.elliotAllList.Total();

        for (int i = 0; i < total; i++) {
            ElliotAll *elliotAll = fromElliotAllList.elliotAllList.At(i);

            if (!fromDecision.isReady(elliotAll, fromCurrentTimeFrame)) {
                fromErrorCount++;
                continue;
            }

            TrendAlignType alignType = this.getDisplayAlignType(
                elliotAll,
                fromDecision,
                fromCurrentTimeFrame
            );

            if (alignType == trendAlignBuy) {
                fromBuyCount++;
                continue;
            }

            if (alignType == trendAlignSell) {
                fromSellCount++;
            }
        }

        if (fromElliotAllList.targetCount > total) {
            fromErrorCount += fromElliotAllList.targetCount - total;
        }
    }

    /**
     * 共通条件と表示分類を満たした行の基準方向を取得する。
     *
     * @param fromElliotAll 分析結果。
     * @param fromDecision 共通方向判定。
     * @param fromCurrentTimeFrame 表示時間足。
     * @return 表示対象の方向。対象外はNone。
     */
    TrendAlignType getDisplayAlignType(
        ElliotAll *fromElliotAll,
        ElliotDirectionAlignmentDecision *fromDecision,
        ENUM_TIMEFRAMES fromCurrentTimeFrame
    ) {
        if (this.m15AlignmentGroup != m15ElliotAlignmentNone) {
            if (fromCurrentTimeFrame != PERIOD_M15
                    || fromDecision.getAlignmentRule()
                        != ELLIOT_DIRECTION_ALIGNMENT_RULE_M15_MN1_WITH_EMA200) {
                return trendAlignNone;
            }

            M15ElliotAlignmentDecision decision;
            M15ElliotAlignmentResult result;
            decision.evaluate(fromElliotAll, result);
            if (result.group != this.m15AlignmentGroup) {
                return trendAlignNone;
            }

            return result.alignType;
        }

        return fromDecision.getAlignType(fromElliotAll, fromCurrentTimeFrame);
    }

    /**
     * 指定件数の一覧パネルを生成する。
     *
     * @param fromBuyCount BUY行数。
     * @param fromSellCount SELL行数。
     * @param fromCurrentTimeFrame 表示時間足。
     * @param fromDisplayTimeFrames 表示対象時間足一覧。
     * @param fromH1RunnerUpPanelEnabled H1次点候補を表示する場合true。
     * @param fromH1RunnerUpBuyCount H1 BUY次点候補行数。
     * @param fromH1RunnerUpSellCount H1 SELL次点候補行数。
     * @return 生成に成功した場合true。
     */
    bool create(
        int fromBuyCount,
        int fromSellCount,
        ENUM_TIMEFRAMES fromCurrentTimeFrame,
        const ENUM_TIMEFRAMES &fromDisplayTimeFrames[],
        bool fromH1RunnerUpPanelEnabled,
        int fromH1RunnerUpBuyCount,
        int fromH1RunnerUpSellCount
    ) {
        this.destroyObjects();

        int timeFrameCount = ArraySize(fromDisplayTimeFrames);
        int columnCount = timeFrameCount
            + drawAlignedElliotAllListColumnTimeFrameStart;
        int rowCount = fromBuyCount + fromSellCount;
        int h1RunnerUpCount = fromH1RunnerUpBuyCount
            + fromH1RunnerUpSellCount;

        int cellCacheCount = rowCount * columnCount * 3;
        if (ArrayResize(this.cellCache, cellCacheCount) != cellCacheCount) {
            this.destroyObjects();

            return false;
        }

        this.cellCacheColumnCount = columnCount;
        for (int i = 0; i < cellCacheCount; i++) {
            this.cellCache[i].reset();
        }

        int tooltipCacheCount = rowCount * columnCount;
        if (ArrayResize(this.waveTooltipCache, tooltipCacheCount) != tooltipCacheCount) {
            this.destroyObjects();

            return false;
        }

        for (int i = 0; i < tooltipCacheCount; i++) {
            this.waveTooltipCache[i].reset();
        }

        this.configureColumnWidth(timeFrameCount);
        this.panelWidth = this.calculatePanelWidth(
            fromCurrentTimeFrame,
            timeFrameCount
        );

        int maximumRowCount = fromBuyCount;

        if (fromSellCount > maximumRowCount) {
            maximumRowCount = fromSellCount;
        }

        if (maximumRowCount == 0) {
            maximumRowCount = 1;
        }

        int panelHeight = this.firstGroupYDistance
            + this.groupHeight
            + (maximumRowCount * this.rowHeight)
            + this.bottomPadding;
        bool isEmptyM15Group = this.m15AlignmentGroup != m15ElliotAlignmentNone
            && rowCount == 0;
        if (isEmptyM15Group) {
            panelHeight = this.headerHeight + 2;
        }

        int combinedPanelWidth = this.getCombinedPanelWidth();
        int sellPanelLeftOffset = this.getDirectionPanelLeftOffset(
            trendAlignSell
        );
        this.supplementalPanelTopOffset = panelHeight
            + this.entryLegendGap;
        this.renderedHeight = panelHeight;

        if (fromH1RunnerUpPanelEnabled) {
            int maximumRunnerUpRowCount = fromH1RunnerUpBuyCount;

            if (fromH1RunnerUpSellCount > maximumRunnerUpRowCount) {
                maximumRunnerUpRowCount = fromH1RunnerUpSellCount;
            }

            if (maximumRunnerUpRowCount == 0) {
                maximumRunnerUpRowCount = 1;
            }

            int runnerUpPanelHeight = this.headerHeight
                + 8
                + this.h1RunnerUpGroupHeight
                + (maximumRunnerUpRowCount * this.entryLegendRowHeight)
                + this.bottomPadding;
            this.renderedHeight = this.supplementalPanelTopOffset
                + runnerUpPanelHeight;
        } else if (this.entryLegendEnabled) {
            this.renderedHeight = this.supplementalPanelTopOffset
                + this.entryLegendHeight;
        }

        if (!this.createRectangle(
            this.objectPrefix + "PanelBuy",
            this.xDistance,
            this.yDistance,
            this.panelWidth,
            panelHeight,
            this.panelBackgroundColor,
            this.borderColor,
            0
        )) {
            this.destroyObjects();
            return false;
        }

        if (!this.createRectangle(
            this.objectPrefix + "PanelSell",
            this.xDistance + sellPanelLeftOffset,
            this.yDistance,
            this.panelWidth,
            panelHeight,
            this.panelBackgroundColor,
            this.borderColor,
            0
        )) {
            this.destroyObjects();
            return false;
        }

        if (!this.createRectangle(
            this.objectPrefix + "TitleBackground",
            this.xDistance + 1,
            this.yDistance + 1,
            combinedPanelWidth - 2,
            this.headerHeight,
            this.headerBackgroundColor,
            this.headerBackgroundColor,
            1
        )) {
            this.destroyObjects();
            return false;
        }

        if (!this.createLabel(
            this.objectPrefix + "Title",
            14,
            5,
            this.titleFontSize,
            this.titleColor,
            this.getTitlePrefix()
        )) {
            this.destroyObjects();
            return false;
        }

        if (this.showUpdateSchedule && !this.createLabel(
            this.objectPrefix + "TitleTime",
            14,
            23,
            this.bodyFontSize,
            this.headerColor,
            this.getUpdateScheduleText(
                TimeUtil::convertTimeFrameToString(fromCurrentTimeFrame),
                0
            )
        )) {
            this.destroyObjects();
            return false;
        }

        if (this.m15AlignmentGroup != m15ElliotAlignmentNone
                && this.showUpdateSchedule
                && !this.createLabel(
                    this.objectPrefix + "M15Legend",
                    sellPanelLeftOffset + 14,
                    23,
                    this.bodyFontSize,
                    this.headerColor,
                    "基準=isBuy多数派 / 上:波動 下:EMA / *=逆 NONE=方向なし -=対象外"
                )) {
            this.destroyObjects();

            return false;
        }

        if (!isEmptyM15Group && !this.createDirectionPanel(
            trendAlignBuy,
            0,
            fromBuyCount,
            fromBuyCount,
            fromCurrentTimeFrame,
            fromDisplayTimeFrames,
            columnCount,
            panelHeight
        )) {
            this.destroyObjects();
            return false;
        }

        if (!isEmptyM15Group && !this.createDirectionPanel(
            trendAlignSell,
            fromBuyCount,
            fromSellCount,
            fromBuyCount,
            fromCurrentTimeFrame,
            fromDisplayTimeFrames,
            columnCount,
            panelHeight
        )) {
            this.destroyObjects();
            return false;
        }

        if (fromH1RunnerUpPanelEnabled) {
            if (!this.createH1RunnerUpPanel(
                fromH1RunnerUpBuyCount,
                fromH1RunnerUpSellCount
            )) {
                this.destroyObjects();
                return false;
            }
        } else if (this.entryLegendEnabled) {
            if (!this.createEntryLegend(fromCurrentTimeFrame)) {
                this.destroyObjects();
                return false;
            }
        }

        this.createdRowCount = rowCount;
        this.createdBuyCount = fromBuyCount;
        this.createdSellCount = fromSellCount;
        this.createdH1RunnerUpCount = h1RunnerUpCount;
        this.createdH1RunnerUpBuyCount = fromH1RunnerUpBuyCount;
        this.createdH1RunnerUpSellCount = fromH1RunnerUpSellCount;
        this.createdH1RunnerUpPanelEnabled = fromH1RunnerUpPanelEnabled;
        this.createdCurrentTimeFrame = fromCurrentTimeFrame;
        this.created = true;

        return true;
    }

    /**
     * BUYまたはSELLの片側一覧パネルを生成する。
     *
     * @param fromAlignType 描画する方向。
     * @param fromStartRowIndex グローバル行の開始番号。
     * @param fromRowCount 対象方向の行数。
     * @param fromBuyCount BUY行数。
     * @param fromCurrentTimeFrame 表示時間足。
     * @param fromDisplayTimeFrames 表示対象時間足一覧。
     * @param fromColumnCount 列数。
     * @param fromPanelHeight パネル高さ。
     * @return 生成に成功した場合true。
     */
    bool createDirectionPanel(
        TrendAlignType fromAlignType,
        int fromStartRowIndex,
        int fromRowCount,
        int fromBuyCount,
        ENUM_TIMEFRAMES fromCurrentTimeFrame,
        const ENUM_TIMEFRAMES &fromDisplayTimeFrames[],
        int fromColumnCount,
        int fromPanelHeight
    ) {
        int panelLeftOffset = this.getDirectionPanelLeftOffset(fromAlignType);
        string directionSuffix = this.getDirectionObjectSuffix(fromAlignType);

        for (int i = 0; i < fromColumnCount; i++) {
            if (!this.createLabel(
                this.getHeaderObjectName(fromAlignType, i),
                panelLeftOffset + this.getColumnLeftOffset(i),
                this.columnHeaderYDistance,
                this.bodyFontSize,
                this.headerColor,
                this.getHeaderText(
                    i,
                    fromCurrentTimeFrame,
                    fromDisplayTimeFrames
                )
            )) {
                return false;
            }
        }

        if (!this.createRectangle(
            this.objectPrefix + "Separator" + directionSuffix,
            this.xDistance + panelLeftOffset + this.tableLeftOffset,
            this.yDistance + this.separatorYDistance,
            this.panelWidth - (this.tableLeftOffset * 2),
            1,
            this.borderColor,
            this.borderColor,
            1
        )) {
            return false;
        }

        int verticalStartOffset = this.columnHeaderYDistance - 4;
        int verticalHeight = fromPanelHeight
            - verticalStartOffset
            - this.bottomPadding;

        for (int i = 1; i < fromColumnCount; i++) {
            int verticalXDistance = this.xDistance
                + panelLeftOffset
                + this.getColumnLeftOffset(i)
                - this.cellLeftPadding;

            if (!this.createRectangle(
                this.objectPrefix + "ColumnSeparator" + directionSuffix
                    + "_" + IntegerToString(i),
                verticalXDistance,
                this.yDistance + verticalStartOffset,
                1,
                verticalHeight,
                this.borderColor,
                this.borderColor,
                1
            )) {
                return false;
            }
        }

        string groupObjectName = this.objectPrefix + "GroupBuy";
        string groupText = StringFormat("BUY  %d", fromRowCount);
        color groupColor = this.buyColor;

        if (fromAlignType == trendAlignSell) {
            groupObjectName = this.objectPrefix + "GroupSell";
            groupText = StringFormat("SELL  %d", fromRowCount);
            groupColor = this.sellColor;
        }

        if (!this.createLabel(
            groupObjectName,
            panelLeftOffset + 14,
            this.firstGroupYDistance,
            this.bodyFontSize,
            groupColor,
            groupText
        )) {
            return false;
        }

        if (fromRowCount == 0
                && !this.createLabel(
                    this.objectPrefix + "Empty" + directionSuffix,
                    panelLeftOffset + this.getColumnLeftOffset(0),
                    this.firstGroupYDistance + this.groupHeight,
                    this.bodyFontSize,
                    this.mutedColor,
                    "候補なし"
                )) {
            return false;
        }

        for (int i = 0; i < fromRowCount; i++) {
            int rowIndex = fromStartRowIndex + i;
            int rowYDistance = this.getRowYDistance(
                rowIndex,
                fromBuyCount
            );

            if (!this.createRectangle(
                this.getSymbolCellBackgroundObjectName(rowIndex),
                this.xDistance
                    + panelLeftOffset
                    + this.tableLeftOffset
                    + 2,
                this.yDistance + rowYDistance - 2,
                this.columnWidth - 4,
                this.rowHeight - 4,
                this.panelBackgroundColor,
                this.panelBackgroundColor,
                1
            )) {
                return false;
            }

            for (int j = 0; j < fromColumnCount; j++) {
                if (!this.createLabel(
                    this.getCellObjectName(rowIndex, j),
                    panelLeftOffset + this.getColumnLeftOffset(j),
                    rowYDistance,
                    this.bodyFontSize,
                    this.normalColor,
                    "-"
                )) {
                    return false;
                }

                if (!this.createLabel(
                    this.getEmaCellObjectName(rowIndex, j),
                    panelLeftOffset + this.getColumnLeftOffset(j),
                    rowYDistance + this.emaRowOffset,
                    this.bodyFontSize,
                    this.mutedColor,
                    "-"
                )) {
                    return false;
                }

                if (j >= drawAlignedElliotAllListColumnTimeFrameStart
                        && !this.createLabel(
                            this.getFibonacciCellObjectName(rowIndex, j),
                            panelLeftOffset
                                + this.getColumnLeftOffset(j)
                                + this.columnWidth
                                - this.fibonacciRightPadding,
                            rowYDistance + this.emaRowOffset,
                            this.bodyFontSize - 1,
                            this.headerColor,
                            " ",
                            ANCHOR_RIGHT_UPPER
                        )) {
                    return false;
                }
            }

            if (i < fromRowCount - 1
                    && !this.createRectangle(
                        this.objectPrefix + "RowSeparator_"
                            + IntegerToString(rowIndex),
                        this.xDistance
                            + panelLeftOffset
                            + this.tableLeftOffset,
                        this.yDistance
                            + rowYDistance
                            + this.rowHeight
                            - 3,
                        this.panelWidth - (this.tableLeftOffset * 2),
                        1,
                        this.borderColor,
                        this.borderColor,
                        1
                    )) {
                return false;
            }
        }

        return true;
    }

    /**
     * 一覧下側へENTRY優先度またはD1条件ランクの凡例を生成する。
     *
     * @param fromCurrentTimeFrame 表示時間足。
     * @return 生成に成功した場合true。
     */
    bool createEntryLegend(ENUM_TIMEFRAMES fromCurrentTimeFrame) {
        int legendLeftOffset = 0;
        int legendTopOffset = this.supplementalPanelTopOffset;
        int legendWidth = this.getCombinedPanelWidth();
        string legendTitle = "ENTRY 判定";
        string legendTexts[] = {
            "READY 主要条件成立",
            "NEAR あと1条件",
            "SETUP 複数条件待ち",
            "ALIGN 1/3波待ち",
            "ERROR データ不足"
        };
        color legendColors[] = {
            this.entryReadyColor,
            this.entryNearColor,
            this.entrySetupColor,
            this.mutedColor,
            this.entryErrorColor
        };

        if (this.sortType == ELLIOT_LIST_SORT_D1_ELLIOT_EMA
                && fromCurrentTimeFrame == PERIOD_D1) {
            legendTitle = "D1 条件ランク";
            legendTexts[0] = "D1-S W1+MN1+W1EMA";
            legendTexts[1] = "D1-A W1+(MN1|W1EMA)";
            legendTexts[2] = "D1-B W1のみ";
            legendTexts[3] = "D1-NG W1不一致";
            legendTexts[4] = "D1-ERR データ不足";
            legendColors[0] = this.entryReadyColor;
            legendColors[1] = this.entryNearColor;
            legendColors[2] = this.entrySetupColor;
            legendColors[3] = this.entryErrorColor;
            legendColors[4] = this.entryErrorColor;
        } else if (this.sortType == ELLIOT_LIST_SORT_H1_D1_ENTRY
                && fromCurrentTimeFrame == PERIOD_H1) {
            legendTitle = "H1 SORT: D1条件 → H1 ENTRY";
            legendTexts[0] = "D1-S W1+MN1+W1EMA";
            legendTexts[1] = "D1-A W1+(MN1|W1EMA)";
            legendTexts[2] = "D1-B W1のみ";
            legendTexts[3] = "D1-NG/ERR W1不一致/データ不足";
            legendTexts[4] = "ENTRY READY→NEAR→SETUP→ALIGN→ERROR";
            legendColors[0] = this.entryReadyColor;
            legendColors[1] = this.entryNearColor;
            legendColors[2] = this.entrySetupColor;
            legendColors[3] = this.entryErrorColor;
            legendColors[4] = this.normalColor;
        }

        if (!this.createRectangle(
            this.objectPrefix + "EntryLegendPanel",
            this.xDistance + legendLeftOffset,
            this.yDistance + legendTopOffset,
            legendWidth,
            this.entryLegendHeight,
            this.panelBackgroundColor,
            this.borderColor,
            0
        )) {
            return false;
        }

        if (!this.createRectangle(
            this.objectPrefix + "EntryLegendTitleBackground",
            this.xDistance + legendLeftOffset + 1,
            this.yDistance + legendTopOffset + 1,
            legendWidth - 2,
            this.entryLegendHeaderHeight,
            this.headerBackgroundColor,
            this.headerBackgroundColor,
            1
        )) {
            return false;
        }

        if (!this.createLabel(
            this.objectPrefix + "EntryLegendTitle",
            legendLeftOffset + 12,
            legendTopOffset + 5,
            this.titleFontSize,
            this.titleColor,
            legendTitle
        )) {
            return false;
        }

        int legendCount = ArraySize(legendTexts);
        int legendColumnWidth = legendWidth / legendCount;

        for (int i = 0; i < legendCount; i++) {
            if (!this.createLabel(
                this.objectPrefix + "EntryLegend_" + IntegerToString(i),
                legendLeftOffset + 12 + (i * legendColumnWidth),
                legendTopOffset
                    + this.entryLegendHeaderHeight
                    + 8,
                this.bodyFontSize,
                legendColors[i],
                legendTexts[i]
            )) {
                return false;
            }
        }

        return true;
    }

    /**
     * 一覧下側へH1方向一致の次点候補パネルを生成する。
     *
     * @param fromBuyCount BUY次点候補行数。
     * @param fromSellCount SELL次点候補行数。
     * @return 生成に成功した場合true。
     */
    bool createH1RunnerUpPanel(int fromBuyCount, int fromSellCount) {
        int panelTopOffset = this.supplementalPanelTopOffset;
        int firstGroupTopOffset = this.headerHeight + 8;
        int maximumRowCount = fromBuyCount;

        if (fromSellCount > maximumRowCount) {
            maximumRowCount = fromSellCount;
        }

        if (maximumRowCount == 0) {
            maximumRowCount = 1;
        }

        int panelHeight = firstGroupTopOffset
            + this.h1RunnerUpGroupHeight
            + (maximumRowCount * this.entryLegendRowHeight)
            + this.bottomPadding;
        int combinedPanelWidth = this.getCombinedPanelWidth();
        int sellPanelLeftOffset = this.getDirectionPanelLeftOffset(
            trendAlignSell
        );

        if (!this.createRectangle(
            this.objectPrefix + "H1RunnerUpPanelBuy",
            this.xDistance,
            this.yDistance + panelTopOffset,
            this.panelWidth,
            panelHeight,
            this.panelBackgroundColor,
            this.borderColor,
            0
        )) {
            return false;
        }

        if (!this.createRectangle(
            this.objectPrefix + "H1RunnerUpPanelSell",
            this.xDistance + sellPanelLeftOffset,
            this.yDistance + panelTopOffset,
            this.panelWidth,
            panelHeight,
            this.panelBackgroundColor,
            this.borderColor,
            0
        )) {
            return false;
        }

        if (!this.createRectangle(
            this.objectPrefix + "H1RunnerUpTitleBackground",
            this.xDistance + 1,
            this.yDistance + panelTopOffset + 1,
            combinedPanelWidth - 2,
            this.headerHeight,
            this.headerBackgroundColor,
            this.headerBackgroundColor,
            1
        )) {
            return false;
        }

        if (!this.createLabel(
            this.objectPrefix + "H1RunnerUpTitle",
            12,
            panelTopOffset + 5,
            this.titleFontSize,
            this.titleColor,
            "NEXT H1"
        )) {
            return false;
        }

        if (!this.createLabel(
            this.objectPrefix + "H1RunnerUpGroupBuy",
            12,
            panelTopOffset + firstGroupTopOffset,
            this.bodyFontSize,
            this.buyColor,
            "BUY 0"
        )) {
            return false;
        }

        if (!this.createLabel(
            this.objectPrefix + "H1RunnerUpGroupSell",
            sellPanelLeftOffset + 12,
            panelTopOffset + firstGroupTopOffset,
            this.bodyFontSize,
            this.sellColor,
            "SELL 0"
        )) {
            return false;
        }

        if (fromBuyCount == 0
                && !this.createLabel(
                    this.objectPrefix + "H1RunnerUpEmptyBuy",
                    12,
                    panelTopOffset
                        + firstGroupTopOffset
                        + this.h1RunnerUpGroupHeight,
                    this.bodyFontSize,
                    this.mutedColor,
                    "候補なし"
                )) {
            return false;
        }

        if (fromSellCount == 0
                && !this.createLabel(
                    this.objectPrefix + "H1RunnerUpEmptySell",
                    sellPanelLeftOffset + 12,
                    panelTopOffset
                        + firstGroupTopOffset
                        + this.h1RunnerUpGroupHeight,
                    this.bodyFontSize,
                    this.mutedColor,
                    "候補なし"
                )) {
            return false;
        }

        int runnerUpCount = fromBuyCount + fromSellCount;

        for (int i = 0; i < runnerUpCount; i++) {
            int rowPanelLeftOffset = 0;

            if (i >= fromBuyCount) {
                rowPanelLeftOffset = sellPanelLeftOffset;
            }

            if (!this.createLabel(
                this.getH1RunnerUpRowObjectName(i),
                rowPanelLeftOffset + 12,
                panelTopOffset + this.getH1RunnerUpRowTopOffset(
                    i,
                    fromBuyCount
                ),
                this.bodyFontSize,
                this.mutedColor,
                "-"
            )) {
                return false;
            }
        }

        return true;
    }

    /**
     * H1方向一致の次点候補をBUY、SELL、未達条件の順に抽出する。
     *
     * 同一方向かつ同一未達条件の候補は元一覧の順序を維持する。
     *
     * @param fromElliotAllList 分析結果一覧。
     * @param fromDecision H1次点候補判定クラス。
     * @param fromCurrentTimeFrame 表示時間足。
     * @param fromDisplayIndexes 表示用インデックスの格納先。
     * @param fromRunnerUpResults 次点候補判定結果の格納先。
     * @param fromBuyCount BUY候補件数の格納先。
     * @param fromSellCount SELL候補件数の格納先。
     * @return 次点候補件数。
     */
    int buildH1RunnerUpOrder(
        ElliotAllList *fromElliotAllList,
        ElliotDirectionAlignmentDecision *fromDecision,
        ENUM_TIMEFRAMES fromCurrentTimeFrame,
        int &fromDisplayIndexes[],
        H1ElliotAlignmentRunnerUpResult &fromRunnerUpResults[],
        int &fromBuyCount,
        int &fromSellCount
    ) {
        ArrayResize(fromDisplayIndexes, 0);
        ArrayResize(fromRunnerUpResults, 0);
        fromBuyCount = 0;
        fromSellCount = 0;

        if (fromElliotAllList == NULL || fromDecision == NULL) {
            return 0;
        }

        int total = fromElliotAllList.elliotAllList.Total();

        if (ArrayResize(fromDisplayIndexes, total) != total
                || ArrayResize(fromRunnerUpResults, total) != total) {
            ArrayResize(fromDisplayIndexes, 0);
            ArrayResize(fromRunnerUpResults, 0);

            return 0;
        }

        int displayCount = 0;

        for (int i = 0; i < total; i++) {
            ElliotAll *elliotAll = fromElliotAllList.elliotAllList.At(i);
            H1ElliotAlignmentRunnerUpResult runnerUpResult;

            if (!fromDecision.getH1RunnerUpResult(
                elliotAll,
                fromCurrentTimeFrame,
                runnerUpResult
            ) || !runnerUpResult.isRunnerUp) {
                continue;
            }

            if (runnerUpResult.alignType == trendAlignBuy) {
                fromBuyCount++;
            } else if (runnerUpResult.alignType == trendAlignSell) {
                fromSellCount++;
            } else {
                continue;
            }

            fromDisplayIndexes[displayCount] = i;
            fromRunnerUpResults[displayCount] = runnerUpResult;
            displayCount++;
        }

        ArrayResize(fromDisplayIndexes, displayCount);
        ArrayResize(fromRunnerUpResults, displayCount);

        this.sortH1RunnerUpOrder(fromDisplayIndexes, fromRunnerUpResults);

        return displayCount;
    }

    /**
     * H1次点候補をBUY、SELL、未達条件の順に安定ソートする。
     *
     * @param fromDisplayIndexes 表示用インデックス。
     * @param fromRunnerUpResults インデックスと対応する次点候補判定結果。
     */
    void sortH1RunnerUpOrder(
        int &fromDisplayIndexes[],
        H1ElliotAlignmentRunnerUpResult &fromRunnerUpResults[]
    ) {
        int displayCount = ArraySize(fromDisplayIndexes);

        if (displayCount != ArraySize(fromRunnerUpResults)) {
            return;
        }

        for (int i = 1; i < displayCount; i++) {
            int currentIndex = fromDisplayIndexes[i];
            H1ElliotAlignmentRunnerUpResult currentResult =
                fromRunnerUpResults[i];
            int j = i - 1;

            while (j >= 0
                    && this.shouldShiftH1RunnerUpResult(
                        currentResult,
                        fromRunnerUpResults[j]
                    )) {
                fromDisplayIndexes[j + 1] = fromDisplayIndexes[j];
                fromRunnerUpResults[j + 1] = fromRunnerUpResults[j];
                j--;
            }

            fromDisplayIndexes[j + 1] = currentIndex;
            fromRunnerUpResults[j + 1] = currentResult;
        }
    }

    /**
     * 現在のH1次点候補を比較対象より前へ移動するか判定する。
     *
     * @param fromCurrentResult 現在の次点候補判定結果。
     * @param fromPreviousResult 比較対象の次点候補判定結果。
     * @return 現在結果を前へ移動する場合true。
     */
    bool shouldShiftH1RunnerUpResult(
        H1ElliotAlignmentRunnerUpResult &fromCurrentResult,
        H1ElliotAlignmentRunnerUpResult &fromPreviousResult
    ) {
        int currentDirectionOrder = this.getH1RunnerUpDirectionOrder(
            fromCurrentResult.alignType
        );
        int previousDirectionOrder = this.getH1RunnerUpDirectionOrder(
            fromPreviousResult.alignType
        );

        if (currentDirectionOrder != previousDirectionOrder) {
            return currentDirectionOrder < previousDirectionOrder;
        }

        if (fromCurrentResult.missingCondition
                != fromPreviousResult.missingCondition) {
            return (int)fromCurrentResult.missingCondition
                < (int)fromPreviousResult.missingCondition;
        }

        return false;
    }

    /**
     * H1次点候補の方向表示順を取得する。
     *
     * @param fromAlignType 次点候補の方向。
     * @return BUYは0、SELLは1、それ以外は2。
     */
    int getH1RunnerUpDirectionOrder(TrendAlignType fromAlignType) {
        if (fromAlignType == trendAlignBuy) {
            return 0;
        }

        if (fromAlignType == trendAlignSell) {
            return 1;
        }

        return 2;
    }

    /**
     * H1方向一致の次点候補パネルを更新する。
     *
     * @param fromElliotAllList 分析結果一覧。
     * @param fromDisplayIndexes 表示用インデックス。
     * @param fromRunnerUpResults 次点候補判定結果。
     * @param fromBuyCount BUY候補件数。
     * @param fromSellCount SELL候補件数。
     */
    void drawH1RunnerUpRows(
        ElliotAllList *fromElliotAllList,
        const int &fromDisplayIndexes[],
        H1ElliotAlignmentRunnerUpResult &fromRunnerUpResults[],
        int fromBuyCount,
        int fromSellCount
    ) {
        if (fromElliotAllList == NULL) {
            return;
        }

        int displayCount = ArraySize(fromDisplayIndexes);

        if (displayCount != ArraySize(fromRunnerUpResults)
                || displayCount != fromBuyCount + fromSellCount) {
            return;
        }

        ObjectSetString(
            this.chartId,
            this.objectPrefix + "H1RunnerUpTitle",
            OBJPROP_TEXT,
            StringFormat("NEXT H1 4/5  B%d / S%d", fromBuyCount, fromSellCount)
        );
        ObjectSetString(
            this.chartId,
            this.objectPrefix + "H1RunnerUpGroupBuy",
            OBJPROP_TEXT,
            StringFormat("BUY  %d", fromBuyCount)
        );
        ObjectSetString(
            this.chartId,
            this.objectPrefix + "H1RunnerUpGroupSell",
            OBJPROP_TEXT,
            StringFormat("SELL  %d", fromSellCount)
        );

        for (int i = 0; i < displayCount; i++) {
            ElliotAll *elliotAll = fromElliotAllList.elliotAllList.At(
                fromDisplayIndexes[i]
            );
            string symbolText = "-";

            if (elliotAll != NULL) {
                symbolText = this.getSymbolText(
                    elliotAll.marketContext.symbolName
                );
            }

            string missingText = this.getH1RunnerUpMissingConditionText(
                (int)fromRunnerUpResults[i].missingCondition
            );
            string rowText = symbolText + "  WAIT " + missingText;
            string objectName = this.getH1RunnerUpRowObjectName(i);
            color rowColor = this.getAlignColor(
                fromRunnerUpResults[i].alignType
            );
            int rowPanelLeftOffset = 0;

            if (i >= fromBuyCount) {
                rowPanelLeftOffset = this.getDirectionPanelLeftOffset(
                    trendAlignSell
                );
            }

            ObjectSetString(
                this.chartId,
                objectName,
                OBJPROP_TEXT,
                rowText
            );
            ObjectSetString(
                this.chartId,
                objectName,
                OBJPROP_TOOLTIP,
                rowText
            );
            ObjectSetInteger(
                this.chartId,
                objectName,
                OBJPROP_COLOR,
                rowColor
            );
            ObjectSetInteger(
                this.chartId,
                objectName,
                OBJPROP_XDISTANCE,
                this.xDistance + rowPanelLeftOffset + 12
            );
            ObjectSetInteger(
                this.chartId,
                objectName,
                OBJPROP_YDISTANCE,
                this.yDistance
                    + this.supplementalPanelTopOffset
                    + this.getH1RunnerUpRowTopOffset(
                        i,
                        fromBuyCount
                    )
            );
        }
    }

    /**
     * H1次点候補の未達条件表示を取得する。
     *
     * @param fromMissingCondition 未達条件。
     * @return H1、H4、D1、W1またはMN1|W1EMA。
     */
    string getH1RunnerUpMissingConditionText(int fromMissingCondition) {
        if (fromMissingCondition == h1ElliotAlignmentMissingH1) {
            return "H1";
        }

        if (fromMissingCondition == h1ElliotAlignmentMissingH4) {
            return "H4";
        }

        if (fromMissingCondition == h1ElliotAlignmentMissingD1) {
            return "D1";
        }

        if (fromMissingCondition == h1ElliotAlignmentMissingW1) {
            return "W1";
        }

        if (fromMissingCondition
                == h1ElliotAlignmentMissingMn1OrW1Ema200) {
            return "MN1|W1EMA";
        }

        return "-";
    }

    /**
     * H1次点候補行の位置を取得する。
     *
     * @param fromRowIndex 表示行番号。
     * @param fromBuyCount BUY候補件数。
     * @return パネル上端からの位置。
     */
    int getH1RunnerUpRowTopOffset(int fromRowIndex, int fromBuyCount) {
        int firstGroupTopOffset = this.headerHeight + 8;
        int localRowIndex = fromRowIndex;

        if (fromRowIndex >= fromBuyCount) {
            localRowIndex = fromRowIndex - fromBuyCount;
        }

        return firstGroupTopOffset
            + this.h1RunnerUpGroupHeight
            + (localRowIndex * this.entryLegendRowHeight);
    }

    /**
     * 指定方向の一致結果を選択された優先順で描画する。
     *
     * @param fromElliotAllList 分析結果一覧。
     * @param fromDecision 完全一致判定クラス。
     * @param fromCurrentTimeFrame 表示時間足。
     * @param fromDisplayTimeFrames 表示対象時間足一覧。
     * @param fromOverlapDecision 重複確認先の完全一致判定クラス。
     * @param fromOverlapTimeFrame 重複確認先の表示時間足。
     * @param fromAlignType 描画する方向。
     * @param fromStartRowIndex 描画開始行番号。
     */
    void drawRows(
        ElliotAllList *fromElliotAllList,
        ElliotDirectionAlignmentDecision *fromDecision,
        ENUM_TIMEFRAMES fromCurrentTimeFrame,
        const ENUM_TIMEFRAMES &fromDisplayTimeFrames[],
        ElliotDirectionAlignmentDecision *fromOverlapDecision,
        ENUM_TIMEFRAMES fromOverlapTimeFrame,
        TrendAlignType fromAlignType,
        int fromStartRowIndex
    ) {
        int displayIndexes[];
        Mtf3In3EntryPriorityResult priorityResults[];
        D1ElliotEmaSortResult d1SortResults[];
        H1D1EntrySortResult h1D1SortResults[];
        M15ElliotEmaSortResult m15SortResults[];
        int displayCount = this.buildDisplayOrder(
            fromElliotAllList,
            fromDecision,
            fromCurrentTimeFrame,
            fromAlignType,
            displayIndexes,
            priorityResults,
            d1SortResults,
            h1D1SortResults,
            m15SortResults
        );

        bool m15AlignmentGroupingEnabled = fromCurrentTimeFrame == PERIOD_M15
            && (fromDecision.getAlignmentRule()
                    == ELLIOT_DIRECTION_ALIGNMENT_RULE_M15_W1_WITH_EMA200
                || this.m15AlignmentGroup != m15ElliotAlignmentNone);

        for (int i = 0; i < displayCount; i++) {
            ElliotAll *elliotAll =
                fromElliotAllList.elliotAllList.At(displayIndexes[i]);

            this.drawRow(
                fromStartRowIndex + i,
                elliotAll,
                fromCurrentTimeFrame,
                fromDisplayTimeFrames,
                fromOverlapDecision,
                fromOverlapTimeFrame,
                fromAlignType,
                priorityResults[i],
                d1SortResults[i],
                h1D1SortResults[i],
                m15AlignmentGroupingEnabled
            );
        }
    }

    /**
     * 指定方向の表示対象を抽出して選択された優先順へ並べる。
     *
     * 元のElliotAllListは変更せず、表示用インデックスと優先度結果だけを
     * 安定ソートする。
     *
     * @param fromElliotAllList 分析結果一覧。
     * @param fromDecision 完全一致判定クラス。
     * @param fromCurrentTimeFrame 表示時間足。
     * @param fromAlignType 抽出する方向。
     * @param fromDisplayIndexes 表示用インデックスの格納先。
     * @param fromPriorityResults 優先度判定結果の格納先。
     * @param fromD1SortResults D1 Elliott・EMA200ソート結果の格納先。
     * @param fromH1D1SortResults H1用D1環境・ENTRYソート結果の格納先。
     * @param fromM15SortResults M15 Elliott・EMA200ソート結果の格納先。
     * @return 表示対象件数。
     */
    int buildDisplayOrder(
        ElliotAllList *fromElliotAllList,
        ElliotDirectionAlignmentDecision *fromDecision,
        ENUM_TIMEFRAMES fromCurrentTimeFrame,
        TrendAlignType fromAlignType,
        int &fromDisplayIndexes[],
        Mtf3In3EntryPriorityResult &fromPriorityResults[],
        D1ElliotEmaSortResult &fromD1SortResults[],
        H1D1EntrySortResult &fromH1D1SortResults[],
        M15ElliotEmaSortResult &fromM15SortResults[]
    ) {
        ArrayResize(fromDisplayIndexes, 0);
        ArrayResize(fromPriorityResults, 0);
        ArrayResize(fromD1SortResults, 0);
        ArrayResize(fromH1D1SortResults, 0);
        ArrayResize(fromM15SortResults, 0);

        int total = fromElliotAllList.elliotAllList.Total();

        if (ArrayResize(fromDisplayIndexes, total) != total
                || ArrayResize(fromPriorityResults, total) != total
                || ArrayResize(fromD1SortResults, total) != total
                || ArrayResize(fromH1D1SortResults, total) != total
                || ArrayResize(fromM15SortResults, total) != total) {
            ArrayResize(fromDisplayIndexes, 0);
            ArrayResize(fromPriorityResults, 0);
            ArrayResize(fromD1SortResults, 0);
            ArrayResize(fromH1D1SortResults, 0);
            ArrayResize(fromM15SortResults, 0);

            return 0;
        }

        Mtf3In3EntryPriorityDecision priorityDecision;
        D1ElliotEmaSortDecision d1SortDecision;
        H1D1EntrySortDecision h1D1SortDecision;
        M15ElliotEmaSortDecision m15SortDecision;
        int displayCount = 0;

        for (int i = 0; i < total; i++) {
            ElliotAll *elliotAll = fromElliotAllList.elliotAllList.At(i);

            if (!fromDecision.isReady(elliotAll, fromCurrentTimeFrame)) {
                continue;
            }

            TrendAlignType alignType = this.getDisplayAlignType(
                elliotAll,
                fromDecision,
                fromCurrentTimeFrame
            );

            if (alignType != fromAlignType) {
                continue;
            }

            Mtf3In3EntryPriorityResult priorityResult;
            priorityResult.reset();
            ENUM_TIMEFRAMES priorityTimeFrame =
                this.getEntryPriorityTimeFrame(
                    elliotAll,
                    fromDecision,
                    fromCurrentTimeFrame
                );
            priorityDecision.evaluate(
                elliotAll,
                priorityTimeFrame,
                priorityResult
            );

            D1ElliotEmaSortResult d1SortResult;
            d1SortResult.reset();
            H1D1EntrySortResult h1D1SortResult;
            h1D1SortResult.reset();
            M15ElliotEmaSortResult m15SortResult;
            m15SortResult.reset();

            if ((this.sortType == ELLIOT_LIST_SORT_D1_ELLIOT_EMA
                        && fromCurrentTimeFrame == PERIOD_D1)
                    || (this.sortType == ELLIOT_LIST_SORT_H1_D1_ENTRY
                        && fromCurrentTimeFrame == PERIOD_H1)) {
                d1SortDecision.evaluate(elliotAll, d1SortResult);
            }

            if (this.sortType == ELLIOT_LIST_SORT_H1_D1_ENTRY
                    && fromCurrentTimeFrame == PERIOD_H1) {
                h1D1SortDecision.evaluate(
                    d1SortResult,
                    priorityTimeFrame,
                    priorityResult,
                    h1D1SortResult
                );
            }

            if (this.sortType == ELLIOT_LIST_SORT_M15_ELLIOT_EMA
                    && fromCurrentTimeFrame == PERIOD_M15) {
                if (this.m15AlignmentGroup != m15ElliotAlignmentNone) {
                    m15SortDecision.evaluate(
                        elliotAll,
                        fromAlignType == trendAlignBuy,
                        m15SortResult
                    );
                } else {
                    m15SortDecision.evaluate(elliotAll, m15SortResult);
                }
            }

            fromDisplayIndexes[displayCount] = i;
            fromPriorityResults[displayCount] = priorityResult;
            fromD1SortResults[displayCount] = d1SortResult;
            fromH1D1SortResults[displayCount] = h1D1SortResult;
            fromM15SortResults[displayCount] = m15SortResult;
            displayCount++;
        }

        ArrayResize(fromDisplayIndexes, displayCount);
        ArrayResize(fromPriorityResults, displayCount);
        ArrayResize(fromD1SortResults, displayCount);
        ArrayResize(fromH1D1SortResults, displayCount);
        ArrayResize(fromM15SortResults, displayCount);

        bool m15AlignmentGroupingEnabled = fromCurrentTimeFrame == PERIOD_M15
            && (fromDecision.getAlignmentRule()
                    == ELLIOT_DIRECTION_ALIGNMENT_RULE_M15_W1_WITH_EMA200
                || this.m15AlignmentGroup != m15ElliotAlignmentNone);

        this.sortDisplayOrder(
            fromElliotAllList,
            m15AlignmentGroupingEnabled,
            fromCurrentTimeFrame,
            fromDisplayIndexes,
            fromPriorityResults,
            fromD1SortResults,
            fromH1D1SortResults,
            fromM15SortResults
        );

        return displayCount;
    }

    /**
     * エントリー優先度判定で使用する基準時間足を取得する。
     *
     * D1条件かつH4・H1のどちらかが一致するH1モードでは、D1とH1が
     * 同方向の場合にH1を優先し、それ以外はD1と一致するH4を使用する。
     *
     * @param fromElliotAll 分析結果。
     * @param fromDecision 完全一致判定クラス。
     * @param fromCurrentTimeFrame 表示時間足。
     * @return エントリー優先度判定で使用する基準時間足。
     */
    ENUM_TIMEFRAMES getEntryPriorityTimeFrame(
        ElliotAll *fromElliotAll,
        ElliotDirectionAlignmentDecision *fromDecision,
        ENUM_TIMEFRAMES fromCurrentTimeFrame
    ) {
        if (fromElliotAll == NULL
                || fromDecision == NULL
                || fromCurrentTimeFrame != PERIOD_H1) {
            return fromCurrentTimeFrame;
        }

        ElliotDirectionAlignmentRule alignmentRule =
            fromDecision.getAlignmentRule();
        bool isD1H4OrH1Rule = alignmentRule
                == ELLIOT_DIRECTION_ALIGNMENT_RULE_D1_W1_AND_H4_OR_H1
            || alignmentRule
                == ELLIOT_DIRECTION_ALIGNMENT_RULE_D1_MN1_W1_AND_H4_OR_H1
            || alignmentRule
                == ELLIOT_DIRECTION_ALIGNMENT_RULE_D1_W1_MN1_OR_EMA_AND_H4_OR_H1;

        if (!isD1H4OrH1Rule) {
            return fromCurrentTimeFrame;
        }

        Elliot *elliotD1 = fromElliotAll.getElliot(PERIOD_D1);
        Elliot *elliotH4 = fromElliotAll.getElliot(PERIOD_H4);
        Elliot *elliotH1 = fromElliotAll.getElliot(PERIOD_H1);

        if (elliotD1 == NULL || elliotH4 == NULL || elliotH1 == NULL) {
            return fromCurrentTimeFrame;
        }

        if (elliotD1.isBuy == elliotH1.isBuy) {
            return PERIOD_H1;
        }

        return PERIOD_H4;
    }

    /**
     * 表示用インデックスを優先度順に安定ソートする。
     *
     * H1ではD1環境とH1直接一致を主キー、ENTRYを副キーにする。
     * D1またはM15 Elliott・EMA200ソート選択時は各専用順を使用し、
     * その他の場合はENTRY優先度順にする。
     * M15の4分類表示ではEMAのNONE候補を逆方向候補の前にまとめる。
     * 従来のM15条件では全一致・H1逆・H4逆・D1逆の順を保つ。
     * M15の分類順位はソート内で再利用し、配列確保に失敗した場合は都度判定する。
     *
     * @param fromElliotAllList 分析結果一覧。
     * @param fromM15AlignmentGroupingEnabled M15専用条件の一致状態順に並べる場合true。
     * @param fromCurrentTimeFrame 表示時間足。
     * @param fromDisplayIndexes 表示用インデックス。
     * @param fromPriorityResults インデックスと対応する優先度判定結果。
     * @param fromD1SortResults インデックスと対応するD1ソート結果。
     * @param fromH1D1SortResults インデックスと対応するH1用ソート結果。
     * @param fromM15SortResults インデックスと対応するM15ソート結果。
     */
    void sortDisplayOrder(
        ElliotAllList *fromElliotAllList,
        const bool fromM15AlignmentGroupingEnabled,
        ENUM_TIMEFRAMES fromCurrentTimeFrame,
        int &fromDisplayIndexes[],
        Mtf3In3EntryPriorityResult &fromPriorityResults[],
        D1ElliotEmaSortResult &fromD1SortResults[],
        H1D1EntrySortResult &fromH1D1SortResults[],
        M15ElliotEmaSortResult &fromM15SortResults[]
    ) {
        int displayCount = ArraySize(fromDisplayIndexes);

        if (displayCount != ArraySize(fromPriorityResults)
                || displayCount != ArraySize(fromD1SortResults)
                || displayCount != ArraySize(fromH1D1SortResults)
                || displayCount != ArraySize(fromM15SortResults)) {
            return;
        }

        if (displayCount < 2) {
            return;
        }

        int alignmentRanks[];
        bool alignmentRanksReady = false;
        if (fromM15AlignmentGroupingEnabled
                && displayCount > 2
                && ArrayResize(alignmentRanks, displayCount) == displayCount) {
            for (int i = 0; i < displayCount; i++) {
                alignmentRanks[i] = this.getM15AlignmentRank(
                    fromElliotAllList.elliotAllList.At(fromDisplayIndexes[i])
                );
            }

            alignmentRanksReady = true;
        }

        for (int i = 1; i < displayCount; i++) {
            int currentIndex = fromDisplayIndexes[i];
            Mtf3In3EntryPriorityResult currentResult = fromPriorityResults[i];
            D1ElliotEmaSortResult currentD1SortResult =
                fromD1SortResults[i];
            H1D1EntrySortResult currentH1D1SortResult =
                fromH1D1SortResults[i];
            M15ElliotEmaSortResult currentM15SortResult =
                fromM15SortResults[i];
            int currentAlignmentRank = 0;
            if (fromM15AlignmentGroupingEnabled) {
                if (alignmentRanksReady) {
                    currentAlignmentRank = alignmentRanks[i];
                } else {
                    currentAlignmentRank = this.getM15AlignmentRank(
                        fromElliotAllList.elliotAllList.At(currentIndex)
                    );
                }
            }

            int j = i - 1;
            while (j >= 0) {
                bool shouldShift = false;
                bool differentAlignmentGroup = false;
                if (fromM15AlignmentGroupingEnabled) {
                    int previousAlignmentRank = 0;
                    if (alignmentRanksReady) {
                        previousAlignmentRank = alignmentRanks[j];
                    } else {
                        previousAlignmentRank = this.getM15AlignmentRank(
                            fromElliotAllList.elliotAllList.At(fromDisplayIndexes[j])
                        );
                    }

                    differentAlignmentGroup = currentAlignmentRank != previousAlignmentRank;
                    shouldShift = currentAlignmentRank < previousAlignmentRank;
                }

                if (!differentAlignmentGroup) {
                    shouldShift = this.shouldShiftDisplayResult(
                        fromCurrentTimeFrame,
                        currentD1SortResult,
                        fromD1SortResults[j],
                        currentH1D1SortResult,
                        fromH1D1SortResults[j],
                        currentM15SortResult,
                        fromM15SortResults[j],
                        currentResult,
                        fromPriorityResults[j]
                    );
                }

                if (!shouldShift) {
                    break;
                }

                fromDisplayIndexes[j + 1] = fromDisplayIndexes[j];
                fromPriorityResults[j + 1] = fromPriorityResults[j];
                fromD1SortResults[j + 1] = fromD1SortResults[j];
                fromH1D1SortResults[j + 1] = fromH1D1SortResults[j];
                fromM15SortResults[j + 1] = fromM15SortResults[j];
                if (alignmentRanksReady) {
                    alignmentRanks[j + 1] = alignmentRanks[j];
                }

                j--;
            }

            fromDisplayIndexes[j + 1] = currentIndex;
            fromPriorityResults[j + 1] = currentResult;
            fromD1SortResults[j + 1] = currentD1SortResult;
            fromH1D1SortResults[j + 1] = currentH1D1SortResult;
            fromM15SortResults[j + 1] = currentM15SortResult;
            if (alignmentRanksReady) {
                alignmentRanks[j + 1] = currentAlignmentRank;
            }
        }
    }

    /**
     * 現在の表示結果を比較対象より前へ移動するか判定する。
     *
     * @param fromCurrentTimeFrame 表示時間足。
     * @param fromCurrentD1SortResult 現在のD1ソート結果。
     * @param fromPreviousD1SortResult 比較対象のD1ソート結果。
     * @param fromCurrentH1D1SortResult 現在のH1用ソート結果。
     * @param fromPreviousH1D1SortResult 比較対象のH1用ソート結果。
     * @param fromCurrentM15SortResult 現在のM15ソート結果。
     * @param fromPreviousM15SortResult 比較対象のM15ソート結果。
     * @param fromCurrentPriorityResult 現在のエントリー優先度判定結果。
     * @param fromPreviousPriorityResult 比較対象のエントリー優先度判定結果。
     * @return 現在結果を前へ移動する場合true。
     */
    bool shouldShiftDisplayResult(
        ENUM_TIMEFRAMES fromCurrentTimeFrame,
        D1ElliotEmaSortResult &fromCurrentD1SortResult,
        D1ElliotEmaSortResult &fromPreviousD1SortResult,
        H1D1EntrySortResult &fromCurrentH1D1SortResult,
        H1D1EntrySortResult &fromPreviousH1D1SortResult,
        M15ElliotEmaSortResult &fromCurrentM15SortResult,
        M15ElliotEmaSortResult &fromPreviousM15SortResult,
        Mtf3In3EntryPriorityResult &fromCurrentPriorityResult,
        Mtf3In3EntryPriorityResult &fromPreviousPriorityResult
    ) {
        if (this.sortType == ELLIOT_LIST_SORT_H1_D1_ENTRY
                && fromCurrentTimeFrame == PERIOD_H1) {
            H1D1EntrySortDecision h1D1SortDecision;
            int compareResult = h1D1SortDecision.compare(
                fromCurrentH1D1SortResult,
                fromPreviousH1D1SortResult
            );

            return compareResult < 0;
        }

        if (this.sortType == ELLIOT_LIST_SORT_D1_ELLIOT_EMA
                && fromCurrentTimeFrame == PERIOD_D1) {
            D1ElliotEmaSortDecision d1SortDecision;
            int compareResult = d1SortDecision.compare(
                fromCurrentD1SortResult,
                fromPreviousD1SortResult
            );

            if (compareResult < 0) {
                return true;
            }

            if (compareResult > 0) {
                return false;
            }
        }

        if (this.sortType == ELLIOT_LIST_SORT_M15_ELLIOT_EMA
                && fromCurrentTimeFrame == PERIOD_M15) {
            M15ElliotEmaSortDecision m15SortDecision;
            int compareResult = m15SortDecision.compare(
                fromCurrentM15SortResult,
                fromPreviousM15SortResult
            );

            if (compareResult < 0) {
                return true;
            }

            if (compareResult > 0) {
                return false;
            }
        }

        return this.shouldShiftPriorityResult(
            fromCurrentPriorityResult,
            fromPreviousPriorityResult
        );
    }

    /**
     * 現在の優先度結果を比較対象より前へ移動するか判定する。
     *
     * @param fromCurrentResult 現在の優先度判定結果。
     * @param fromPreviousResult 比較対象の優先度判定結果。
     * @return 現在結果を前へ移動する場合true。
     */
    bool shouldShiftPriorityResult(
        Mtf3In3EntryPriorityResult &fromCurrentResult,
        Mtf3In3EntryPriorityResult &fromPreviousResult
    ) {
        if (fromCurrentResult.rank != fromPreviousResult.rank) {
            return fromCurrentResult.rank < fromPreviousResult.rank;
        }

        if (fromCurrentResult.waveMatchCount
                != fromPreviousResult.waveMatchCount) {
            return fromCurrentResult.waveMatchCount
                > fromPreviousResult.waveMatchCount;
        }

        if (fromCurrentResult.conditionMatchCount
                != fromPreviousResult.conditionMatchCount) {
            return fromCurrentResult.conditionMatchCount
                > fromPreviousResult.conditionMatchCount;
        }

        return false;
    }

    /**
     * 1シンボル分の行を更新する。
     *
     * @param fromRowIndex 表示行番号。
     * @param fromElliotAll 分析結果。
     * @param fromCurrentTimeFrame 表示時間足。
     * @param fromDisplayTimeFrames 表示対象時間足一覧。
     * @param fromOverlapDecision 重複確認先の完全一致判定クラス。
     * @param fromOverlapTimeFrame 重複確認先の表示時間足。
     * @param fromAlignType 一致方向。
     * @param fromPriorityResult エントリー優先度判定結果。
     * @param fromD1SortResult D1条件ソート判定結果。
     * @param fromH1D1SortResult H1用D1環境・ENTRYソート結果。
     * @param fromM15AlignmentGroupingEnabled M15専用条件の一致状態を表示する場合true。
     */
    void drawRow(
        int fromRowIndex,
        ElliotAll *fromElliotAll,
        ENUM_TIMEFRAMES fromCurrentTimeFrame,
        const ENUM_TIMEFRAMES &fromDisplayTimeFrames[],
        ElliotDirectionAlignmentDecision *fromOverlapDecision,
        ENUM_TIMEFRAMES fromOverlapTimeFrame,
        TrendAlignType fromAlignType,
        Mtf3In3EntryPriorityResult &fromPriorityResult,
        D1ElliotEmaSortResult &fromD1SortResult,
        H1D1EntrySortResult &fromH1D1SortResult,
        const bool fromM15AlignmentGroupingEnabled
    ) {
        if (fromElliotAll == NULL) {
            return;
        }

        color directionColor = this.getAlignColor(fromAlignType);
        M15ElliotAlignmentResult m15Result;
        bool isM15Group = this.m15AlignmentGroup != m15ElliotAlignmentNone;
        if (isM15Group) {
            M15ElliotAlignmentDecision m15Decision;
            m15Decision.evaluate(fromElliotAll, m15Result);
        }

        bool isOverlap = this.isOverlapCandidate(
            fromElliotAll,
            fromOverlapDecision,
            fromOverlapTimeFrame
        );
        color symbolColor = directionColor;

        if (isOverlap) {
            symbolColor = this.overlapTextColor;
        }

        this.setSymbolCellBackground(
            fromRowIndex,
            fromAlignType,
            isOverlap
        );

        this.setCell(
            fromRowIndex,
            drawAlignedElliotAllListColumnSymbol,
            this.getSymbolText(fromElliotAll.marketContext.symbolName),
            symbolColor
        );

        string emaReferenceText = "EMA200";
        color emaReferenceColor = this.headerColor;

        if (isM15Group) {
            emaReferenceText = "M15 SELL";
            emaReferenceColor = this.sellColor;
            Elliot *elliotM15 = fromElliotAll.getElliot(PERIOD_M15);
            if (elliotM15 != NULL && elliotM15.isBuy) {
                emaReferenceText = "M15 BUY";
                emaReferenceColor = this.buyColor;
            }
        } else if (fromCurrentTimeFrame == PERIOD_H1) {
            string emaReferenceTooltip = "";
            emaReferenceText = this.getH1Ema3ReferenceText(
                fromElliotAll,
                emaReferenceTooltip
            );
            emaReferenceColor = this.mutedColor;

            if (emaReferenceText == "EMA3 OK") {
                emaReferenceColor = this.entryReadyColor;
            } else if (emaReferenceText == "EMA3 NG") {
                emaReferenceColor = this.entryNearColor;
            }

            this.updateCellTooltip(
                fromRowIndex,
                drawAlignedElliotAllListColumnSymbol,
                1,
                emaReferenceTooltip
            );
        }

        this.setEmaCell(
            fromRowIndex,
            drawAlignedElliotAllListColumnSymbol,
            emaReferenceText,
            emaReferenceColor
        );

        string entryText = this.getEntryPriorityText(
            fromPriorityResult.rank
        );
        color entryColor = this.getEntryPriorityColor(
            fromPriorityResult.rank
        );
        string entryDetailText = " ";
        color entryDetailColor = this.mutedColor;

        if (isM15Group) {
            entryText = "isBuy一致";
            entryColor = this.mutedColor;
            entryDetailText = "EMA一致";
            if (m15Result.analysisOppositeTimeFrame != PERIOD_CURRENT) {
                entryText = "isBuy逆:" + TimeUtil::convertTimeFrameToString(
                    m15Result.analysisOppositeTimeFrame
                );
                entryColor = this.entryNearColor;
            }

            if (m15Result.emaMismatchTimeFrame != PERIOD_CURRENT) {
                string emaTimeFrameText = TimeUtil::convertTimeFrameToString(
                    m15Result.emaMismatchTimeFrame
                );
                if (m15Result.isEmaNone) {
                    entryDetailText = "EMA NONE:" + emaTimeFrameText;
                } else {
                    entryDetailText = "EMA逆:" + emaTimeFrameText;
                    entryDetailColor = this.entryNearColor;
                }
            }
        } else if (this.sortType == ELLIOT_LIST_SORT_D1_ELLIOT_EMA
                && fromCurrentTimeFrame == PERIOD_D1) {
            entryText = this.getD1ConditionRankText(fromD1SortResult);
            entryColor = this.getD1ConditionRankColor(fromD1SortResult);
        } else if (this.sortType == ELLIOT_LIST_SORT_H1_D1_ENTRY
                && fromCurrentTimeFrame == PERIOD_H1) {
            entryText = this.getD1ConditionRankText(fromD1SortResult);
            entryColor = this.getD1ConditionRankColor(fromD1SortResult);
            entryDetailText = TimeUtil::convertTimeFrameToString(
                fromH1D1SortResult.entryTimeFrame
            ) + " " + this.getEntryPriorityText(
                fromPriorityResult.rank
            );
            entryDetailColor = this.getEntryPriorityColor(
                fromPriorityResult.rank
            );
        } else if (fromM15AlignmentGroupingEnabled) {
            entryDetailText = this.getM15AlignmentDetailText(fromElliotAll);
        }

        this.setCell(
            fromRowIndex,
            drawAlignedElliotAllListColumnEntryPriority,
            entryText,
            entryColor
        );
        this.setEmaCell(
            fromRowIndex,
            drawAlignedElliotAllListColumnEntryPriority,
            entryDetailText,
            entryDetailColor
        );

        int timeFrameCount = ArraySize(fromDisplayTimeFrames);

        for (int i = 0; i < timeFrameCount; i++) {
            Elliot *elliot = fromElliotAll.getElliot(fromDisplayTimeFrames[i]);
            int columnIndex = drawAlignedElliotAllListColumnTimeFrameStart + i;
            string waveText = this.getWaveText(elliot);
            color waveColor = this.getWaveColor(elliot);
            string emaText = this.getEmaText(elliot);
            color emaColor = this.getEmaColor(emaText);
            string tooltip = this.getCachedWaveTooltip(
                fromRowIndex, columnIndex, elliot, isM15Group, fromDisplayTimeFrames[i]
            );
            if (isM15Group) {
                if (fromDisplayTimeFrames[i] == m15Result.analysisOppositeTimeFrame) {
                    waveText = "*" + waveText;
                    waveColor = this.entryNearColor;
                }

                if (fromDisplayTimeFrames[i] == PERIOD_MN1) {
                    emaText = "-";
                    emaColor = this.mutedColor;
                } else if (fromDisplayTimeFrames[i] == m15Result.emaMismatchTimeFrame) {
                    if (m15Result.isEmaNone) {
                        emaText = "NONE";
                        emaColor = this.mutedColor;
                    } else {
                        emaText = "*" + emaText;
                        emaColor = this.entryNearColor;
                    }
                }
            }

            this.setCell(
                fromRowIndex,
                columnIndex,
                waveText,
                waveColor
            );

            this.setEmaCell(
                fromRowIndex,
                columnIndex,
                emaText,
                emaColor
            );
            this.setFibonacciCell(
                fromRowIndex,
                columnIndex,
                this.getFibonacciText(elliot),
                this.headerColor
            );
            this.setTimeFrameCellTooltip(
                fromRowIndex,
                columnIndex,
                tooltip
            );
        }
    }

    /**
     * M15分類ごとの件数と共通凡例を表示する。
     *
     * @param fromBuyCount 基準BUYの件数。
     * @param fromSellCount 基準SELLの件数。
     */
    void updateM15GroupTitle(int fromBuyCount, int fromSellCount) {
        string titleText = StringFormat(
            "%s  / 基準BUY %d・SELL %d",
            this.sectionTitle,
            fromBuyCount,
            fromSellCount
        );
        ObjectSetString(this.chartId, this.objectPrefix + "Title", OBJPROP_TEXT, titleText);
        ObjectSetString(
            this.chartId,
            this.objectPrefix + "Title",
            OBJPROP_TOOLTIP,
            titleText + "\n基準方向=isBuy MN1-M15の多数派。EMAはW1-M15。"
                + "\nEMAの逆とNONEは合計1足まで。④は同じ足・別々の足の逆を含む。"
                + "\n" + this.lastCompletedTitleText
        );
        if (this.showUpdateSchedule) {
            string scheduleText = this.lastCompletedTitleTimeText;
            if (scheduleText == "") {
                scheduleText = this.getUpdateScheduleText("M15", 0);
            }

            ObjectSetString(
                this.chartId,
                this.objectPrefix + "TitleTime",
                OBJPROP_TEXT,
                scheduleText
            );
        }
    }

    /**
     * タイトルを更新する。
     *
     * @param fromTimeFrameText 表示時間足。
     * @param fromAlignmentStartTimeFrameText 一致判定の開始時間足。
     * @param fromBuyCount BUY件数。
     * @param fromSellCount SELL件数。
     * @param fromTargetCount 対象通貨件数。
     * @param fromErrorCount 分析エラー件数。
     */
    void updateTitle(
        string fromTimeFrameText,
        string fromAlignmentStartTimeFrameText,
        int fromBuyCount,
        int fromSellCount,
        int fromTargetCount,
        int fromErrorCount
    ) {
        datetime serverTime = TimeCurrent();
        datetime japanTime = TimeJapanUtil::getJapanTime(serverTime);
        string executionModeText = "LIVE";

        if (Util::isStrategyTester()) {
            executionModeText = "TESTER";
        }

        this.lastCompletedTitleText = StringFormat(
            "%s %s ANALYZE MN1 / ALIGN %s BUY %d / SELL %d / TARGET %d / ERROR %d",
            this.getTitlePrefix(),
            fromTimeFrameText,
            fromAlignmentStartTimeFrameText,
            fromBuyCount,
            fromSellCount,
            fromTargetCount,
            fromErrorCount
        );
        this.lastCompletedTitleTimeText = this.getUpdateScheduleText(
            fromTimeFrameText,
            serverTime
        );
        this.lastCompletedTitleTimeTooltip = StringFormat(
            "LAST JST %s / SERVER %s / %s",
            this.formatTitleTime(japanTime),
            this.formatTitleTime(serverTime),
            executionModeText
        );

        this.restoreLastCompletedTitle();
    }

    /**
     * 一覧パネルのタイトル先頭文字列を取得する。
     *
     * @return 識別タイトルまたは既定タイトル。
     */
    string getTitlePrefix() {
        if (this.sectionTitle != "") {
            return this.sectionTitle;
        }

        return "ZigZag Elliott List ALL";
    }

    /**
     * 最後に28通貨の分析が完了したタイトルを再表示する。
     */
    void restoreLastCompletedTitle() {
        if (this.lastCompletedTitleText == ""
                || this.lastCompletedTitleTimeText == "") {
            return;
        }

        string tooltipText = this.lastCompletedTitleText
            + " | " + this.lastCompletedTitleTimeText
            + " | " + this.lastCompletedTitleTimeTooltip;

        ObjectSetString(
            this.chartId,
            this.objectPrefix + "Title",
            OBJPROP_TEXT,
            this.lastCompletedTitleText
        );
        if (this.showUpdateSchedule) {
            ObjectSetString(
                this.chartId,
                this.objectPrefix + "TitleTime",
                OBJPROP_TEXT,
                this.lastCompletedTitleTimeText
            );
            ObjectSetString(
                this.chartId,
                this.objectPrefix + "TitleTime",
                OBJPROP_TOOLTIP,
                tooltipText
            );
        }

        ObjectSetString(
            this.chartId,
            this.objectPrefix + "Title",
            OBJPROP_TOOLTIP,
            tooltipText
        );
    }

    /**
     * BUYとSELLのグループ見出しを更新する。
     *
     * @param fromBuyCount BUY件数。
     * @param fromSellCount SELL件数。
     */
    void updateGroupHeaders(int fromBuyCount, int fromSellCount) {
        string buyText = StringFormat("BUY  %d", fromBuyCount);
        string sellText = StringFormat("SELL  %d", fromSellCount);
        if (this.m15AlignmentGroup != m15ElliotAlignmentNone) {
            if (fromBuyCount + fromSellCount == 0) {
                return;
            }

            buyText = StringFormat("基準BUY  %d", fromBuyCount);
            sellText = StringFormat("基準SELL  %d", fromSellCount);
        }

        ObjectSetString(
            this.chartId,
            this.objectPrefix + "GroupBuy",
            OBJPROP_TEXT,
            buyText
        );
        ObjectSetString(
            this.chartId,
            this.objectPrefix + "GroupSell",
            OBJPROP_TEXT,
            sellText
        );
    }

    /**
     * 最新Waveの表示文字列へ、変更がある場合だけ再カウント前の主波ラベルを併記する。
     *
     * @param fromElliot 対象時間足のElliot。
     * @return 未確定表示、方向、Elliottラベル、元ラベル、補完表示を連結した文字列。
     */
    string getWaveText(Elliot *fromElliot) {
        if (fromElliot == NULL) {
            return "-";
        }

        Wave *latestWave = fromElliot.getLatestWave();

        if (latestWave == NULL || latestWave.trendLabel == "") {
            return "-";
        }

        string elliotLabel = fromElliot.getLatestPointElliotLabel();

        if (elliotLabel == "") {
            return "-";
        }

        string text = "";

        if (!latestWave.isConfirmed) {
            text = "【未】";
        }

        text += latestWave.trendLabel;
        text += elliotLabel;

        ZigZagPoint *latestPoint = fromElliot.getLatestPoint();

        if (latestPoint != NULL && !StringUtil::isEmpty(latestPoint.elliotLabel)
                && !StringUtil::isEmpty(latestPoint.orgElliotLabel)
                && latestPoint.orgElliotLabel != latestPoint.elliotLabel) {
            text += "[" + latestPoint.orgElliotLabel + "]";
        }
        if (latestPoint != NULL && latestPoint.isAddedPoint) {
            text += "★";
        }

        return text;
    }

    /**
     * 元ラベル付きの波動が隣列と重ならないよう、必要な場合だけ文字サイズを縮小する。
     *
     * @param fromText 波動セルの表示文字列。
     * @param fromMeasured 文字サイズを取得できた場合true。計測失敗時はfalse（out）。
     * @return 通常サイズから6ptまでの、列幅に収まる文字サイズ。
     */
    int getWaveFontSize(const string fromText, bool &fromMeasured) {
        fromMeasured = true;
        if (StringFind(fromText, "[") < 0) {
            return this.bodyFontSize;
        }

        for (int fontSize = this.bodyFontSize; fontSize >= 6; fontSize--) {
            uint textWidth = 0;
            uint textHeight = 0;
            if (!TextSetFont(this.fontName, fontSize * -10)
                    || !TextGetSize(fromText, textWidth, textHeight)) {
                fromMeasured = false;

                return this.bodyFontSize;
            }
            if (textWidth <= (uint)(this.columnWidth - 4)) {
                return fontSize;
            }
        }

        return 6;
    }

    /**
     * Elliotの売買方向色を取得する。
     *
     * @param fromElliot 対象時間足のElliot。
     * @return BUYはBUY色、SELLはSELL色、取得不能時は抑制色。
     */
    color getWaveColor(Elliot *fromElliot) {
        if (fromElliot == NULL) {
            return this.mutedColor;
        }

        if (fromElliot.isBuy) {
            return this.buyColor;
        }

        return this.sellColor;
    }

    /**
     * 最新ポイントのFibonacci表示文字列を取得する。
     *
     * @param fromElliot 対象時間足のElliot。
     * @return 修正波はF、推進波はFEを付けた比率。取得不能時は空文字列。
     */
    string getFibonacciText(Elliot *fromElliot) {
        if (fromElliot == NULL) {
            return "";
        }

        ZigZagPoint *latestPoint = fromElliot.getLatestPoint();

        if (latestPoint == NULL || latestPoint.orgElliotIndex <= 1) {
            return "";
        }

        double fibonacciPercent = latestPoint.fibonacciExpansionPercent;
        string prefix = "FE";

        if (latestPoint.orgElliotIndex % 2 == 0) {
            fibonacciPercent = latestPoint.fibonacciPercent;
            prefix = "F";
        }

        if (!this.isValidFibonacciPercent(fibonacciPercent)) {
            return "";
        }

        return prefix + DoubleToString(fibonacciPercent, 1);
    }

    /**
     * 説明文の生成に使う値が同じ場合、前回の文字列を再利用する。
     *
     * @param fromRowIndex 表示行番号。
     * @param fromColumnIndex 列番号。
     * @param fromElliot 対象時間足の分析結果。
     * @param fromM15Group M15分類の説明を付加する場合true。
     * @param fromDisplayTimeFrame 列の表示対象時間足。
     * @return M15分類の説明を含む時間足セルのツールチップ。
     */
    string getCachedWaveTooltip(int fromRowIndex, int fromColumnIndex,
            Elliot *fromElliot, const bool fromM15Group,
            const ENUM_TIMEFRAMES fromDisplayTimeFrame) {
        int cacheIndex = fromRowIndex * this.cellCacheColumnCount + fromColumnIndex;
        if (this.waveTooltipCache[cacheIndex].matches(
                fromElliot, fromM15Group, fromDisplayTimeFrame)) {
            return this.waveTooltipCache[cacheIndex].text;
        }

        string tooltip = this.getWaveTooltip(fromElliot);
        if (fromM15Group) {
            if (fromDisplayTimeFrame == PERIOD_MN1) {
                tooltip += "\nMN1 EMA200は判定対象外。";
            }

            tooltip += "\n基準方向はMN1からM15までのisBuy多数派。"
                + "\nisBuy逆は最大1足、EMA逆とNONEは合計1足まで。"
                + "\n*は基準方向と逆、NONEは計算済みの方向なし。";
        }

        this.waveTooltipCache[cacheIndex].store(
            fromElliot, fromM15Group, fromDisplayTimeFrame, tooltip
        );

        return tooltip;
    }

    /**
     * 最新波動の詳細ツールチップを取得する。
     *
     * @param fromElliot 対象時間足のElliot。
     * @return 波動種別、Fibonacci、値幅、経過本数などの詳細文字列。
     */
    string getWaveTooltip(Elliot *fromElliot) {
        if (fromElliot == NULL) {
            return "\n";
        }

        Wave *latestWave = fromElliot.getLatestWave();
        ZigZagPoint *latestPoint = fromElliot.getLatestPoint();

        if (latestWave == NULL || latestPoint == NULL) {
            return "\n";
        }

        string timeFrameText = fromElliot.marketContext.timeFrameLabel;

        if (timeFrameText == "") {
            timeFrameText = TimeUtil::convertTimeFrameToString(
                fromElliot.marketContext.timeFrame
            );
        }

        string waveTypeText = "CORRECTIVE";

        if (latestWave.isMotive) {
            waveTypeText = "MOTIVE";
        }

        string confirmedText = "UNCONFIRMED";

        if (latestWave.isConfirmed) {
            confirmedText = "CONFIRMED";
        }

        string elliotLabel = latestPoint.getElliotLabel();

        if (elliotLabel == "") {
            elliotLabel = "-";
        }

        string orgElliotLabel = latestPoint.orgElliotLabel;

        if (orgElliotLabel == "") {
            orgElliotLabel = "-";
        }

        string addedText = "NO";

        if (latestPoint.isAddedPoint) {
            addedText = "YES";
        }

        string correctedText = "NO";

        if (latestPoint.isCorrect) {
            correctedText = "YES";
        }

        string text = fromElliot.marketContext.symbolName + " " + timeFrameText;
        text += "\nWave: " + waveTypeText + " / " + confirmedText;
        text += "\nLabel: " + elliotLabel;
        text += "\nOriginal: " + orgElliotLabel;

        string fibonacciText = this.getFibonacciText(fromElliot);

        if (fibonacciText != "") {
            text += "\nFibonacci: " + fibonacciText + "%";

            if (latestPoint.orgElliotIndex % 2 == 0
                    && latestPoint.fiboDepthZoneLabel != "") {
                text += " / " + latestPoint.fiboDepthZoneLabel;
            }
        }

        if (MathIsValidNumber(latestPoint.pipsDiff)
                && latestPoint.pipsDiff != EMPTY_VALUE
                && latestPoint.pipsDiff > 0.0) {
            text += "\nMove: " + DoubleToString(latestPoint.pipsDiff, 1) + " pips";

            if (latestPoint.waveBarsFromStart > 0) {
                text += " / " + IntegerToString(latestPoint.waveBarsFromStart) + " bars";
            }
        } else if (latestPoint.waveBarsFromStart > 0) {
            text += "\nMove: "
                + IntegerToString(latestPoint.waveBarsFromStart)
                + " bars";
        }

        if (latestPoint.barTime > 0) {
            text += "\nTime: "
                + TimeToString(latestPoint.barTime, TIME_DATE | TIME_MINUTES);
        }

        if (MathIsValidNumber(latestPoint.rate)
                && latestPoint.rate != EMPTY_VALUE
                && latestPoint.rate > 0.0) {
            text += "\nPrice: " + latestPoint.getTextRate();
        }

        text += "\nAdded: " + addedText + " / Corrected: " + correctedText;

        if (latestWave.previousLastElliotLabel != "") {
            text += "\nPrevious: " + latestWave.previousLastElliotLabel;
        }

        return text;
    }

    /**
     * Fibonacci比率が表示可能か判定する。
     *
     * @param fromFibonacciPercent 判定対象の比率。
     * @return 有効な正数の場合true。
     */
    bool isValidFibonacciPercent(double fromFibonacciPercent) {
        if (!MathIsValidNumber(fromFibonacciPercent)
                || fromFibonacciPercent == EMPTY_VALUE
                || fromFibonacciPercent <= 0.0) {
            return false;
        }

        return true;
    }

    /**
     * M15専用条件を通過した候補の分析方向一致状態を順位で取得する。
     *
     * 4分類表示ではNONEと逆方向を分け、従来条件では逆の分析時間足を使用する。
     *
     * @param fromElliotAll 分析結果。
     * @return 4分類はEMA一致/NONEが0、EMA逆が1。従来は全一致0、H1逆1、H4逆2、D1逆3。対象外は4。
     */
    int getM15AlignmentRank(ElliotAll *fromElliotAll) {
        if (this.m15AlignmentGroup != m15ElliotAlignmentNone) {
            M15ElliotAlignmentDecision decision;
            M15ElliotAlignmentResult result;
            decision.evaluate(fromElliotAll, result);
            if (result.alignType == trendAlignNone) {
                return 4;
            }

            if (result.emaMismatchTimeFrame == PERIOD_CURRENT || result.isEmaNone) {
                return 0;
            }

            return 1;
        }

        if (fromElliotAll == NULL) {
            return 4;
        }

        Elliot *elliotM15 = fromElliotAll.getElliot(PERIOD_M15);
        if (elliotM15 == NULL) {
            return 4;
        }

        int alignmentRank = 0;
        ENUM_TIMEFRAMES timeFrames[] = { PERIOD_H1, PERIOD_H4, PERIOD_D1 };
        for (int i = 0; i < ArraySize(timeFrames); i++) {
            Elliot *elliot = fromElliotAll.getElliot(timeFrames[i]);
            if (elliot == NULL) {
                return 4;
            }

            if (elliot.isBuy != elliotM15.isBuy) {
                if (alignmentRank != 0) {
                    return 4;
                }

                alignmentRank = i + 1;
            }
        }

        return alignmentRank;
    }

    /**
     * M15専用条件の一致状態順位に対応する表示文字列を取得する。
     *
     * @param fromElliotAll 分析結果。
     * @return 全一致、H1逆、H4逆、D1逆。対象欠損・複数逆は空白。
     */
    string getM15AlignmentDetailText(ElliotAll *fromElliotAll) {
        int alignmentRank = this.getM15AlignmentRank(fromElliotAll);
        if (alignmentRank == 0) {
            return "全一致";
        }

        if (alignmentRank == 1) {
            return "H1逆";
        }

        if (alignmentRank == 2) {
            return "H4逆";
        }

        if (alignmentRank == 3) {
            return "D1逆";
        }

        return " ";
    }

    /**
     * H1分析方向に対するD1・H4・H1 EMA200の一致を参考文字列として返す。
     * 表示対象・既存ランク・並び順には使用せず、SYMBOL列の下段だけに表示する。
     *
     * @param fromElliotAll 分析結果。
     * @param fromTooltip 判定基準と参考表示であることを示す説明。
     * @return 全足一致はEMA3 OK、不一致はEMA3 NG、対象欠損はEMA3 ?。
     */
    string getH1Ema3ReferenceText(
        ElliotAll *fromElliotAll,
        string &fromTooltip
    ) {
        fromTooltip = "EMA3参考：H1分析方向にD1・H4・H1のEMA200を照合。"
            + "\nOK=全足一致、NG=不一致/NONE/不正値、?=分析結果の欠損。"
            + "\n表示対象・D1優先ソート・READY等の既存判定は変更しません。";

        if (fromElliotAll == NULL || !fromElliotAll.isAnalysisSucceeded) {
            return "EMA3 ?";
        }

        Elliot *elliotH1 = fromElliotAll.getElliot(PERIOD_H1);
        Elliot *elliotH4 = fromElliotAll.getElliot(PERIOD_H4);
        Elliot *elliotD1 = fromElliotAll.getElliot(PERIOD_D1);

        if (elliotH1 == NULL || elliotH4 == NULL || elliotD1 == NULL) {
            return "EMA3 ?";
        }

        string h1Direction = "SELL";

        if (elliotH1.isBuy) {
            h1Direction = "BUY";
        }

        fromTooltip += "\n基準H1=" + h1Direction
            + "、D1 EMA=" + this.getEmaText(elliotD1)
            + "、H4 EMA=" + this.getEmaText(elliotH4)
            + "、H1 EMA=" + this.getEmaText(elliotH1);

        H1Ema200ConfirmationDecision decision;

        if (decision.evaluate(
                H1_EMA200_CONFIRMATION_H1_AND_H4_AND_D1_REQUIRED,
                elliotH1.isBuy,
                elliotH1,
                elliotH4,
                elliotD1
        )) {
            return "EMA3 OK";
        }

        return "EMA3 NG";
    }

    /**
     * EMA200の売買方向文字列を取得する。
     *
     * @param fromElliot 対象時間足のElliot。
     * @return BUY / SELL / -。
     */
    string getEmaText(Elliot *fromElliot) {
        if (fromElliot == NULL) {
            return "-";
        }

        string emaText = fromElliot.oscillator.ema200.getBuySellLabel();

        if (emaText == "BUY" || emaText == "SELL") {
            return emaText;
        }

        return "-";
    }

    /**
     * EMA200の売買方向色を取得する。
     *
     * @param fromText EMA200の売買方向文字列。
     * @return BUYはBUY色、SELLはSELL色、それ以外は抑制色。
     */
    color getEmaColor(string fromText) {
        if (fromText == "BUY") {
            return this.buyColor;
        }

        if (fromText == "SELL") {
            return this.sellColor;
        }

        return this.mutedColor;
    }

    /**
     * エントリー優先度の表示文字列を取得する。
     *
     * @param fromRank エントリー優先度。
     * @return READY / NEAR / SETUP / ALIGN / ERROR。
     */
    string getEntryPriorityText(Mtf3In3EntryPriorityRank fromRank) {
        if (fromRank == mtf3In3EntryPriorityReady) {
            return "READY";
        }

        if (fromRank == mtf3In3EntryPriorityNear) {
            return "NEAR";
        }

        if (fromRank == mtf3In3EntryPrioritySetup) {
            return "SETUP";
        }

        if (fromRank == mtf3In3EntryPriorityAlign) {
            return "ALIGN";
        }

        return "ERROR";
    }

    /**
     * エントリー優先度の表示色を取得する。
     *
     * @param fromRank エントリー優先度。
     * @return 優先度に対応する表示色。
     */
    color getEntryPriorityColor(Mtf3In3EntryPriorityRank fromRank) {
        if (fromRank == mtf3In3EntryPriorityReady) {
            return this.entryReadyColor;
        }

        if (fromRank == mtf3In3EntryPriorityNear) {
            return this.entryNearColor;
        }

        if (fromRank == mtf3In3EntryPrioritySetup) {
            return this.entrySetupColor;
        }

        if (fromRank == mtf3In3EntryPriorityAlign) {
            return this.mutedColor;
        }

        return this.entryErrorColor;
    }

    /**
     * D1条件ランクの表示文字列を取得する。
     *
     * @param fromResult D1条件ソート判定結果。
     * @return D1-S / D1-A / D1-B / D1-NG / D1-ERR。
     */
    string getD1ConditionRankText(D1ElliotEmaSortResult &fromResult) {
        if (!fromResult.isEvaluated) {
            return "D1-ERR";
        }

        if (fromResult.d1ConditionRank == d1ConditionSortRankS) {
            return "D1-S";
        }

        if (fromResult.d1ConditionRank == d1ConditionSortRankA) {
            return "D1-A";
        }

        if (fromResult.d1ConditionRank == d1ConditionSortRankB) {
            return "D1-B";
        }

        return "D1-NG";
    }

    /**
     * D1条件ランクの表示色を取得する。
     *
     * @param fromResult D1条件ソート判定結果。
     * @return D1条件ランクに対応する表示色。
     */
    color getD1ConditionRankColor(D1ElliotEmaSortResult &fromResult) {
        if (!fromResult.isEvaluated) {
            return this.entryErrorColor;
        }

        if (fromResult.d1ConditionRank == d1ConditionSortRankS) {
            return this.entryReadyColor;
        }

        if (fromResult.d1ConditionRank == d1ConditionSortRankA) {
            return this.entryNearColor;
        }

        if (fromResult.d1ConditionRank == d1ConditionSortRankB) {
            return this.entrySetupColor;
        }

        return this.entryErrorColor;
    }

    /**
     * 一致方向の表示色を取得する。
     *
     * @param fromAlignType 一致方向。
     * @return BUY色、SELL色または抑制色。
     */
    color getAlignColor(TrendAlignType fromAlignType) {
        if (fromAlignType == trendAlignBuy) {
            return this.buyColor;
        }

        if (fromAlignType == trendAlignSell) {
            return this.sellColor;
        }

        return this.mutedColor;
    }

    /**
     * GMO取引対象を付記したシンボル表示文字列を取得する。
     *
     * @param fromSymbolName 対象シンボル名。
     * @return GMO対象の場合は末尾へGMOを付けた文字列。
     */
    string getSymbolText(string fromSymbolName) {
        if (this.gmoSymbolNameInfoAll.isTarget(fromSymbolName)) {
            return fromSymbolName + " GMO";
        }

        return fromSymbolName;
    }

    /**
     * 表示時間足・実際の更新間隔・完了時刻・次回目安を日本時間で表示する。
     *
     * 完了時刻がない初回分析中は、最終時刻と次回目安を未確定として表示する。
     *
     * @param fromTimeFrameText 一覧の表示時間足。
     * @param fromServerTime 最後に分析が完了したサーバー時刻。未完了は0。
     * @return 更新予定を示すタイトル2行目の文字列。
     */
    string getUpdateScheduleText(string fromTimeFrameText, datetime fromServerTime) {
        int updateSeconds = 0;
        string intervalText = "--";
        if (this.updateTimeFrame != PERIOD_CURRENT) {
            updateSeconds = PeriodSeconds(this.updateTimeFrame);
        }

        if (updateSeconds > 0) {
            intervalText = IntegerToString(updateSeconds / 60) + "分ごと";
        }

        string lastTimeText = "--:--";
        string nextTimeText = "--:--";
        if (fromServerTime > 0) {
            lastTimeText = TimeToString(
                TimeJapanUtil::getJapanTime(fromServerTime),
                TIME_MINUTES
            );
            if (this.updateBarTime > 0 && updateSeconds > 0) {
                datetime nextBarTime = this.updateBarTime + updateSeconds;
                nextTimeText = TimeToString(
                    TimeJapanUtil::getJapanTime(nextBarTime),
                    TIME_MINUTES
                );
            }
        }

        return fromTimeFrameText + " ｜ 更新：" + intervalText
            + " ｜ 最終：" + lastTimeText
            + " ｜ 次回目安：" + nextTimeText + "（JST）";
    }

    /**
     * タイトル表示用の日時文字列へ変換する。
     *
     * @param fromDatetime 変換対象日時。
     * @return 年月日と時分秒を表す文字列。
     */
    string formatTitleTime(datetime fromDatetime) {
        MqlDateTime dateTime;
        TimeToStruct(fromDatetime, dateTime);

        return StringFormat(
            "%04d.%02d.%02d %02d:%02d:%02d",
            dateTime.year,
            dateTime.mon,
            dateTime.day,
            dateTime.hour,
            dateTime.min,
            dateTime.sec
        );
    }

    /**
     * 対象行が重複確認先の一覧にも存在するか判定する。
     *
     * @param fromElliotAll 対象シンボルの分析結果。
     * @param fromOverlapDecision 重複確認先の完全一致判定クラス。
     * @param fromOverlapTimeFrame 重複確認先の表示時間足。
     * @return 重複確認先でBUYまたはSELL候補の場合true。
     */
    bool isOverlapCandidate(
        ElliotAll *fromElliotAll,
        ElliotDirectionAlignmentDecision *fromOverlapDecision,
        ENUM_TIMEFRAMES fromOverlapTimeFrame
    ) {
        if (fromElliotAll == NULL
                || fromOverlapDecision == NULL
                || fromOverlapTimeFrame == PERIOD_CURRENT
                || !fromOverlapDecision.isReady(
                    fromElliotAll,
                    fromOverlapTimeFrame
                )) {
            return false;
        }

        TrendAlignType overlapAlignType = fromOverlapDecision.getAlignType(
            fromElliotAll,
            fromOverlapTimeFrame
        );

        return overlapAlignType == trendAlignBuy
            || overlapAlignType == trendAlignSell;
    }

    /**
     * SYMBOLセル背景をH1・M5共通候補の方向色へ更新する。
     *
     * @param fromRowIndex 表示行番号。
     * @param fromAlignType 表示行の一致方向。
     * @param fromOverlap 共通候補の場合true。
     */
    void setSymbolCellBackground(
        int fromRowIndex,
        TrendAlignType fromAlignType,
        bool fromOverlap
    ) {
        color backgroundColor = this.panelBackgroundColor;

        if (fromOverlap && fromAlignType == trendAlignBuy) {
            backgroundColor = this.overlapBuyBackgroundColor;
        } else if (fromOverlap && fromAlignType == trendAlignSell) {
            backgroundColor = this.overlapSellBackgroundColor;
        }

        string objectName = this.getSymbolCellBackgroundObjectName(
            fromRowIndex
        );
        ObjectSetInteger(
            this.chartId,
            objectName,
            OBJPROP_BGCOLOR,
            backgroundColor
        );
        ObjectSetInteger(
            this.chartId,
            objectName,
            OBJPROP_COLOR,
            backgroundColor
        );
    }

    /**
     * セルの文字列と色を更新する。
     *
     * @param fromRowIndex 表示行番号。
     * @param fromColumnIndex 列番号。
     * @param fromText 表示文字列。
     * @param fromColor 文字色。
     */
    void setCell(
        int fromRowIndex,
        int fromColumnIndex,
        string fromText,
        color fromColor
    ) {
        this.updateCellLabel(fromRowIndex, fromColumnIndex, 0, fromText, fromColor);
    }

    /**
     * EMA200セルの文字列と色を更新する。
     *
     * @param fromRowIndex 表示行番号。
     * @param fromColumnIndex 列番号。
     * @param fromText 表示文字列。
     * @param fromColor 文字色。
     */
    void setEmaCell(
        int fromRowIndex,
        int fromColumnIndex,
        string fromText,
        color fromColor
    ) {
        this.updateCellLabel(fromRowIndex, fromColumnIndex, 1, fromText, fromColor);
    }

    /**
     * Fibonacciセルの文字列と色を更新する。
     *
     * @param fromRowIndex 表示行番号。
     * @param fromColumnIndex 列番号。
     * @param fromText 表示文字列。
     * @param fromColor 文字色。
     */
    void setFibonacciCell(
        int fromRowIndex,
        int fromColumnIndex,
        string fromText,
        color fromColor
    ) {
        string displayText = fromText;

        if (displayText == "") {
            displayText = " ";
        }

        this.updateCellLabel(fromRowIndex, fromColumnIndex, 2, displayText, fromColor);
    }

    /**
     * 時間足セルの上段、EMA200およびFibonacciへツールチップを設定する。
     *
     * @param fromRowIndex 表示行番号。
     * @param fromColumnIndex 列番号。
     * @param fromTooltip ツールチップ文字列。
     */
    void setTimeFrameCellTooltip(
        int fromRowIndex,
        int fromColumnIndex,
        string fromTooltip
    ) {
        for (int i = 0; i < 3; i++) {
            this.updateCellTooltip(fromRowIndex, fromColumnIndex, i, fromTooltip);
        }
    }

    /**
     * セル内のラベル名を取得する。
     *
     * @param fromRowIndex 表示行番号。
     * @param fromColumnIndex 列番号。
     * @param fromLayer 上段0、EMA200は1、Fibonacciは2。
     * @return セル内のラベル名。
     */
    string getCellLabelObjectName(int fromRowIndex, int fromColumnIndex, int fromLayer) {
        if (fromLayer == 1) {
            return this.getEmaCellObjectName(fromRowIndex, fromColumnIndex);
        }

        if (fromLayer == 2) {
            return this.getFibonacciCellObjectName(fromRowIndex, fromColumnIndex);
        }

        return this.getCellObjectName(fromRowIndex, fromColumnIndex);
    }

    /**
     * セル内の文字・色・波動文字サイズを変更時だけ反映する。
     * 設定と計測に成功した値だけ保持し、失敗した項目は次回に再試行する。
     *
     * @param fromRowIndex 表示行番号。
     * @param fromColumnIndex 列番号。
     * @param fromLayer 上段0、EMA200は1、Fibonacciは2。
     * @param fromText 表示文字列。
     * @param fromColor 文字色。
     */
    void updateCellLabel(int fromRowIndex, int fromColumnIndex, int fromLayer,
            string fromText, color fromColor) {
        int cellIndex = (fromRowIndex * this.cellCacheColumnCount + fromColumnIndex) * 3 + fromLayer;
        bool textChanged = !this.cellCache[cellIndex].textReady
            || this.cellCache[cellIndex].text != fromText;
        bool colorChanged = !this.cellCache[cellIndex].colorReady
            || this.cellCache[cellIndex].textColor != fromColor;
        bool updateFontSize = fromLayer == 0
            && fromColumnIndex >= drawAlignedElliotAllListColumnTimeFrameStart
            && (!this.cellCache[cellIndex].waveFontReady
                || this.cellCache[cellIndex].waveText != fromText);
        if (!textChanged && !colorChanged && !updateFontSize) {
            return;
        }

        string objectName = this.getCellLabelObjectName(fromRowIndex, fromColumnIndex, fromLayer);
        if (textChanged && ObjectSetString(this.chartId, objectName, OBJPROP_TEXT, fromText)) {
            this.cellCache[cellIndex].text = fromText;
            this.cellCache[cellIndex].textReady = true;
        }

        if (colorChanged && ObjectSetInteger(this.chartId, objectName, OBJPROP_COLOR, fromColor)) {
            this.cellCache[cellIndex].textColor = fromColor;
            this.cellCache[cellIndex].colorReady = true;
        }

        if (updateFontSize) {
            bool measured = false;
            int fontSize = this.getWaveFontSize(fromText, measured);
            bool fontSizeApplied = this.cellCache[cellIndex].fontSize == fontSize;
            if (!fontSizeApplied) {
                fontSizeApplied = ObjectSetInteger(this.chartId, objectName, OBJPROP_FONTSIZE, fontSize);
                if (fontSizeApplied) {
                    this.cellCache[cellIndex].fontSize = fontSize;
                }
            }

            this.cellCache[cellIndex].waveFontReady = measured && fontSizeApplied;
            if (this.cellCache[cellIndex].waveFontReady) {
                this.cellCache[cellIndex].waveText = fromText;
            }
        }
    }

    /**
     * セル内の説明文を変更時だけ反映し、設定が成功した値を保持する。
     *
     * @param fromRowIndex 表示行番号。
     * @param fromColumnIndex 列番号。
     * @param fromLayer 上段0、EMA200は1、Fibonacciは2。
     * @param fromTooltip 説明文。
     */
    void updateCellTooltip(int fromRowIndex, int fromColumnIndex, int fromLayer, string fromTooltip) {
        int cellIndex = (fromRowIndex * this.cellCacheColumnCount + fromColumnIndex) * 3 + fromLayer;
        if (this.cellCache[cellIndex].tooltipReady
                && this.cellCache[cellIndex].tooltip == fromTooltip) {
            return;
        }

        string objectName = this.getCellLabelObjectName(fromRowIndex, fromColumnIndex, fromLayer);
        if (ObjectSetString(this.chartId, objectName, OBJPROP_TOOLTIP, fromTooltip)) {
            this.cellCache[cellIndex].tooltip = fromTooltip;
            this.cellCache[cellIndex].tooltipReady = true;
        }
    }

    /**
     * 矩形ラベルを生成する。
     *
     * @param fromObjectName オブジェクト名。
     * @param fromXDistance X位置。
     * @param fromYDistance Y位置。
     * @param fromWidth 横幅。
     * @param fromHeight 高さ。
     * @param fromBackgroundColor 背景色。
     * @param fromBorderColor 枠線色。
     * @param fromZOrder Zオーダー。
     * @return 生成に成功した場合true。
     */
    bool createRectangle(
        string fromObjectName,
        int fromXDistance,
        int fromYDistance,
        int fromWidth,
        int fromHeight,
        color fromBackgroundColor,
        color fromBorderColor,
        int fromZOrder
    ) {
        if (!ObjectCreate(this.chartId, fromObjectName, OBJ_RECTANGLE_LABEL, 0, 0, 0)) {
            return false;
        }

        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_CORNER, this.corner);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_XDISTANCE, fromXDistance);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_YDISTANCE, fromYDistance);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_XSIZE, fromWidth);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_YSIZE, fromHeight);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_BGCOLOR, fromBackgroundColor);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_BORDER_TYPE, BORDER_FLAT);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_COLOR, fromBorderColor);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_BACK, false);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_SELECTABLE, false);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_SELECTED, false);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_HIDDEN, true);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_ZORDER, fromZOrder);

        return true;
    }

    /**
     * 固定位置ラベルを生成する。
     *
     * @param fromObjectName オブジェクト名。
     * @param fromLeftOffset パネル左端からの位置。
     * @param fromTopOffset パネル上端からの位置。
     * @param fromFontSize フォントサイズ。
     * @param fromColor 文字色。
     * @param fromText 表示文字列。
     * @param fromAnchor ラベルのアンカー位置。
     * @return 生成に成功した場合true。
     */
    bool createLabel(
        string fromObjectName,
        int fromLeftOffset,
        int fromTopOffset,
        int fromFontSize,
        color fromColor,
        string fromText,
        ENUM_ANCHOR_POINT fromAnchor = ANCHOR_LEFT_UPPER
    ) {
        if (!ObjectCreate(this.chartId, fromObjectName, OBJ_LABEL, 0, 0, 0)) {
            return false;
        }

        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_CORNER, this.corner);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_ANCHOR, fromAnchor);
        ObjectSetInteger(
            this.chartId,
            fromObjectName,
            OBJPROP_XDISTANCE,
            this.xDistance + fromLeftOffset
        );
        ObjectSetInteger(
            this.chartId,
            fromObjectName,
            OBJPROP_YDISTANCE,
            this.yDistance + fromTopOffset
        );
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_FONTSIZE, fromFontSize);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_COLOR, fromColor);
        ObjectSetString(this.chartId, fromObjectName, OBJPROP_FONT, this.fontName);
        ObjectSetString(this.chartId, fromObjectName, OBJPROP_TEXT, fromText);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_SELECTABLE, false);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_SELECTED, false);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_HIDDEN, true);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_ZORDER, 2);

        return true;
    }

    /**
     * 表示時間足数に応じて一覧列幅を設定する。
     *
     * 下位足で列数が増えた場合も左右パネルが横へ広がりすぎないようにする。
     *
     * @param fromTimeFrameCount 表示時間足数。
     */
    void configureColumnWidth(int fromTimeFrameCount) {
        this.columnWidth = 108;

        if (fromTimeFrameCount >= 8) {
            this.columnWidth = 86;

            return;
        }

        if (fromTimeFrameCount >= 7) {
            this.columnWidth = 96;
        }
    }

    /**
     * 時間足列数に応じたパネル横幅を取得する。
     *
     * @param fromCurrentTimeFrame 一覧基準の時間足。
     * @param fromTimeFrameCount 時間足列数。
     * @return パネル横幅。
     */
    int calculatePanelWidth(
        ENUM_TIMEFRAMES fromCurrentTimeFrame,
        int fromTimeFrameCount
    ) {
        int columnCount = fromTimeFrameCount
            + drawAlignedElliotAllListColumnTimeFrameStart;
        int width = (this.tableLeftOffset * 2)
            + (columnCount * this.columnWidth);

        if (fromCurrentTimeFrame != PERIOD_D1 && width < 800) {
            width = 800;
        }

        if (width < this.minimumPanelWidth) {
            width = this.minimumPanelWidth;
        }

        return width;
    }

    /**
     * BUY・SELL一覧を合わせた横幅を取得する。
     *
     * @return 左右一覧の合計横幅。
     */
    int getCombinedPanelWidth() {
        return (this.panelWidth * 2) + this.sectionGap;
    }

    /**
     * 指定方向のパネル左端位置を取得する。
     *
     * @param fromAlignType 対象方向。
     * @return 一覧全体の左端からの位置。
     */
    int getDirectionPanelLeftOffset(TrendAlignType fromAlignType) {
        if (fromAlignType == trendAlignSell) {
            return this.panelWidth + this.sectionGap;
        }

        return 0;
    }

    /**
     * 指定方向のオブジェクト名サフィックスを取得する。
     *
     * @param fromAlignType 対象方向。
     * @return BuyまたはSell。
     */
    string getDirectionObjectSuffix(TrendAlignType fromAlignType) {
        if (fromAlignType == trendAlignSell) {
            return "Sell";
        }

        return "Buy";
    }

    /**
     * 列の左端位置を取得する。
     *
     * @param fromColumnIndex 列番号。
     * @return パネル左端からの位置。
     */
    int getColumnLeftOffset(int fromColumnIndex) {
        return this.tableLeftOffset
            + this.cellLeftPadding
            + (fromColumnIndex * this.columnWidth);
    }

    /**
     * 列ヘッダー文字列を取得する。
     *
     * @param fromColumnIndex 列番号。
     * @param fromCurrentTimeFrame 表示時間足。
     * @param fromDisplayTimeFrames 表示対象時間足一覧。
     * @return 列ヘッダー文字列。
     */
    string getHeaderText(
        int fromColumnIndex,
        ENUM_TIMEFRAMES fromCurrentTimeFrame,
        const ENUM_TIMEFRAMES &fromDisplayTimeFrames[]
    ) {
        if (fromColumnIndex == drawAlignedElliotAllListColumnSymbol) {
            return "SYMBOL";
        }

        if (fromColumnIndex == drawAlignedElliotAllListColumnEntryPriority) {
            if (this.m15AlignmentGroup != m15ElliotAlignmentNone) {
                return "不一致";
            }

            if (this.sortType == ELLIOT_LIST_SORT_D1_ELLIOT_EMA
                    && fromCurrentTimeFrame == PERIOD_D1) {
                return "D1 RANK";
            }

            if (this.sortType == ELLIOT_LIST_SORT_H1_D1_ENTRY
                    && fromCurrentTimeFrame == PERIOD_H1) {
                return "D1 / ENTRY";
            }

            return "ENTRY";
        }

        int timeFrameIndex = fromColumnIndex
            - drawAlignedElliotAllListColumnTimeFrameStart;

        if (timeFrameIndex < 0 || ArraySize(fromDisplayTimeFrames) <= timeFrameIndex) {
            return "-";
        }

        return TimeUtil::convertTimeFrameToString(fromDisplayTimeFrames[timeFrameIndex]);
    }

    /**
     * 指定表示行のY位置を取得する。
     *
     * @param fromRowIndex 表示行番号。
     * @param fromBuyCount BUY行数。
     * @return パネル上端からの位置。
     */
    int getRowYDistance(int fromRowIndex, int fromBuyCount) {
        int localRowIndex = fromRowIndex;

        if (fromRowIndex >= fromBuyCount) {
            localRowIndex = fromRowIndex - fromBuyCount;
        }

        return this.firstGroupYDistance
            + this.groupHeight
            + (localRowIndex * this.rowHeight);
    }

    /**
     * 列ヘッダーのオブジェクト名を取得する。
     *
     * @param fromAlignType 対象方向。
     * @param fromColumnIndex 列番号。
     * @return オブジェクト名。
     */
    string getHeaderObjectName(
        TrendAlignType fromAlignType,
        int fromColumnIndex
    ) {
        return this.objectPrefix
            + "Header" + this.getDirectionObjectSuffix(fromAlignType)
            + "_" + IntegerToString(fromColumnIndex);
    }

    /**
     * セルのオブジェクト名を取得する。
     *
     * @param fromRowIndex 行番号。
     * @param fromColumnIndex 列番号。
     * @return オブジェクト名。
     */
    string getCellObjectName(int fromRowIndex, int fromColumnIndex) {
        return this.objectPrefix
            + "Row_" + IntegerToString(fromRowIndex)
            + "_Column_" + IntegerToString(fromColumnIndex);
    }

    /**
     * SYMBOLセル背景のオブジェクト名を取得する。
     *
     * @param fromRowIndex 行番号。
     * @return SYMBOLセル背景のオブジェクト名。
     */
    string getSymbolCellBackgroundObjectName(int fromRowIndex) {
        return this.objectPrefix
            + "Row_" + IntegerToString(fromRowIndex)
            + "_SymbolBackground";
    }

    /**
     * EMA200セルのオブジェクト名を取得する。
     *
     * @param fromRowIndex 行番号。
     * @param fromColumnIndex 列番号。
     * @return オブジェクト名。
     */
    string getEmaCellObjectName(int fromRowIndex, int fromColumnIndex) {
        return this.objectPrefix
            + "Row_" + IntegerToString(fromRowIndex)
            + "_EmaColumn_" + IntegerToString(fromColumnIndex);
    }

    /**
     * Fibonacciセルのオブジェクト名を取得する。
     *
     * @param fromRowIndex 行番号。
     * @param fromColumnIndex 列番号。
     * @return オブジェクト名。
     */
    string getFibonacciCellObjectName(int fromRowIndex, int fromColumnIndex) {
        return this.objectPrefix
            + "Row_" + IntegerToString(fromRowIndex)
            + "_FibonacciColumn_" + IntegerToString(fromColumnIndex);
    }

    /**
     * H1次点候補行のオブジェクト名を取得する。
     *
     * @param fromRowIndex 行番号。
     * @return オブジェクト名。
     */
    string getH1RunnerUpRowObjectName(int fromRowIndex) {
        return this.objectPrefix
            + "H1RunnerUpRow_" + IntegerToString(fromRowIndex);
    }

    /**
     * 一覧パネル専用オブジェクトを削除する。
     */
    void destroyObjects() {
        ObjectsDeleteAll(this.chartId, this.objectPrefix, 0, -1);
        ArrayResize(this.cellCache, 0);
        ArrayResize(this.waveTooltipCache, 0);
        this.cellCacheColumnCount = 0;
        this.created = false;
        this.createdRowCount = 0;
        this.createdBuyCount = 0;
        this.createdSellCount = 0;
        this.createdH1RunnerUpCount = 0;
        this.createdH1RunnerUpBuyCount = 0;
        this.createdH1RunnerUpSellCount = 0;
        this.createdH1RunnerUpPanelEnabled = false;
        this.createdCurrentTimeFrame = PERIOD_CURRENT;
        this.supplementalPanelTopOffset = 0;
        this.renderedHeight = 0;
    }
};

#endif

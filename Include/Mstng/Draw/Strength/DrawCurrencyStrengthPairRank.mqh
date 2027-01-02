//+------------------------------------------------------------------+
//|                                 DrawCurrencyStrengthPairRank.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"
#property strict

#ifndef MSTNG_DRAW_CURRENCY_STRENGTH_PAIR_RANK_MQH
#define MSTNG_DRAW_CURRENCY_STRENGTH_PAIR_RANK_MQH

#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Draw\Cache\DrawLayerOrder.mqh>
#include <Mstng\Draw\Chart\DrawChartRedrawBatch.mqh>
#include <Mstng\Draw\Info\DrawZigZagElliotInfoLayout.mqh>
#include <Mstng\Draw\Strength\PairRank\CurrencyStrengthRankConnections.mqh>
#include <Mstng\Draw\Strength\PairRank\CurrencyStrengthRankGrid.mqh>
#include <Mstng\Draw\Strength\PairRank\CurrencyStrengthRankLabels.mqh>
#include <Mstng\Draw\Strength\PairRank\CurrencyStrengthRankLayout.mqh>
#include <Mstng\Draw\Strength\PairRank\CurrencyStrengthRankRedrawState.mqh>
#include <Mstng\Strength\CurrencyStrengthCalculationProfile.mqh>
#include <Mstng\Strength\CurrencyStrengthExecutionInfo.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthPairRankInfo.mqh>

/**
 * 表示中の通貨ペアに対応する通貨強弱順位を共通の右情報欄へ描画する。
 */
class DrawCurrencyStrengthPairRank {
public:
    /**
     * 描画対象チャートを指定して初期化する。
     *
     * @param fromChartId 描画対象チャートID。0の場合はカレント。
     * @param fromXDistance チャート右端からの距離。
     * @param fromVoteWeightMode 通貨強弱の投票ウェイト方式。
     * @param fromChartPeriod M15専用の長中期差2または端順位判定を使う時間足。省略時は従来判定。
     */
    DrawCurrencyStrengthPairRank(
        long fromChartId = 0,
        int fromXDistance = 10,
        CurrencyStrengthVoteWeightMode fromVoteWeightMode =
            CURRENCY_STRENGTH_VOTE_WEIGHT_UNIFORM,
        ENUM_TIMEFRAMES fromChartPeriod = PERIOD_CURRENT
    ) {
        this.layout.chartId = fromChartId;
        this.redrawBatchDepth = 0;
        this.redrawPending = false;
        this.destroyLegacyObjects();

        string baseObjectPrefix =
            Constant::PREFIX_FIXED + "CurrencyStrengthPairRank";
        int instanceIndex = 0;
        this.layout.objectPrefix =
            baseObjectPrefix + IntegerToString(instanceIndex) + "_";

        while (ObjectFind(
                this.layout.chartId,
                this.layout.objectPrefix + "SourceBadge"
            ) >= 0) {
            instanceIndex++;
            this.layout.objectPrefix =
                baseObjectPrefix + IntegerToString(instanceIndex) + "_";
        }

        this.created = false;
        this.contentReady = false;
        this.pendingLabel = "";
        this.layout.initialize(fromXDistance);
        this.connections.initialize(GetPointer(this.layout), GetPointer(this.state));
        this.state.unavailable("", "");
        this.labels.initialize(GetPointer(this.layout), GetPointer(this.state), fromVoteWeightMode, fromChartPeriod);
        this.grid.initialize(GetPointer(this.layout));
        this.layout.calculateYDistance();
    }

    /**
     * 保持しているチャートオブジェクトを破棄する。
     */
    ~DrawCurrencyStrengthPairRank() {
        this.destroyObjects();
    }

    /**
     * 再描画要求の集約を開始する。入れ子の開始でも保留中の要求を維持する。
     */
    void beginRedrawBatch() {
        this.redrawBatchDepth++;
    }

    /**
     * 再描画要求の集約を終了し、最も外側の終了時に必要な場合だけ1回再描画する。
     *
     * @param fromForceRedraw 保留中の要求がなくても再描画する場合true。
     */
    void endRedrawBatch(bool fromForceRedraw = false) {
        if (fromForceRedraw) {
            this.redrawPending = true;
        }

        if (this.redrawBatchDepth > 0) {
            this.redrawBatchDepth--;
        }

        if (this.redrawBatchDepth == 0 && this.redrawPending) {
            DrawChartRedrawBatch::request(this.layout.chartId);
            this.redrawPending = false;
        }
    }

    /**
     * このパネルで実際に欠落した部品だけ次回描画で復旧する。
     * @return 表示済みの記録を無効にする場合true。
     */
    bool noticeRankDeletion(const string fromObjectName) {
        // 前面化で同名の部品を作り直した後に届く削除通知は無視する。
        if (!this.created || StringFind(fromObjectName, this.layout.objectPrefix) != 0
                || ObjectFind(this.layout.chartId, fromObjectName) >= 0) {
            return false;
        }

        this.layout.positionsReady = false;
        if (fromObjectName == this.layout.objectPrefix + "RankConnections") {
            return true;
        }

        this.contentReady = false;
        if (StringFind(fromObjectName, this.layout.objectPrefix + "RankGrid") == 0
                || (this.pendingLabel != "" && this.pendingLabel != fromObjectName)) {
            // 罫線の重なり順を保つ場合と複数欠落時はパネル単位で再生成する。
            this.created = false;
        } else {
            this.pendingLabel = fromObjectName;
        }

        return true;
    }

    /**
     * 表示中の通貨ペアに対応する順位を描画する。
     *
     * @param fromInfo 実行時通貨強弱情報。
     * @return 描画に成功した場合true。
     */
    bool draw(CurrencyStrengthExecutionInfo &fromInfo) {
        if (!fromInfo.isAvailable()) {
            return this.drawUnavailable(
                fromInfo.pairRankInfo.baseCurrency,
                fromInfo.pairRankInfo.quoteCurrency
            );
        }

        // 描画に失敗しても、再生成時は今回取得した状態を使用する。
        this.contentReady = false;
        this.layout.positionsReady = false;
        this.state.accept(fromInfo);
        if (!this.ensureCreated()) {
            return false;
        }

        if (!this.labels.drawRanks(fromInfo)) {
            return false;
        }

        if (!this.connections.updateRankConnections()) {
            return false;
        }

        if (!this.labels.drawTime(fromInfo)) {
            return false;
        }

        this.contentReady = true;
        this.state.hasRankData = true;
        this.requestRedraw();

        return true;
    }

    /**
     * 従来形式の順位情報を描画する。
     *
     * @param fromInfo 通貨ペア順位情報。
     * @return 描画に成功した場合true。
     */
    bool draw(CurrencyStrengthPairRankInfo &fromInfo) {
        CurrencyStrengthExecutionInfo executionInfo;
        executionInfo.reset();
        executionInfo.status = CURRENCY_STRENGTH_EXECUTION_STATUS_FOUND;
        executionInfo.targetM5BarTime = fromInfo.m5BarTime;
        executionInfo.sourceMode = "-";
        executionInfo.pairRankInfo = fromInfo;

        return this.draw(executionInfo);
    }

    /**
     * 順位を取得できない状態のパネルを描画する。
     *
     * @param fromBaseCurrency 基軸通貨名。
     * @param fromQuoteCurrency 決済通貨名。
     * @return 描画に成功した場合true。
     */
    bool drawUnavailable(string fromBaseCurrency, string fromQuoteCurrency) {
        this.contentReady = false;
        this.layout.positionsReady = false;
        this.state.unavailable(fromBaseCurrency, fromQuoteCurrency);
        if (!this.ensureCreated()) {
            return false;
        }

        if (!this.labels.drawUnavailable(fromBaseCurrency, fromQuoteCurrency)) {
            return false;
        }

        if (!this.connections.updateRankConnections()) {
            return false;
        }

        this.contentReady = true;
        this.requestRedraw();

        return true;
    }

    /**
     * 取得エラーを表示し、直前の順位表示を維持する。
     *
     * @return 描画に成功した場合true。
     */
    bool drawError() {
        this.state.lastDisplayError = true;
        // 途中失敗や個別削除の後は、エラーを重ねる前に順位と時刻も復元する。
        if (!this.contentReady) {
            if (!this.restoreContent()) {
                return false;
            }
        } else if (!this.ensureCreated()) {
            return false;
        }

        if (!this.labels.drawError()) {
            return false;
        }

        if (!this.connections.updateRankConnections()) {
            return false;
        }

        this.requestRedraw();

        return true;
    }

    /**
     * 最終表示内容を再生成し、他のチャート描画より前面へ戻す。
     *
     * @return 再描画に成功した場合true。
     */
    bool redrawOnTop() {
        // 再生成を要求し、旧オブジェクトの削除はcreate()へ集約する。
        this.created = false;
        if (!this.restoreContent()) {
            return false;
        }

        if (this.state.lastDisplayError) {
            return this.drawError();
        }

        return true;
    }

    /**
     * 他の表示用に予約した領域を設定し、重なる場合は右端位置を保って下へ移す。
     * 幅または高さが正でない領域を指定すると予約を解除する。
     *
     * @param fromLeft チャート左端からの予約領域左辺
     * @param fromTop チャート上端からの予約領域上辺
     * @param fromRight チャート左端からの予約領域右辺
     * @param fromBottom チャート上端からの予約領域下辺
     */
    void setReservedArea(int fromLeft, int fromTop, int fromRight, int fromBottom) {
        this.layout.reserve(fromLeft, fromTop, fromRight, fromBottom);
        this.reposition();
    }

    /**
     * チャートサイズと予約領域に合わせてパネルを再配置する。
     * 同じ基準位置へ配置済みの場合は座標設定と再描画要求を省略する。
     */
    void reposition() {
        this.layout.calculateYDistance();

        if (!this.created) {
            return;
        }

        if (this.layout.positionsReady
                && this.layout.lastPositionXDistance == this.layout.xDistance
                && this.layout.lastPositionYDistance == this.layout.yDistance) {
            return;
        }

        // 位置設定に失敗したヘルパーがfalseへ戻す。すべて成功した場合だけ位置を保存する。
        this.layout.positionsReady = true;
        this.grid.repositionRankGrid();
        this.connections.reposition();

        this.labels.reposition();

        if (this.layout.positionsReady) {
            this.layout.lastPositionXDistance = this.layout.xDistance;
            this.layout.lastPositionYDistance = this.layout.yDistance;
        }

        this.requestRedraw();
    }

    /**
     * 順位パネル専用のチャートオブジェクトを削除する。
     */
    void clear() {
        this.destroyObjects();
        this.state.unavailable("", "");
        this.requestRedraw();
    }

private:
    /** 共通の配置と予約領域。 */
    CurrencyStrengthRankLayout layout;

    /** 前面化時に復元する内容。 */
    CurrencyStrengthRankRedrawState state;

    /** 順位ごとの横線。 */
    CurrencyStrengthRankGrid grid;

    /** 期間間の順位接続線。 */
    CurrencyStrengthRankConnections connections;

    /** 順位と判定のラベル。 */
    CurrencyStrengthRankLabels labels;

    /** 再描画要求を集約する処理の入れ子の深さ。 */
    int redrawBatchDepth;

    /** 集約中に再描画を要求された場合true。 */
    bool redrawPending;

    /** パネル生成済みの場合true。 */
    bool created;

    /** エラー表示の下に残す順位または欠測表示を反映済みの場合true。 */
    bool contentReady;

    /** 単独で再生成するラベル名。 */
    string pendingLabel;

    /**
     * 保持している順位または欠測表示を復元し、取得エラーの有無を維持する。
     */
    bool restoreContent() {
        bool displayError = this.state.lastDisplayError;
        bool isSuccess = false;
        if (this.state.lastDisplayAvailable) {
            CurrencyStrengthExecutionInfo executionInfo;
            executionInfo = this.state.lastExecutionInfo;
            isSuccess = this.draw(executionInfo);
        } else {
            isSuccess = this.drawUnavailable(this.state.lastBaseCurrency, this.state.lastQuoteCurrency);
        }

        this.state.lastDisplayError = displayError;

        return isSuccess;
    }

    /**
     * 集約中は再描画を保留し、それ以外は直ちに再描画する。
     */
    void requestRedraw() {
        if (this.redrawBatchDepth > 0) {
            this.redrawPending = true;

            return;
        }

        DrawChartRedrawBatch::request(this.layout.chartId);
    }

    /**
     * 必要に応じて順位パネルを生成する。
     *
     * @return パネルを使用できる場合true。
     */
    bool ensureCreated() {
        if (this.created) {
            if (this.pendingLabel != "") {
                this.labels.invalidate();
                if (!this.labels.create(this.pendingLabel)) {
                    return false;
                }

                this.pendingLabel = "";
            }

            if (ObjectFind(this.layout.chartId, this.layout.objectPrefix + "RankConnections") < 0
                    || !this.connections.isAvailable()) {
                DrawLayerOrder::invalidate(frontStrength);
                return this.connections.createRankConnections();
            }

            return true;
        }

        return this.create();
    }

    /**
     * 順位パネルを生成する。
     *
     * @return 生成に成功した場合true。
     */
    bool create() {
        this.destroyObjects();

        this.layout.panelWidth = DrawZigZagElliotInfoLayout::getWidth();
        this.layout.calculateYDistance();

        if (!this.grid.createRankGrid() || !this.connections.createRankConnections()) {
            this.destroyObjects();

            return false;
        }

        if (!this.labels.create()) {
            this.destroyObjects();

            return false;
        }

        this.created = true;

        return true;
    }

    /**
     * 順位パネル専用オブジェクトを削除する。
     */
    void destroyObjects() {
        this.layout.positionsReady = false;
        this.contentReady = false;
        this.pendingLabel = "";
        this.connections.clear();
        ObjectsDeleteAll(this.layout.chartId, this.layout.objectPrefix, 0, -1);
        this.created = false;
        this.labels.invalidate();
        this.state.hasRankData = false;
    }

    /**
     * 旧版の共通プレフィックスで保存された順位パネルを削除する。
     */
    void destroyLegacyObjects() {
        ObjectsDeleteAll(
            this.layout.chartId,
            Constant::PREFIX_FIXED + "CurrencyStrengthPairRank_",
            0,
            -1
        );
    }
};

#endif // MSTNG_DRAW_CURRENCY_STRENGTH_PAIR_RANK_MQH

//+------------------------------------------------------------------+
//|                              CurrencyStrengthRankConnections.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_RANK_CONNECTIONS_MQH
#define MSTNG_CURRENCY_STRENGTH_RANK_CONNECTIONS_MQH

#include <Canvas\Canvas.mqh>
#include <Mstng\Constant\ConstantCurrency.mqh>
#include <Mstng\Draw\Strength\PairRank\CurrencyStrengthRankLayout.mqh>
#include <Mstng\Draw\Strength\PairRank\CurrencyStrengthRankRedrawState.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthPairRankInfo.mqh>

/**
 * 長中期と中短期の順位をつなぐキャンバスと反映済みの描画内容を管理する。
 */
class CurrencyStrengthRankConnections {
public:
    /**
     * 順位パネルの配置と表示状態を参照する。所有権は呼出元に残す。
     */
    void initialize(CurrencyStrengthRankLayout *fromLayout, CurrencyStrengthRankRedrawState *fromState) {
        this.layout = fromLayout;
        this.state = fromState;
        this.connectionsReady = false;
        this.lastConnectionsVisible = false;
        this.lastConnectionsDimmed = false;
        this.lastConnectionInfo.reset();
    }

    /**
     * 接続線のリソースが有効か確認する。
     */
    bool isAvailable() {
        return this.connectionCanvas.ResourceName() != "";
    }

    /**
     * 位置の変更に失敗した場合は次回に描き直す。
     */
    void reposition() {
        if (!this.isAvailable() || !this.positionRankConnections()) {
            this.layout.positionsReady = false;
            this.connectionsReady = false;
        }
    }

    /**
     * 所有するキャンバスを解放する。
     */
    void clear() {
        this.connectionCanvas.Destroy();
        this.connectionsReady = false;
    }

    /**
     * 順位罫線と文字の間へ透明な接続線Canvasを生成する。
     *
     * @return Canvasと固定属性を設定できた場合true。
     */
    bool createRankConnections() {
        this.layout.positionsReady = false;
        this.connectionsReady = false;
        this.connectionCanvas.Destroy();
        string objectName = this.layout.objectPrefix + "RankConnections";
        if (!this.connectionCanvas.CreateBitmapLabel(
                this.layout.chartId, 0, objectName, 0, 0,
                this.layout.panelWidth, this.layout.rankRowHeight * 8, COLOR_FORMAT_ARGB_NORMALIZE)) {
            this.connectionCanvas.Destroy();
            ObjectDelete(this.layout.chartId, objectName);

            return false;
        }

        if (!ObjectSetInteger(this.layout.chartId, objectName, OBJPROP_CORNER, this.layout.corner)
                || !ObjectSetInteger(this.layout.chartId, objectName, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER)
                || !ObjectSetInteger(this.layout.chartId, objectName, OBJPROP_BACK, false)
                || !ObjectSetInteger(this.layout.chartId, objectName, OBJPROP_SELECTABLE, false)
                || !ObjectSetInteger(this.layout.chartId, objectName, OBJPROP_SELECTED, false)
                || !ObjectSetInteger(this.layout.chartId, objectName, OBJPROP_HIDDEN, true)
                || !ObjectSetInteger(this.layout.chartId, objectName, OBJPROP_ZORDER, 0)
                || !ObjectSetString(this.layout.chartId, objectName, OBJPROP_TOOLTIP,
                    "同時点の長中期と中短期の順位を通貨色で接続。古いデータ・取得エラー時は薄く表示。")
                || !this.positionRankConnections()) {
            this.connectionCanvas.Destroy();

            return false;
        }

        return true;
    }

    /**
     * 通貨名・順位・有効性・減衰状態が変わった場合だけ接続線を更新する。
     * 未取得は透明にし、古いデータと取得エラーの前回値は同じ通貨色で薄く描く。
     *
     * @return 接続線の更新に成功、または変更不要の場合true。
     */
    bool updateRankConnections() {
        bool visible = this.state.lastDisplayAvailable && (!this.state.lastDisplayError || this.state.hasRankData);
        bool dimmed = this.state.lastDisplayError
            || (this.state.lastExecutionInfo.targetM5BarTime > 0
                && this.state.lastExecutionInfo.pairRankInfo.m5BarTime
                    != this.state.lastExecutionInfo.targetM5BarTime);
        if (this.isConnectionSnapshotCurrent(
                this.state.lastExecutionInfo.pairRankInfo, visible, dimmed)) {
            return true;
        }

        this.connectionsReady = false;
        if (!this.isAvailable() || !this.positionRankConnections()) {
            this.layout.positionsReady = false;

            return false;
        }

        this.connectionCanvas.Erase(0);
        if (visible) {
            uchar opacity = 230;
            if (dimmed) {
                opacity = 75;
            }

            this.drawRankConnection(this.state.lastExecutionInfo.pairRankInfo, true, opacity);
            this.drawRankConnection(this.state.lastExecutionInfo.pairRankInfo, false, opacity);
        }

        ResetLastError();
        this.connectionCanvas.Update(false);
        if (GetLastError() != 0) {
            return false;
        }

        this.lastConnectionInfo = this.state.lastExecutionInfo.pairRankInfo;
        this.lastConnectionsVisible = visible;
        this.lastConnectionsDimmed = dimmed;
        this.connectionsReady = true;

        return true;
    }

private:
    /** 所有元の順位パネルと共有する配置。 */
    CurrencyStrengthRankLayout *layout;

    /** 所有元が保持する直近の表示内容。 */
    CurrencyStrengthRankRedrawState *state;

    /** 通貨別の順位接続線を描く透明Canvas。 */
    CCanvas connectionCanvas;

    /** 接続線の描画内容を反映済みの場合true。 */
    bool connectionsReady;

    /** 最後に接続線へ反映した通貨名と4順位。 */
    CurrencyStrengthPairRankInfo lastConnectionInfo;

    /** 最後に接続線へ反映した順位の取得有無。 */
    bool lastConnectionsVisible;

    /** 最後に接続線を古いデータ・取得エラーの薄い色で描いた場合true。 */
    bool lastConnectionsDimmed;

    /**
     * 画面幅に追従する右上基準で接続線Canvasを配置する。
     *
     * @return 位置の設定に成功した場合true。
     */
    bool positionRankConnections() {
        string objectName = this.layout.objectPrefix + "RankConnections";

        bool isSuccess = ObjectSetInteger(this.layout.chartId, objectName, OBJPROP_XDISTANCE,
                this.layout.xDistance + this.layout.panelWidth)
            && ObjectSetInteger(this.layout.chartId, objectName, OBJPROP_YDISTANCE,
                this.layout.yDistance + this.layout.getRankGridTopOffset());
        if (!isSuccess) {
            this.layout.positionsReady = false;
        }

        return isSuccess;
    }

    /**
     * 接続線に必要な値だけを前回の成功内容と比較する。
     *
     * @param fromInfo 今回の通貨順位。
     * @param fromVisible 順位を取得できた場合true。
     * @param fromDimmed 古いデータ・取得エラーの場合true。
     * @return Canvasの再描画が不要な場合true。
     */
    bool isConnectionSnapshotCurrent(
        const CurrencyStrengthPairRankInfo &fromInfo,
        const bool fromVisible,
        const bool fromDimmed
    ) {
        return this.connectionsReady
            && this.lastConnectionsVisible == fromVisible
            && this.lastConnectionsDimmed == fromDimmed
            && this.lastConnectionInfo.baseCurrency == fromInfo.baseCurrency
            && this.lastConnectionInfo.quoteCurrency == fromInfo.quoteCurrency
            && this.lastConnectionInfo.baseLongMediumTermAverageRank == fromInfo.baseLongMediumTermAverageRank
            && this.lastConnectionInfo.baseMediumShortTermAverageRank == fromInfo.baseMediumShortTermAverageRank
            && this.lastConnectionInfo.quoteLongMediumTermAverageRank == fromInfo.quoteLongMediumTermAverageRank
            && this.lastConnectionInfo.quoteMediumShortTermAverageRank == fromInfo.quoteMediumShortTermAverageRank;
    }

    /**
     * 1通貨の長中期と中短期を5px相当の線と半径3pxの端点で結ぶ。
     * 同順位の列は端点を中央へ寄せ、上下4pxだけ分けて2色を区別する。
     *
     * @param fromInfo 今回の通貨順位。
     * @param fromBase 基軸通貨の場合true。
     * @param fromOpacity 通貨色の不透明度。
     */
    void drawRankConnection(
        const CurrencyStrengthPairRankInfo &fromInfo,
        const bool fromBase,
        const uchar fromOpacity
    ) {
        string currency = fromInfo.baseCurrency;
        int longRank = fromInfo.baseLongMediumTermAverageRank;
        int shortRank = fromInfo.baseMediumShortTermAverageRank;
        int tieOffset = -4;
        if (!fromBase) {
            currency = fromInfo.quoteCurrency;
            longRank = fromInfo.quoteLongMediumTermAverageRank;
            shortRank = fromInfo.quoteMediumShortTermAverageRank;
            tieOffset = 4;
        }

        if (currency == "" || !this.layout.isValidRank(longRank) || !this.layout.isValidRank(shortRank)) {
            return;
        }

        int leftX = this.layout.getColumnCenter(true) + 42;
        int rightX = this.layout.getColumnCenter(false) - 42;
        int leftY = this.layout.getRankTopOffset(longRank) - this.layout.getRankGridTopOffset() + 8;
        int rightY = this.layout.getRankTopOffset(shortRank) - this.layout.getRankGridTopOffset() + 8;
        if (fromInfo.baseLongMediumTermAverageRank == fromInfo.quoteLongMediumTermAverageRank) {
            leftX = this.layout.panelWidth / 2 - 12;
            leftY += tieOffset;
        }

        if (fromInfo.baseMediumShortTermAverageRank == fromInfo.quoteMediumShortTermAverageRank) {
            rightX = this.layout.panelWidth / 2 + 12;
            rightY += tieOffset;
        }

        uint lineColor = ColorToARGB(ConstantCurrency::getColor(currency), fromOpacity);
        // 透明度を保ち、急な傾きでも細くならないよう短い軸方向へ5本重ねる。
        for (int i = -2; i <= 2; i++) {
            if (MathAbs(rightY - leftY) > MathAbs(rightX - leftX)) {
                this.connectionCanvas.LineAA(leftX + i, leftY, rightX + i, rightY, lineColor);
            } else {
                this.connectionCanvas.LineAA(leftX, leftY + i, rightX, rightY + i, lineColor);
            }
        }

        this.connectionCanvas.FillCircle(leftX, leftY, 3, lineColor);
        this.connectionCanvas.FillCircle(rightX, rightY, 3, lineColor);
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_RANK_CONNECTIONS_MQH

//+------------------------------------------------------------------+
//|                                                   DrawZigZag.mqh |
//|                                  Copyright 2025, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2025, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#include <Mstng\Draw\DrawBase.mqh>
#include <Mstng\Draw\Wave\ZigZag\DrawZigZagLineCache.mqh>
#include <Mstng\Draw\Wave\ZigZag\ZigZagLineStyle.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>

/**
 * ZigZagラインを描画するクラス。
 */
class DrawZigZag : public DrawBase {
public:

    /**
     * デフォルトコンストラクタ。
     */
    DrawZigZag() {
        this.invalidateHistory();
    }

    /**
     * 市場コンテキストを指定して初期化する。
     *
     * @param fromMarketContext 描画対象の市場コンテキスト。
     */
    DrawZigZag(MarketContext &fromMarketContext) {
        this.initializeMarketContext(fromMarketContext);
        this.invalidateHistory();
    }

    /**
     * デストラクタ。
     */
    ~DrawZigZag() {
        this.lines.clear();
    }

    /**
     * 保持中の線と反映値を解放する。
     */
    void clear(const bool fromRebuild = false) {
        this.lines.clear(fromRebuild);
        this.invalidateHistory();
    }

    /**
     * 履歴の再計算後は、上位足の確定端点も現在足から再検索する。
     */
    void invalidateHistory() {
        this.linesApplied = false;
        this.latestBar = 0;
        this.barCount = 0;
        this.reuseUpper = false;
    }

    /**
     * Elliot全体のZigZagを描画する。
     *
     * @param fromElliotAll Elliot解析結果。
     * @param fromDeferCheck 定期的な消失確認を待機時に回す場合true
     */
    void draw(ElliotAll &fromElliotAll, const bool fromDeferCheck = false) {
        if (this.marketContext.symbolName != fromElliotAll.marketContext.symbolName
                || this.marketContext.timeFrame != fromElliotAll.marketContext.timeFrame) {
            this.invalidateHistory();
        }

        this.initializeMarketContext(fromElliotAll.marketContext);
        this.lines.begin();

        Elliot *elliot = fromElliotAll.getElliot(fromElliotAll.marketContext.timeFrame);

        if (elliot != NULL) {
            // 現在足の詳細線を描画した後、メイン波の開始点間を太線で重ねる。
            this.draw(elliot, false, ZigZagLineStyle::detailWidth(false));
            this.drawElliotWaveStartLines(elliot, ZigZagLineStyle::mainWidth());
        }

        // 上位足を最後に登録し、線の構成が変わっても従来の重なり順を維持する。
        if (fromElliotAll.marketContext.timeFrame < PERIOD_MN1) {
            Elliot *elliotHigher = fromElliotAll.getElliot(fromElliotAll.marketContext.timeFrame, 1);

            if (elliotHigher != NULL) {
                this.prepareUpperHistory();
                this.draw(elliotHigher, true, ZigZagLineStyle::detailWidth(true), true);
            }
        }

        DrawSyncScope syncScope(syncWave);
        this.linesApplied = this.lines.apply(fromDeferCheck);
        if (!this.linesApplied) {
            this.logger.error(__FUNCTION__, "ZigZag line update failed. Retry on next draw.");
        }
    }

    /**
     * 上位足の端点が未確定でも、今回要求した線をすべて反映できた場合true。
     */
    bool hasAppliedLines() const { return this.linesApplied; }

    /**
     * 端点検索と線の反映が完了し、再試行が不要な場合true。
     */
    bool isDrawComplete() const { return this.linesApplied && this.hasResolvedEndpoints(); }

    /**
     * 待機時に既存線の欠落を確認する。
     */
    bool needsRepair() {
        return this.lines.needsRepair();
    }

private:
    /** 直前の描画で全ての線を反映できた場合true。 */
    bool linesApplied;

    /** 描画順と線の反映値を保持する所有キャッシュ。 */
    DrawZigZagLineCache lines;

    /** 現在足系列の最新バー時刻。 */
    datetime latestBar;

    /** 前回確認した現在足系列の本数。 */
    int barCount;

    /** 同じ系列で確定した上位足の端点を再利用できる場合true。 */
    bool reuseUpper;

    /**
     * 上位足の端点検索を省けるか、描画ごとに一度だけ現在足系列で確認する。
     */
    void prepareUpperHistory() {
        datetime latest = iTime(this.marketContext.symbolName, this.marketContext.timeFrame, 0);
        int count = Bars(this.marketContext.symbolName, this.marketContext.timeFrame);
        this.reuseUpper = latest > 0 && count > 0 && latest == this.latestBar && count == this.barCount;
        this.latestBar = latest;
        this.barCount = count;
    }

    /**
     * ZigZagポイント間を結ぶラインを描画する。
     *
     * @param elliot 描画対象のElliot。
     * @param isOrg オリジナルZigZagを使う場合true。
     * @param lineSize ライン幅。
     * @param isUpper 上位足描画の場合true。
     */
    void draw(Elliot &elliot, bool isOrg, int lineSize, bool isUpper = false) {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);

        bool isDebugOutputEnabled = this.logger.isDebugOutputEnabled();

        if (isDebugOutputEnabled) {
            this.logger.debug(__FUNCTION__, StringFormat("elliot = %s", elliot.toString()));
            this.logger.debug(__FUNCTION__, StringFormat("isOrg = %s", (string)isOrg));
            this.logger.debug(__FUNCTION__, StringFormat("lineSize = %d", lineSize));
            this.logger.debug(__FUNCTION__, StringFormat("isUpper = %s", (string)isUpper));
        }

        string preObjectName;
        StringConcatenate(preObjectName, "ZigZag", elliot.marketContext.timeFrameLabel);

        CArrayObj *waveList = &(elliot.waveList);
        int waveListTotal = waveList.Total();

        if (isDebugOutputEnabled) {
            this.logger.debug(__FUNCTION__, StringFormat("waveListTotal = %d", waveListTotal));
        }

        for (int i = 0; i < waveListTotal; i++) {
            Wave *wave = waveList.At(i);
            CArrayObj *zigZagPointList;

            if (isOrg && elliot.marketContext.timeFrame != PERIOD_MN1) {
                zigZagPointList = &(wave.orgZigZagPointList);
            } else {
                zigZagPointList = &(wave.zigZagPointList);
            }

            LogUtil::printZigZagPointList(this.logger, __FUNCTION__, zigZagPointList);

            int zigZagPointCount = zigZagPointList.Total();

            for (int j = 0; j < zigZagPointCount - 1; j++) {
                ZigZagPoint *zigZagPointFrom = zigZagPointList.At(j);
                ZigZagPoint *zigZagPointTo = zigZagPointList.At(j + 1);
                this.requestLine(preObjectName, i, j, zigZagPointFrom, zigZagPointTo, lineSize,
                    isUpper, elliot.marketContext.timeFrame, isDebugOutputEnabled, __FUNCTION__);
            }
        }

        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);
    }

    /**
     * 現在足のElliott波動について、隣接するメイン波の開始点間を描画する。
     *
     * 1の開始点から2の開始点、2の開始点から3の開始点のように結ぶ。
     * 内部波動がある場合は、1.iや2.iで終わる線分の始点を使用する。
     * 最後の開始点から最新ポイントまでは、進行中のメイン波として描画する。
     *
     * @param elliot 描画対象のElliot。
     * @param lineSize ライン幅。
     */
    void drawElliotWaveStartLines(Elliot &elliot, int lineSize) {
        string preObjectName;
        StringConcatenate(preObjectName, "ZigZagMain", elliot.marketContext.timeFrameLabel);

        CArrayObj *waveList = &(elliot.waveList);

        for (int i = 0; i < waveList.Total(); i++) {
            Wave *wave = waveList.At(i);
            CArrayObj *zigZagPointList = &(wave.zigZagPointList);
            ZigZagPoint *waveStartPoint = NULL;
            int lineIndex = 0;

            for (int j = 0; j < zigZagPointList.Total() - 1; j++) {
                ZigZagPoint *zigZagPointFrom = zigZagPointList.At(j);
                ZigZagPoint *zigZagPointTo = zigZagPointList.At(j + 1);

                if (!this.isElliotWaveStart(zigZagPointTo)) {
                    continue;
                }

                if (waveStartPoint != NULL) {
                    this.requestLine(preObjectName, i, lineIndex, waveStartPoint, zigZagPointFrom, lineSize);

                    lineIndex++;
                }

                waveStartPoint = zigZagPointFrom;
            }

            if (waveStartPoint != NULL && zigZagPointList.Total() > 0) {
                ZigZagPoint *latestPoint = zigZagPointList.At(zigZagPointList.Total() - 1);

                if (latestPoint != NULL
                        && (latestPoint.barTime != waveStartPoint.barTime
                            || latestPoint.rate != waveStartPoint.rate)) {
                    this.requestLine(preObjectName, i, lineIndex, waveStartPoint, latestPoint, lineSize);
                }
            }
        }
    }

    /**
     * 詳細線・主波・上位足の要求を登録する。元の端点が変わらない線は名前生成を省略する。
     * 上位足は現在足への変換が両端とも成功し、形成中の足を含まない場合だけ次回も使う。
     */
    void requestLine(const string fromPrefix, const int fromWaveIndex, const int fromLineIndex,
            ZigZagPoint &fromStartPoint, ZigZagPoint &fromEndPoint, const int fromLineSize,
            const bool fromUpper = false, const ENUM_TIMEFRAMES fromTimeFrame = PERIOD_CURRENT,
            const bool fromDebug = false, const string fromMethod = "") {
        datetime startTime = fromStartPoint.barTime;
        datetime endTime = fromEndPoint.barTime;
        double startPrice = fromStartPoint.rate;
        double endPrice = fromEndPoint.rate;
        bool buy = this.isBuy(startPrice, endPrice);
        color lineColor = this.getLineColor(buy, fromUpper);
        if (!fromDebug && (!fromUpper || this.reuseUpper)
                && this.lines.reuse(fromPrefix, fromWaveIndex, fromLineIndex, startTime, startPrice,
                    endTime, endPrice, lineColor, fromLineSize)) {
            return;
        }

        string objectName = fromPrefix + "_i" + StringUtil::zeroPadding(fromWaveIndex, 2)
            + "_j" + StringUtil::zeroPadding(fromLineIndex, 2);
        if (fromDebug) {
            this.logger.debug(fromMethod, objectName);
        }

        string reusablePrefix = fromPrefix;
        if (fromUpper) {
            startTime = this.getDatetime(fromTimeFrame, startTime, startPrice, buy, true);
            bool startMatched = this.datetimeMatched;
            endTime = this.getDatetime(fromTimeFrame, endTime, endPrice, buy, false);
            if (!startMatched || !this.datetimeMatched || this.barCount <= 0
                    || startTime >= this.latestBar || endTime >= this.latestBar) {
                reusablePrefix = "";
            }
        }

        this.lines.add(objectName, startTime, startPrice, endTime, endPrice, lineColor, fromLineSize,
            reusablePrefix, fromWaveIndex, fromLineIndex, fromStartPoint.barTime, fromEndPoint.barTime);
    }

    /**
     * 指定ポイントで終わる線分がElliott波動の先頭か判定する。
     *
     * 未分割の1、2、3など、または分割された1.i、3.iなどを先頭とする。
     *
     * @param fromZigZagPoint 判定対象ポイント。
     * @return Elliott波動の先頭の場合true。
     */
    bool isElliotWaveStart(ZigZagPoint &fromZigZagPoint) {
        return ZigZagLineStyle::isMainStart(fromZigZagPoint.elliotIndex, fromZigZagPoint.subElliotIndex);
    }

    /**
     * 描画色を取得する。
     *
     * @param isBuy 上昇波の場合true。
     * @param isUpper 上位足描画の場合true。
     * @return 描画色。
     */
    color getLineColor(bool isBuy, bool isUpper) {
        return ZigZagLineStyle::lineColor(isBuy, isUpper);
    }

};

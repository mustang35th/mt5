//+------------------------------------------------------------------+
//|                               ElliotReanalysisNarrowWaveBase.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_REANALYSIS_NARROW_WAVE_BASE_MQH
#define MSTNG_ELLIOT_REANALYSIS_NARROW_WAVE_BASE_MQH

#include <Mstng\Elliot\Analysis\ElliotBase.mqh>
#include <Mstng\Elliot\Reanalysis\ElliotReanalysisWaveList.mqh>

/**
 * 隣接する波動の値幅を基準に再分析する左右共通の処理。
 */
class ElliotReanalysisNarrowWaveBase : public ElliotBase {
public:
    /**
     * 各方向の開始位置から最初の対象を探し、1件だけ再分析する。
     */
    bool analyze() {
        this.reanalysisPerformed = false;
        LogUtil::printMethodStart(this.logger, __FUNCTION__);

        int waveTotal = this.waveList.Total();
        if (this.logger.isDebugOutputEnabled()) {
            this.logger.debug(__FUNCTION__, StringFormat("waveTotal = %d", waveTotal));
        }

        if (waveTotal < 2) {
            this.logger.debug(__FUNCTION__, "対象外");
            LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);

            return true;
        }

        int startIndex = 0;
        if (this.fromRightSide) {
            startIndex = 1;
        }

        for (int i = startIndex; i < waveTotal - 1; i++) {
            double high = 0.0;
            double low = 0.0;
            if (!this.isTarget(i, high, low)) {
                continue;
            }

            this.reanalysisPerformed = true;
            if (!this.reanalyze(i, high, low)) {
                this.logger.error(__FUNCTION__, "reanalyze false");
                LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);

                return false;
            }

            break;
        }

        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);

        return true;
    }

    /**
     * 直前の分析処理で再分析対象を検出したかを返す。
     *
     * @return 対象を検出して再分析を試行した場合true。成否とは別に保持する
     */
    bool wasReanalysisPerformed() const {
        return this.reanalysisPerformed;
    }

protected:
    /**
     * 左右それぞれの隣接波から対象と基準値幅を決める。
     */
    virtual bool isTarget(int waveIndex, double &fromHigh, double &fromLow) = 0;

    /**
     * 市場コンテキストおよび元Wave一覧を初期化する。
     *
     * @param fromMarketContext 再分析対象の市場コンテキスト
     * @param fromWaveList 再分析対象Wave一覧
     * @param fromRight 右側からポイントを検査する場合true。
     */
    void initialize(MarketContext &fromMarketContext, CArrayObj &fromWaveList, const bool fromRight) {
        this.fromRightSide = fromRight;
        this.logger.setLevel(LOG_INFO);
        this.reanalysisPerformed = false;

        this.init(fromMarketContext);

        LogUtil::printMethodStart(this.logger, __FUNCTION__);

        WaveUtil::copyWaveList(fromWaveList, this.waveList);

        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);
    }

    /**
     * 左右それぞれの走査範囲に、基準値幅内の隣接2点があるか確認する。
     */
    bool isNarrowWave(int waveIndex, double high, double low) {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);

        bool isDebugOutputEnabled = this.logger.isDebugOutputEnabled();

        if (isDebugOutputEnabled) {
            this.logger.debug(__FUNCTION__, StringFormat("waveIndex = %d", waveIndex));
        }

        bool isNarrowWave = false;

        Wave *wave = this.waveList.At(waveIndex);
        CArrayObj *points = &(wave.zigZagPointList);
        int count = points.Total();

        // 左は先頭から末尾を除外、右は末尾の1つ手前から先頭を除外して走査する。
        int index = 0;
        int step = 1;
        if (this.fromRightSide) {
            index = count - 2;
            step = -1;
        }

        while ((step > 0 && index < count - 2) || (step < 0 && index > 1)) {
            ZigZagPoint *point = points.At(index);
            ZigZagPoint *adjacent = points.At(index + step);
            if (this.isBetweenHighAndLow(high, low, point.rate)
                    && this.isBetweenHighAndLow(high, low, adjacent.rate)) {
                isNarrowWave = true;
                break;
            }

            index += step;
        }

        if (isDebugOutputEnabled) {
            this.logger.debug(__FUNCTION__, StringFormat("isNarrowWave = %s", (string)isNarrowWave));
        }
        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);

        return isNarrowWave;
    }

private:
    /** 直前の分析処理で再分析を試行した場合true。 */
    bool reanalysisPerformed;

    /** 右側の隣接波を基準にする場合true。 */
    bool fromRightSide;

    /**
     * 対象の1波を置き換え、更新したポイント列で再分析する。
     */
    bool reanalyze(int fromWaveIndex, double fromHigh, double fromLow) {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);
        if (this.logger.isDebugOutputEnabled()) {
            this.logger.debug(__FUNCTION__, StringFormat("waveIndex = %d", fromWaveIndex));
        }

        CArrayObj points;
        Wave *current = this.waveList.At(fromWaveIndex);
        this.buildReanalysisPoints(current, fromHigh, fromLow, points);
        LogUtil::printZigZagPointList(this.logger, __FUNCTION__, points);

        ElliotReanalysisWaveList::replaceWaveRange(this.logger, this.marketContext, this.waveList,
            fromWaveIndex, 1, points, current.isMotive, current.isUptrend);
        if (!this.makeZigZagPointListAndReanalyze()) {
            this.logger.error(__FUNCTION__, "makeZigZagPointListAndReanalyze false");
            LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);

            return false;
        }

        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);

        return true;
    }

    /**
     * 両端を保持し、基準側から連続して値幅内にある中間点だけを除外する。
     * 右側の逆向き走査では先頭に挿入し、元の並びを維持する。
     */
    void buildReanalysisPoints(Wave &fromWaveCurrent, double fromHigh, double fromLow, CArrayObj &fromResult) {
        CArrayObj *points = &(fromWaveCurrent.zigZagPointList);
        int count = points.Total();
        ZigZagPoint *first = points.At(0);
        ZigZagPoint *latest = fromWaveCurrent.getLatestPoint();
        if (this.fromRightSide) {
            ZigZagPointUtil::insertPoint(fromResult, latest);
        } else {
            ZigZagPointUtil::addPoint(fromResult, first);
        }

        bool outsideFound = false;
        for (int i = 1; i < count - 1; i++) {
            int index = i;
            if (this.fromRightSide) {
                index = count - 1 - i;
            }

            ZigZagPoint *point = points.At(index);
            if (!outsideFound && this.isBetweenHighAndLow(fromHigh, fromLow, point.rate)) {
                continue;
            }

            outsideFound = true;
            if (this.fromRightSide) {
                ZigZagPointUtil::insertPoint(fromResult, point);
            } else {
                ZigZagPointUtil::addPoint(fromResult, point);
            }
        }

        if (this.fromRightSide) {
            ZigZagPointUtil::insertPoint(fromResult, first);
        } else {
            ZigZagPointUtil::addPoint(fromResult, latest);
        }
    }
};

#endif // MSTNG_ELLIOT_REANALYSIS_NARROW_WAVE_BASE_MQH

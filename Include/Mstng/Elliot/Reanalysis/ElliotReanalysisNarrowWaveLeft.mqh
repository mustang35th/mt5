//+------------------------------------------------------------------+
//|                               ElliotReanalysisNarrowWaveLeft.mqh |
//|                                  Copyright 2025, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2025, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#include <Mstng\Elliot\Reanalysis\ElliotReanalysisNarrowWaveBase.mqh>

/**
 * 左側Waveの値幅内に収まる狭い波動を再分析するクラス。
 *
 * 対象Waveと1つ前のWaveが異なる方向の場合に、前Wave終端の高値・安値内で
 * 連続するポイントを除外し、Wave一覧を再構築する。
 * 対象Waveの先頭側を調整して、左側Waveとの重なりを整理する。
 */
class ElliotReanalysisNarrowWaveLeft : public ElliotReanalysisNarrowWaveBase {
public:
    /**
     * シンボル、時間足および元Wave一覧を指定して初期化する。
     *
     * @param fromSymbolName 分析対象シンボル
     * @param fromTimeFrame 分析対象時間足
     * @param fromWaveList 再分析対象Wave一覧
     */
    ElliotReanalysisNarrowWaveLeft(string fromSymbolName, ENUM_TIMEFRAMES fromTimeFrame, CArrayObj &fromWaveList) {
        MarketContext context(fromSymbolName, fromTimeFrame);
        this.initialize(context, fromWaveList, false);
    }

    /**
     * 市場コンテキストおよび元Wave一覧を指定して初期化する。
     *
     * @param fromMarketContext 再分析対象の市場コンテキスト
     * @param fromWaveList 再分析対象Wave一覧
     */
    ElliotReanalysisNarrowWaveLeft(MarketContext &fromMarketContext, CArrayObj &fromWaveList) {
        this.initialize(fromMarketContext, fromWaveList, false);
    }

    /**
     * デストラクタ。
     */
    ~ElliotReanalysisNarrowWaveLeft() {
    }

protected:
    /**
     * 指定Waveが左側基準の再分析対象か判定する。
     *
     * 1つ前のWaveと異方向で、前Wave終端の値幅内に連続ポイントがある場合に
     * 再分析対象とする。
     *
     * @param waveIndex 判定対象Wave位置
     * @param fromHigh 判定に使用した高値。戻り値がtrueの場合に再分析で使用する
     * @param fromLow 判定に使用した安値。戻り値がtrueの場合に再分析で使用する
     * @return 前Waveと異方向で狭い波動を含む場合true
     */
    virtual bool isTarget(int waveIndex, double &fromHigh, double &fromLow) override {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);

        bool isDebugOutputEnabled = this.logger.isDebugOutputEnabled();


        if (isDebugOutputEnabled) {
            this.logger.debug(__FUNCTION__, StringFormat("waveIndex = %d", waveIndex));
        }

        bool isTarget = false;

        if (!this.isSameTrendBeforeWave(waveIndex)) {
            this.setHighLowAtBeforeWave(waveIndex, fromHigh, fromLow);

            if (this.isNarrowWave(waveIndex, fromHigh, fromLow)) {
                isTarget = true;
            }
        }

        if (isDebugOutputEnabled) {
            this.logger.debug(__FUNCTION__, StringFormat("isTarget = %s", (string)isTarget));
        }
        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);

        return isTarget;
    }

private:
    /**
     * 対象Waveに基準値幅内の連続2ポイントがあるか判定する。
     *
     * 前Wave終端の高値と安値の内側に、対象Wave内の隣接ポイントが
     * 2つ続けて入る場合に狭い波動とみなす。
     *
     * @param waveIndex 判定対象Wave位置
     * @param high 基準高値
     * @param low 基準安値
     * @return 値幅内に連続2ポイントがある場合true
     */
    bool isNarrowWave(int waveIndex, double high, double low) {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);

        bool isDebugOutputEnabled = this.logger.isDebugOutputEnabled();

        if (isDebugOutputEnabled) {
            this.logger.debug(__FUNCTION__, StringFormat("waveIndex = %d", waveIndex));
        }

        bool isNarrowWave = false;

        Wave *wave = this.waveList.At(waveIndex);
        CArrayObj *fromZigZagPointList = &(wave.zigZagPointList);

        for (int i = 0; i < fromZigZagPointList.Total() - 2; i++) {
            ZigZagPoint *zigZagPoint = fromZigZagPointList.At(i);
            ZigZagPoint *zigZagPointNext = fromZigZagPointList.At(i + 1);

            if (this.isBetweenHighAndLow(high, low, zigZagPoint.rate)
                    && this.isBetweenHighAndLow(high, low, zigZagPointNext.rate)) {
                isNarrowWave = true;
                break;
            }
        }

        if (isDebugOutputEnabled) {
            this.logger.debug(__FUNCTION__, StringFormat("isNarrowWave = %s", (string)isNarrowWave));
        }
        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);

        return isNarrowWave;
    }


};

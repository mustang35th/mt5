//+------------------------------------------------------------------+
//|                                                  ZigZagLogic.mqh |
//|                                  Copyright 2025, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2025, MetaQuotes Ltd."
#property link      "https://www.mql5.com"
#property version   "1.17" // バージョンを更新

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Elliot\ZigZag\ZigZagPriceData.mqh>
#include <Mstng\Log\LogUtil.mqh>

/**
 * ZigZagの山・谷を確定する際の探索状態を定義する。
 */
enum EnSearchMode {
    Extremum = 0, // 最初の極値を検索中
    Peak = 1,     // 次の山（Peak）を検索中
    Bottom = -1   // 次の谷（Bottom）を検索中
};

/**
 * 高値・安値データからZigZagの山と谷を算出する。
 *
 * 極値候補の抽出と交互性の判定を行い、価格および探索結果を公開バッファへ格納する。
 */
class ZigZagLogic {
public:
    /** 計算対象の市場コンテキスト。 */
    MarketContext marketContext;

    /** ZigZagの山・谷の価格を格納する計算結果バッファ。 */
    double zigZagBuffer[];

    /** 各バーで確定した山・谷の探索モードを格納するバッファ。 */
    int searchModeBuffer[];
    
    /**
     * シンボル、時間足およびZigZagパラメータを指定して初期化する。
     *
     * @param fromSymbol シンボル名
     * @param fromPeriod 時間足
     * @param fromDepth 探索深さ
     * @param fromDeviation 偏差
     * @param fromBackstep バックステップ
     */
    ZigZagLogic(string fromSymbol, ENUM_TIMEFRAMES fromPeriod, int fromDepth, int fromDeviation, int fromBackstep) {
        MarketContext context(fromSymbol, fromPeriod);
        this.initialize(context, fromDepth, fromDeviation, fromBackstep);
    }

    /**
     * 市場コンテキストとZigZagパラメータを指定して初期化する。
     *
     * @param fromMarketContext 計算対象の市場コンテキスト
     * @param fromDepth 探索深さ
     * @param fromDeviation 偏差
     * @param fromBackstep バックステップ
     */
    ZigZagLogic(
        MarketContext &fromMarketContext,
        int fromDepth,
        int fromDeviation,
        int fromBackstep
    ) {
        this.initialize(fromMarketContext, fromDepth, fromDeviation, fromBackstep);
    }

    /**
     * デストラクタ。
     */
    ~ZigZagLogic() {
    }

    /**
     * 計算対象の市場コンテキストを設定する。
     *
     * 旧市場の計算バッファを破棄し、point値とLoggerを更新する。
     *
     * @param fromMarketContext 計算対象の市場コンテキスト
     */
    void setMarketContext(MarketContext &fromMarketContext) {
        ArrayResize(this.zigZagBuffer, 0);
        ArrayResize(this.searchModeBuffer, 0);
        ArrayResize(this.highMapBuffer, 0);
        ArrayResize(this.lowMapBuffer, 0);

        this.marketContext = fromMarketContext;
        this.logger.setMarketContext(this.marketContext);
        this.pointSize = this.marketContext.getPoint();

        if (this.pointSize <= 0.0) {
            Print("Error: Failed to get SYMBOL_POINT for ", this.marketContext.symbolName);
            this.pointSize = 0.00001;
        }
    }

    /**
     * 対象市場の高値・安値からZigZagを計算する。
     *
     * @param fromRatesTotal 取得および計算の対象とする最大バー数
     * @param fromPriceData 今回の波動分析に共有する価格系列。NULLは従来の個別取得。
     * @return 実際に計算したバー数。価格データを取得できない場合は0
     */
    int calculate(int fromRatesTotal, ZigZagPriceData *fromPriceData = NULL) {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);

        if (fromRatesTotal <= 0
                || this.depth <= 0
                || this.backstep < 0
                || this.backstep >= this.depth) {
            this.logger.error(
                __FUNCTION__,
                StringFormat(
                    "Invalid calculation parameters. ratesTotal=%d depth=%d backstep=%d",
                    fromRatesTotal,
                    this.depth,
                    this.backstep
                )
            );

            return 0;
        }
        
        int ratesTotal = fromRatesTotal;
        int availableBars = Bars(this.marketContext.symbolName, this.marketContext.timeFrame);
        if (availableBars > 0 && availableBars < ratesTotal
                && SeriesInfoInteger(this.marketContext.symbolName, this.marketContext.timeFrame, SERIES_SYNCHRONIZED)) {
            // 同期済みでも月足などは上限未満の場合がある。存在する本数だけを要求する。
            ratesTotal = availableBars;
        }

        // データの取得
        double high[];
        double low[];
        
        int copiedHigh = 0;
        int copiedLow = 0;
        int highError = 0;
        int lowError = 0;
        if (fromPriceData != NULL) {
            ResetLastError();
            int loaded = fromPriceData.load(this.marketContext, ratesTotal);
            highError = GetLastError();
            lowError = highError;
            copiedHigh = fromPriceData.copyHighLow(loaded, high, low);
            copiedLow = copiedHigh;
        } else {
            ResetLastError();
            copiedHigh = CopyHigh(this.marketContext.symbolName, this.marketContext.timeFrame, 0, ratesTotal, high);
            highError = GetLastError();

            ResetLastError();
            copiedLow = CopyLow(this.marketContext.symbolName, this.marketContext.timeFrame, 0, ratesTotal, low);
            lowError = GetLastError();
        }

        // 本数が異なると古い側の開始位置がずれるため、高値と安値を組み合わせない。
        if (copiedHigh <= 0 || copiedLow <= 0 || copiedHigh != copiedLow) {
            long synchronized = 0;
            SeriesInfoInteger(
                this.marketContext.symbolName,
                this.marketContext.timeFrame,
                SERIES_SYNCHRONIZED,
                synchronized
            );
            availableBars = Bars(
                this.marketContext.symbolName,
                this.marketContext.timeFrame
            );

            this.logger.error(
                __FUNCTION__,
                StringFormat(
                    "Failed to copy high/low data. requested=%d copiedHigh=%d highError=%d copiedLow=%d lowError=%d bars=%d synchronized=%d",
                    ratesTotal,
                    copiedHigh,
                    highError,
                    copiedLow,
                    lowError,
                    availableBars,
                    (int)synchronized
                )
            );
            
            return 0;
        }
        
        // 実際にコピーできたバー数に調整
        ratesTotal = MathMin(copiedHigh, copiedLow);
        
        if (this.logger.isDebugOutputEnabled()) {
            this.logger.debug(__FUNCTION__, StringFormat("ratesTotal = %d", ratesTotal));
        }

        if (ratesTotal <= this.depth) {
            this.logger.error(
                __FUNCTION__,
                StringFormat(
                    "Insufficient bars. ratesTotal=%d depth=%d",
                    ratesTotal,
                    this.depth
                )
            );

            return 0;
        }

        // 実コピー本数に合わせて各バッファを確保する。
        int zigZagResizeResult = ArrayResize(this.zigZagBuffer, ratesTotal);
        int searchModeResizeResult = ArrayResize(this.searchModeBuffer, ratesTotal);
        int highMapResizeResult = ArrayResize(this.highMapBuffer, ratesTotal);
        int lowMapResizeResult = ArrayResize(this.lowMapBuffer, ratesTotal);

        if (zigZagResizeResult != ratesTotal
                || searchModeResizeResult != ratesTotal
                || highMapResizeResult != ratesTotal
                || lowMapResizeResult != ratesTotal) {
            this.logger.error(
                __FUNCTION__,
                StringFormat(
                    "Failed to resize buffers. requested=%d results=%d/%d/%d/%d sizes=%d/%d/%d/%d",
                    ratesTotal,
                    zigZagResizeResult,
                    searchModeResizeResult,
                    highMapResizeResult,
                    lowMapResizeResult,
                    ArraySize(this.zigZagBuffer),
                    ArraySize(this.searchModeBuffer),
                    ArraySize(this.highMapBuffer),
                    ArraySize(this.lowMapBuffer)
                )
            );

            return 0;
        }

        ArrayInitialize(this.zigZagBuffer, 0.0);
        ArrayInitialize(this.searchModeBuffer, 0);
        ArrayInitialize(this.highMapBuffer, false);
        ArrayInitialize(this.lowMapBuffer, false);
        this.buildExtremumMaps(high, low, ratesTotal);

        // 抽出済みの候補を古い足から順に確認して山と谷を確定する。
        int extremeSearch = Extremum;
        int lastHighPos = 0;
        int lastLowPos = 0;
        double lastHigh = 0.0;
        double lastLow = 0.0;

        for (int shift = this.depth; shift < ratesTotal; shift++) {
            switch (extremeSearch) {
                case Extremum:
                    if (lastLow == 0.0 && lastHigh == 0.0) {
                        if (this.highMapBuffer[shift]) {
                            lastHigh = high[shift];
                            lastHighPos = shift;
                            extremeSearch = Bottom;
                            this.zigZagBuffer[shift] = lastHigh;
                            this.searchModeBuffer[shift] = Peak;
                        }
                        
                        if (this.lowMapBuffer[shift]) {
                            lastLow = low[shift];
                            lastLowPos = shift;
                            extremeSearch = Peak;
                            this.zigZagBuffer[shift] = lastLow;
                            this.searchModeBuffer[shift] = Bottom;
                        }
                    }
                    break;
                    
                case Peak:
                    if (this.lowMapBuffer[shift] && low[shift] < lastLow && !this.highMapBuffer[shift]) {
                        this.zigZagBuffer[lastLowPos] = 0.0;
                        lastLowPos = shift;
                        lastLow = low[shift];
                        this.zigZagBuffer[shift] = lastLow;
                        this.searchModeBuffer[shift] = Bottom;
                    }
                    
                    if (this.highMapBuffer[shift] && !this.lowMapBuffer[shift]) {
                        lastHigh = high[shift];
                        lastHighPos = shift;
                        this.zigZagBuffer[shift] = lastHigh;
                        extremeSearch = Bottom;
                        this.searchModeBuffer[shift] = Peak;
                    }
                    break;
                    
                case Bottom:
                    if (this.highMapBuffer[shift] && high[shift] > lastHigh && !this.lowMapBuffer[shift]) {
                        this.zigZagBuffer[lastHighPos] = 0.0;
                        lastHighPos = shift;
                        lastHigh = high[shift];
                        this.zigZagBuffer[shift] = lastHigh;
                        
                        this.searchModeBuffer[shift] = Peak;
                    }
                    
                    if (this.lowMapBuffer[shift] && !this.highMapBuffer[shift]) {
                        lastLow = low[shift];
                        lastLowPos = shift;
                        this.zigZagBuffer[shift] = lastLow;
                        extremeSearch = Peak;
                        
                        this.searchModeBuffer[shift] = Bottom;
                    }
                    break;
            }
        }
        
        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);

        return ratesTotal;
    }

private:
    /** 処理経過およびエラー出力用ロガー。 */
    Logger logger;
    
    /** 極値探索に使用する対象バー数。 */
    int depth;

    /** 極値候補を除外する最小価格差。 */
    int deviation;

    /** 過去の極値候補を無効化する確認バー数。 */
    int backstep;

    /** 対象シンボルの1ポイントの価格。 */
    double pointSize;

    /** 高値候補の有無。候補価格は取得済みの高値配列を参照する。 */
    bool highMapBuffer[];

    /** 安値候補の有無。候補価格は取得済みの安値配列を参照する。 */
    bool lowMapBuffer[];

    /**
     * 市場コンテキスト、互換用フィールドおよびZigZagパラメータを初期化する。
     *
     * @param fromMarketContext 計算対象の市場コンテキスト
     * @param fromDepth 探索深さ
     * @param fromDeviation 偏差
     * @param fromBackstep バックステップ
     */
    void initialize(
        MarketContext &fromMarketContext,
        int fromDepth,
        int fromDeviation,
        int fromBackstep
    ) {
        this.logger.setLevel(LOG_INFO);

        // 既存利用箇所との互換性を維持する
        this.depth = fromDepth;
        this.deviation = fromDeviation;
        this.backstep = fromBackstep;
        this.setMarketContext(fromMarketContext);
    }
    
    /**
     * 時系列順の高値・安値から山と谷の候補を抽出し、近接する過去の候補を補正する。
     * 極値の探索位置は今回の候補抽出中だけ再利用する。
     */
    void buildExtremumMaps(const double &fromHigh[], const double &fromLow[], const int fromRatesTotal) {
        double lastHigh = 0.0;
        double lastLow = 0.0;
        int lowestIndex = -1;
        int highestIndex = -1;

        for (int shift = this.depth; shift < fromRatesTotal; shift++) {
            int expired = shift - this.depth;

            // 同値なら従来の逆順探索と同じく最新側を採用し、非数値が絡む場合は全探索に戻す。
            if (lowestIndex <= expired || !MathIsValidNumber(fromLow[shift]) || !MathIsValidNumber(fromLow[lowestIndex])) {
                lowestIndex = this.getLowestIndex(fromLow, this.depth, shift);
            } else if (fromLow[shift] <= fromLow[lowestIndex]) {
                lowestIndex = shift;
            }

            double val = fromLow[lowestIndex];
            if (val == lastLow) {
                val = 0.0;
            } else {
                lastLow = val;

                if ((fromLow[shift] - val) > this.deviation * this.pointSize) {
                    val = 0.0;
                } else {
                    for (int j = 1; j <= this.backstep && j <= shift; j++) {
                        if (this.lowMapBuffer[shift - j] && fromLow[shift - j] > val) {
                            this.lowMapBuffer[shift - j] = false;
                        }
                    }
                }
            }

            this.lowMapBuffer[shift] = val != 0.0 && fromLow[shift] == val;

            if (highestIndex <= expired || !MathIsValidNumber(fromHigh[shift]) || !MathIsValidNumber(fromHigh[highestIndex])) {
                highestIndex = this.getHighestIndex(fromHigh, this.depth, shift);
            } else if (fromHigh[shift] >= fromHigh[highestIndex]) {
                highestIndex = shift;
            }

            val = fromHigh[highestIndex];
            if (val == lastHigh) {
                val = 0.0;
            } else {
                lastHigh = val;

                if ((val - fromHigh[shift]) > this.deviation * this.pointSize) {
                    val = 0.0;
                } else {
                    for (int j = 1; j <= this.backstep && j <= shift; j++) {
                        if (this.highMapBuffer[shift - j] && fromHigh[shift - j] < val) {
                            this.highMapBuffer[shift - j] = false;
                        }
                    }
                }
            }

            this.highMapBuffer[shift] = val != 0.0 && fromHigh[shift] == val;
        }
    }

    /**
     * 指定範囲内の最高値のインデックスを検索する。
     *
     * @param array 検索対象配列
     * @param fromDepth 検索深さ
     * @param start 検索開始位置
     * @return 最高値のインデックス
     */
    int getHighestIndex(const double &array[], int fromDepth, int start) {
        if (start < 0) {
            return 0;
        }
        
        double max = array[start];
        int index = start;

        for (int i = start - 1; i > start - fromDepth && i >= 0; i--) {
            if (array[i] > max) {
                index = i;
                max = array[i];
            }
        }

        return index;
    }

    /**
     * 指定範囲内の最安値のインデックスを検索する。
     *
     * @param array 検索対象配列
     * @param fromDepth 検索深さ
     * @param start 検索開始位置
     * @return 最安値のインデックス
     */
    int getLowestIndex(const double &array[], int fromDepth, int start) {
        if (start < 0) {
            return 0;
        }
        
        double min = array[start];
        int index = start;

        for (int i = start - 1; i > start - fromDepth && i >= 0; i--) {
            if (array[i] < min) {
                index = i;
                min = array[i];
            }
        }

        return index;
    }

};




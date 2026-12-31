//+------------------------------------------------------------------+
//|                                                       Elliot.mqh |
//|                                  Copyright 2025, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2025, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#include <Mstng\Analysis\PriceMovementAnalyzer.mqh>
#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Elliot\Analysis\ElliotHighest.mqh>
#include <Mstng\Elliot\Analysis\ElliotSegmentCache.mqh>
#include <Mstng\Elliot\Analysis\ElliotWithHigherAll.mqh>
#include <Mstng\Elliot\Fibo\FiboExpansionPriceInfo.mqh>
#include <Mstng\Elliot\OhlcInfo.mqh>
#include <Mstng\Elliot\WaveUtil.mqh>
#include <Mstng\Elliot\ZigZag\ZigZagPriceData.mqh>

// 内部用補助メモ:
// - リカウント対象のポイント整列は、上位のZigZagPointと比較して
//   不要なポイントを削除・再構築する流れで行う。
// - 上位足ラベルと下位足のポイント対応を保つための
//   補正・再構築の前提メモ。

/**
 * 1つの時間足に対するElliott波動分析結果を保持するクラス。
 *
 * OHLC、Oscillator、Wave、ZigZagポイント、フィボナッチエクスパンションを統合し、
 * 上位足を利用した分析結果とCSV・表示用情報を提供する。
 */
class Elliot : public CObject {
public:
    /** 分析対象の市場コンテキスト。 */
    MarketContext marketContext;
    
    /** 通貨ペア名を分割した左側の通貨コード。 */
    string symbolNameLeft;

    /** 通貨ペア名を分割した右側の通貨コード。 */
    string symbolNameRight;

    /** 売買方向。true: BUY、false: SELL。 */
    bool isBuy;

    /** 売買方向の表示用ラベル。 */
    string buySellLabel;
    
    /** 分析済みWave一覧。インデックス0が最新。 */
    CArrayObj waveList;
    
    /** 水平線の表示用点列。通常チャートではprepareHorizontalPointsの呼出し後に参照する。 */
    CArrayObj zigZagPointList;
    
    /** ストキャスティクス、GMMA、EMA200、ATRの分析結果。 */
    Oscillator oscillator;
    
    /** 現在足OHLCを取得したバー開始時刻。 */
    datetime currentOhlcBarTime;

    /** 1本前の確定足OHLCを取得したバー開始時刻。 */
    datetime previousOhlcBarTime;

    /** 現在足のOHLC情報。 */
    OhlcInfo currentOhlcInfo;

    /** 1本前の確定足のOHLC情報。 */
    OhlcInfo previousOhlcInfo;
    
    /** 最新Waveから算出したフィボナッチエクスパンション価格情報。 */
    FiboExpansionPriceInfo fiboExpansionPriceInfo;
    
    /**
     * 分析対象を指定して初期化する。
     *
     * @param fromSymbolName 分析対象シンボル
     * @param fromTimeFrame 分析対象時間足
     */
    Elliot(string fromSymbolName, ENUM_TIMEFRAMES fromTimeFrame) {
        MarketContext context(fromSymbolName, fromTimeFrame);
        this.setMarketContext(context);
    }

    /**
     * 市場コンテキストを指定して初期化する。
     *
     * 渡されたMarketContextは値としてコピーして保持する。
     *
     * @param fromMarketContext 分析対象の市場コンテキスト
     */
    Elliot(MarketContext &fromMarketContext) {
        this.setMarketContext(fromMarketContext);
    }
    
    /**
     * デストラクタ。
     */
    ~Elliot() {
    }

    /**
     * 分析対象の市場コンテキストを設定する。
     *
     * 保持している分析結果をクリアし、新しい市場コンテキストを
     * OscillatorとLoggerへ反映する。
     *
     * @param fromMarketContext 分析対象の市場コンテキスト
     */
    void setMarketContext(MarketContext &fromMarketContext) {
        this.waveList.Clear();
        this.zigZagPointList.Clear();
        this.horizontalPointsPending = false;
        this.reusePastSegments = false;
        this.observationPrices.clear();
        this.currentOhlcBarTime = 0;
        this.previousOhlcBarTime = 0;
        this.currentOhlcInfo.clear();
        this.previousOhlcInfo.clear();
        this.fiboExpansionPriceInfo.clear();
        this.isBuy = false;
        this.buySellLabel = "";

        this.initializeMarketContext(fromMarketContext);
    }

    /**
     * 同じ時間足で再利用するため、波動・価格・指標値と借用ハンドル参照を解除する。
     * Wave・ポイントは破棄し、それらの一覧の配列領域と外側のElliotを保持する。
     */
    void resetForAnalysis() {
        this.oscillator.ema200.setEma200HandlePool(NULL);
        MarketContext context = this.marketContext;
        this.setMarketContext(context);
    }

    /**
     * 対象時間足のElliott波動分析を実行する。
     *
     * OHLC、Oscillator、Wave、フィボナッチエクスパンション、
     * 表示用ZigZagポイント一覧を順に更新する。
     *
     * @param elliotHigher 上位足分析結果。最上位足の場合はNULL
     * @param oscillatorHandlePool Oscillatorハンドルプール
     * @param fromKeepPrices M5観測用に方向補正まで価格系列を保持する場合true。
     * @return 分析に成功した場合true
     */
    bool analyze(Elliot *elliotHigher, OscillatorHandlePool *oscillatorHandlePool,
            const bool fromKeepPrices = false) {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);
        
        MqlRates rates[];
        int copiedCount = this.copyAnalysisRates(oscillatorHandlePool != NULL, rates);
        if (copiedCount < 2 || ArraySize(rates) != copiedCount) {
            this.logger.error(__FUNCTION__, "CopyRates failed");
        
            return false;
        }
        
        // 現在足 shift=0
        currentOhlcInfo.setDataByRates(rates[0]);
        this.currentOhlcBarTime = rates[0].time;
        
        // 一本前の確定足 shift=1
        previousOhlcInfo.setDataByRates(rates[1]);
        this.previousOhlcBarTime = rates[1].time;

        
        if (!this.setOscillator(oscillatorHandlePool, rates)) {
            this.logger.error(__FUNCTION__, "setOscillator false");
            LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);
            
            return false;
        }
        
        ZigZagPriceData *prices = NULL;
        if (fromKeepPrices) {
            // M5観測はWaveの点を直接参照し、水平線描画用の複製を必要としない。
            this.deferHorizontalPointList();
            this.observationPrices.beginObservation(rates[0], rates[1]);
            prices = GetPointer(this.observationPrices);
        }

        bool isSucceeded = this.analyzeWaves(elliotHigher, prices);

        LogUtil::printMethodEnd(this.logger, __FUNCTION__, isSucceeded);

        return isSucceeded;
    }

    /**
     * 方向補正で借用できる元観測の価格系列を返す。通常分析ではNULL。
     */
    ZigZagPriceData *getObservationPrices() {
        if (!this.observationPrices.isFrozen()) {
            return NULL;
        }

        return GetPointer(this.observationPrices);
    }

    /**
     * 元分析のOHLCとOscillatorを保持し、指定方向で波動だけを再分析する。
     *
     * Oscillatorの実測方向は変更しない。M5観測は元分析の固定系列を借用し、
     * その他の分析では従来どおり価格を取得する。
     *
     * @param fromOriginal 元の時間足分析。自身と同じインスタンスは指定しない。
     * @param fromHigher 補正用分析の直上位足。最上位足の場合はNULL。
     * @param fromIsBuy 波動分析に使用する方向。
     * @return 波動再分析に成功した場合true。
     */
    bool analyzeFromSnapshot(
        Elliot *fromOriginal,
        Elliot *fromHigher,
        const bool fromIsBuy
    ) {
        if (fromOriginal == NULL || fromOriginal == GetPointer(this)) {
            return false;
        }

        this.setMarketContext(fromOriginal.marketContext);
        LogUtil::printMethodStart(this.logger, __FUNCTION__);

        this.currentOhlcBarTime = fromOriginal.currentOhlcBarTime;
        this.previousOhlcBarTime = fromOriginal.previousOhlcBarTime;
        this.currentOhlcInfo = fromOriginal.currentOhlcInfo;
        this.previousOhlcInfo = fromOriginal.previousOhlcInfo;
        this.oscillator.copySnapshotFrom(fromOriginal.oscillator);
        this.isBuy = fromIsBuy;
        this.buySellLabel = Constant::getBuySell(fromIsBuy);

        ZigZagPriceData *prices = fromOriginal.getObservationPrices();
        if (prices != NULL && fromOriginal.horizontalPointsPending) {
            this.deferHorizontalPointList();
        }

        bool isSucceeded = this.analyzeWaves(fromHigher, prices);
        if (isSucceeded && (this.getLatestWave() == NULL || this.getLatestPoint() == NULL)) {
            this.logger.error(__FUNCTION__, "corrected wave result is incomplete.");
            isSucceeded = false;
        }

        LogUtil::printMethodEnd(this.logger, __FUNCTION__, isSucceeded);

        return isSucceeded;
    }

    /**
     * 最新Waveの直近3基準点からフィボナッチエクスパンション価格情報を設定する。
     *
     * 最新Waveまたは必要なZigZagポイントが不足している場合は設定しない。
     */
    void setFiboExpansionPriceInfo() {
        Wave *latestWave = this.getLatestWave();
        
        if (latestWave == NULL) {
            return;
        }
        
        CArrayObj *latestZigZagPointList = &(latestWave.zigZagPointList);
        
        int total = latestZigZagPointList.Total();
        
        if (total >= 4 && Util::isEven(total)) {
            ZigZagPoint *zigZagPoint0 = latestZigZagPointList.At(total - 4);
            ZigZagPoint *zigZagPoint1 = latestZigZagPointList.At(total - 3);
            ZigZagPoint *zigZagPoint2 = latestZigZagPointList.At(total - 2);
            ZigZagPoint *latestZigZagPoint = this.getLatestPoint();
            
            this.fiboExpansionPriceInfo.setData(
                zigZagPoint0.rate,
                zigZagPoint1.rate,
                zigZagPoint2.rate,
                latestZigZagPoint.rate,
                this.marketContext
            );
            
        }
        
    }
    
    /**
     * 時間足単位のCSVデータを取得する。
     *
     * 共通項目、Oscillator項目、必要に応じてWave詳細項目を連結する。
     *
     * @param isDetail trueの場合、Oscillator詳細と過去ポイントを含める
     * @return CSVデータ。必要なWaveまたはポイントがない場合NULL
     */
    string getCsv(bool isDetail = false) {
        string csv = "";
        
        Wave *latestWave = this.getLatestWave();
        
        if (latestWave == NULL) {
            return NULL;
        }
        
        ZigZagPoint *latestPoint = this.getLatestPoint();
        
        if (latestPoint == NULL) {
            return NULL;
        }
        
        // ポイント最新
        // 
        
        csv += StringFormat("■,%s,%s,%s,%s,%s,%s,%s,%s,%s,", 
                            this.marketContext.timeFrameLabel,
                            this.buySellLabel,
                            latestWave.trendLabel, 
                            latestPoint.getCsv(),
                            this.previousOhlcInfo.getCsvData(this.marketContext.digits),
                            
                            this.currentOhlcInfo.getCsvData(this.marketContext.digits),
                            this.fiboExpansionPriceInfo.getCsvText(),
                            latestWave.previousLastElliotLabel,
                            this.oscillator.getAtr14Text()
                            );
        
        csv += this.oscillator.getCsv(isDetail);
        
        if (isDetail) {
            csv += latestWave.getCsv();
        }
        
        return csv;
    }
    
    /**
     * 最新Waveの最新ZigZagポイントを取得する。
     *
     * @return 最新Waveの最新ZigZagポイント。取得できない場合NULL
     */
    ZigZagPoint *getLatestPoint() {
        Wave *latestWave = this.getLatestWave();
        
        if (latestWave == NULL) {
            return NULL;
        }
        
        return latestWave.getLatestPoint();
    }
    
    /**
     * 最新ポイントのElliottラベルを取得する。
     *
     * @return 最新ポイントのElliottラベル。取得できない場合NULL
     */
    string getLatestPointElliotLabel() {
        ZigZagPoint *latestPoint = this.getLatestPoint();
        
        if (latestPoint == NULL) {
            return NULL;
        }
        
        return latestPoint.getElliotLabel();
    }
    
    /**
     * 最新Waveの1つ前のZigZagポイントを取得する。
     *
     * @return 最新Waveの1つ前のZigZagポイント。取得できない場合NULL
     */
    ZigZagPoint *getLatestPoint2() {
        Wave *latestWave = this.getLatestWave();
        
        if (latestWave == NULL) {
            return NULL;
        }
        
        return latestWave.getLatestPoint2();
    }
    
    /**
     * 最新Waveを取得する。
     *
     * @return waveListのインデックス0にある最新Wave。存在しない場合NULL
     */
    Wave *getLatestWave() {
        return this.waveList.At(0);
    }
    
    /**
     * 最古のWaveを取得する。
     *
     * @return waveListの最後にある最古のWave。存在しない場合NULL
     */
    Wave *getOldestWave() {
        return this.waveList.At(this.waveList.Total() - 1);
    }
    
    /**
     * チャート表示用の分析結果テキストを取得する。
     *
     * 時間足、売買方向、EMA200、Oscillator、GMMAの要約を複数行で返す。
     *
     * @param fromIncludeOriginal 再カウント前の主波ラベルを併記する場合true。
     * @return チャート表示用テキスト
     */
    string getText(const bool fromIncludeOriginal = false) {
        string text = "";
        
        Wave *wave = this.getLatestWave();
        ZigZagPoint *zigZagPoint = this.getLatestPoint();
        string elliotText = zigZagPoint.getTextIndexInfo(fromIncludeOriginal);

        if (!wave.isConfirmed) {
            elliotText = wave.getConfirmedLabel() + elliotText;
        }

        int previousMotiveSubElliotIndex =
            wave.getPreviousMotiveSubElliotIndex();

        if (previousMotiveSubElliotIndex > 0) {
            elliotText = StringFormat(
                "[%d副] %s",
                previousMotiveSubElliotIndex,
                elliotText
            );
        }
        
        text += StringFormat(
            "%s/%s/%s\n",
            this.marketContext.timeFrameLabel,
            this.buySellLabel,
            elliotText
        );
        
        text += StringFormat("EMA200/%s/\n", this.oscillator.ema200.getText());
        
        text += StringFormat("O/%s/", StringUtil::addSign(this.oscillator.oscillatorCount));
        text += StringFormat(" SMO/%s/%s/\n", this.oscillator.getStochasticMainOrderText(), this.oscillator.getStochasticMainOrderDirectionText());
        
        text += StringFormat("S%s\n", this.oscillator.stochasticShort.getText());
        text += StringFormat("M%s\n", this.oscillator.stochasticMiddle.getText());
        text += StringFormat("L%s\n", this.oscillator.stochasticLong.getText());
        
        text += StringFormat("GT/%s/", StringUtil::addSign(this.oscillator.gmmaTrendCount));
        text += StringFormat(" GC/%s/", StringUtil::addSign(this.oscillator.gmmaCrossCount));
        
        text += "\n";
        
        return text;
    }
    
    /**
     * 保持しているWave数を取得する。
     *
     * @return Wave数
     */
    int getWaveCount() {
        return this.waveList.Total();
    }
    
    /**
     * 1つ前のWaveにおける最終Elliottラベルを取得する。
     *
     * @return 1つ前のWaveにおける最終Elliottラベル
     */
    string getPreviousLastElliotLabel() {
        Wave *latestWave = this.getLatestWave();
        
        return latestWave.previousLastElliotLabel;
    }
        
    /**
     * 最新Waveが上昇方向か判定する。
     *
     * @return 最新Waveが上昇方向の場合true
     */
    bool isUptrend() {
        Wave *latestWave = this.getLatestWave();
        
        return latestWave.isUptrend;
    }
    
    /**
     * 全Waveへ親Elliot参照を設定する。
     *
     * @param elliot 親として設定するElliot
     */
    void setParentElliot(Elliot *elliot) {
        for (int i = 0; i < this.waveList.Total(); i++) {
            Wave *wave = this.waveList.At(i);
    
            if (wave == NULL) {
                continue;
            }
    
            wave.parentElliot = elliot;
        }
    }
    
    /**
     * 通常チャートの分析前に、描画で使うまで水平線用の複製を保留する。
     */
    void deferHorizontalPointList() {
        this.horizontalPointsPending = !this.logger.isDebugOutputEnabled();
    }

    /**
     * デバッグ時は全区間の分析ログを残すため、区間の再利用を無効にする。
     */
    void enablePastSegmentReuse() {
        this.reusePastSegments = !this.logger.isDebugOutputEnabled();
    }

    /**
     * 直上位足の水平線を描くときだけ点列を作り、同一分析の再描画で共有する。
     */
    void prepareHorizontalPoints() {
        if (this.horizontalPointsPending) {
            this.setZigZagPointList();
            this.horizontalPointsPending = false;
        }
    }

    /**
     * 分析対象と売買方向を文字列化する。
     *
     * @return 分析対象と売買方向を含むデバッグ文字列
     */
    string toString() const {
        return StringFormat(
            "Elliot{symbolName=%s, symbolNameLeft=%s, symbolNameRight=%s, timeFrame=%d, timeFrameLabel=%s, isBuy=%s, buySellLabel=%s}",
            this.marketContext.symbolName,
            symbolNameLeft,
            symbolNameRight,
            (int)this.marketContext.timeFrame,
            this.marketContext.timeFrameLabel,
            isBuy ? "true" : "false",
            buySellLabel
        );
    }
    
private:
    /** 同じ時間足で繰り返し分析する通常チャートの最新・過去区間。 */
    ElliotSegmentCache segments;

    /** 表示点の準備状態とは独立した、今回の区間再利用の許可。 */
    bool reusePastSegments;

    /** 水平線用の表示点列をまだ複製していない場合true。 */
    bool horizontalPointsPending;

    /** M5観測の元分析から方向補正まで保持し、再利用前に破棄する価格系列。 */
    ZigZagPriceData observationPrices;

    /**
     * 設定済み方向と上位足から波動・FE・表示用ポイントを生成する。
     *
     * @param fromHigher 上位足分析結果。最上位足の場合はNULL。
     * @param fromPrices 元観測と補正で共有する価格系列。通常分析ではNULL。
     * @return 波動分析に成功した場合true。
     */
    bool analyzeWaves(Elliot *fromHigher, ZigZagPriceData *fromPrices) {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);

        if (fromHigher == NULL) { // 最上位足
            ElliotHighest elliotHighest(this.marketContext, this.isBuy, this.buySellLabel);

            elliotHighest.setObservationPrices(fromPrices);
            if (!elliotHighest.analyze()) {
                this.logger.error(__FUNCTION__, "elliotHighest.analyze false");
                LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);

                return false;
            }

            if (!WaveUtil::takeWaveList(elliotHighest.waveList, this.waveList)) {
                this.logger.error(__FUNCTION__, "takeWaveList false");
                LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);

                return false;
            }

        } else {
            ElliotWithHigherAll elliotWithHigherAll(this.marketContext, this.isBuy, this.buySellLabel);

            if (this.reusePastSegments && fromPrices == NULL && !Util::isStrategyTester()) {
                elliotWithHigherAll.setSegmentCache(this.segments);
            }

            elliotWithHigherAll.setObservationPrices(fromPrices);
            if (!elliotWithHigherAll.analyze(fromHigher)) {
                this.logger.error(__FUNCTION__, "elliotWithHigherAll.analyze false");

                LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);

                return false;
            }

            if (!WaveUtil::takeWaveList(elliotWithHigherAll.waveList, this.waveList)) {
                this.logger.error(__FUNCTION__, "takeWaveList false");
                LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);

                return false;
            }
        }

        this.setCCompleted();
        this.setFiboExpansionPriceInfo();

        if (!this.horizontalPointsPending) {
            this.setZigZagPointList();
            LogUtil::printZigZagPointList(this.logger, __FUNCTION__, zigZagPointList);
        }

        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);

        return true;
    }

    /** 処理経過およびエラー出力用ロガー。 */
    Logger logger;

    /**
     * 市場コンテキストと互換用フィールドを初期化する。
     *
     * Logger、Oscillator、通貨ペア分割フィールドを同じ市場コンテキストで揃える。
     *
     * @param fromMarketContext 分析対象の市場コンテキスト
     */
    void initializeMarketContext(MarketContext &fromMarketContext) {
        this.marketContext = fromMarketContext;

        this.logger.setLevel(LOG_INFO);
        this.logger.setMarketContext(this.marketContext);
        this.oscillator.setMarketContext(this.marketContext);

        LogUtil::printMethodStart(this.logger, __FUNCTION__);

        // 既存利用箇所との互換性を維持する
        StringUtil::splitCurrencyPairName(this.marketContext.symbolName, this.symbolNameLeft, this.symbolNameRight);

        if (this.logger.isDebugOutputEnabled()) {
            this.logger.debug(__FUNCTION__, "symbolName=" + this.marketContext.symbolName);
            this.logger.debug(__FUNCTION__, "symbolNameLeft=" + this.symbolNameLeft);
            this.logger.debug(__FUNCTION__, "symbolNameRight=" + this.symbolNameRight);
            this.logger.debug(__FUNCTION__, "timeFrame=" + IntegerToString(this.marketContext.timeFrame));
            this.logger.debug(__FUNCTION__, "timeFrameLabel=" + this.marketContext.timeFrameLabel);
        }

        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);
    }
    
    /**
     * 最新Waveの状態から前回修正波の最終Elliottラベルを設定する。
     *
     * 1つ前のWave末尾が修正波の場合、ポイント数に応じてA、C、Eを現在Waveへ引き継ぐ。
     */
    void setCCompleted() {
        
        for (int i = 0; i < this.waveList.Total() - 1; i++) {
            Wave *wave = this.waveList.At(i);
            
            
            // Fractal設定
            Wave *waveBefore = this.waveList.At(i + 1);
            
            ZigZagPoint *latestPoint = waveBefore.getLatestPoint();
            
            if (latestPoint != NULL) {
                
                //　前回波動が修正波
                // 1個　A
                // 3個　C
                // 5個　E
            
                if (latestPoint.isElliotAlphabet) {
                    int previousTotal = waveBefore.zigZagPointList.Total();
                    
                    if (previousTotal == 2) {
                        wave.previousLastElliotLabel = "A";
                    }
                    
                    if (previousTotal == 4) {
                        wave.previousLastElliotLabel = "C";
                    }
                    
                    if (previousTotal == 6) {
                        wave.previousLastElliotLabel = "E";
                    }
                }
            }
        }
    }
    
    
    /**
     * 値動き判定を行う場合だけ確定足を追加で取得する。
     * 部分取得でもOHLCが揃えば採用し、不足時は従来の2本を再要求する。
     */
    int copyAnalysisRates(const bool fromUseMovement, MqlRates &fromRates[]) {
        ArraySetAsSeries(fromRates, true);
        if (fromUseMovement) {
            int copied = CopyRates(this.marketContext.symbolName, this.marketContext.timeFrame,
                0, PriceMovementAnalyzer::getRequiredRateCount(), fromRates);

            // 時系列配列では実取得本数と要素数が一致した場合だけ先頭2本を使う。
            if (copied >= 2 && ArraySize(fromRates) == copied) {
                return copied;
            }
        }

        return CopyRates(this.marketContext.symbolName, this.marketContext.timeFrame, 0, 2, fromRates);
    }

    /**
     * 対象時間足のOscillator情報を更新し、売買方向を設定する。
     * 部分取得でも先頭足の時刻を共有し、値動き判定に不足する確定足は別途取得する。
     */
    bool setOscillator(OscillatorHandlePool *oscillatorHandlePool, const MqlRates &fromRates[]) {
        if (!this.oscillator.update(this.marketContext, oscillatorHandlePool, fromRates)) {
            return false;
        }

        this.oscillator.setBuySell();
        
        this.isBuy = this.oscillator.isBuy;
        this.buySellLabel = Constant::getBuySell(this.isBuy);
        
        return true;
    }
    
    /**
     * 全Waveから表示・参照用ZigZagポイント一覧を再構築する。
     *
     * 各WaveのZigZagポイントをクローンして、Elliot単位の一覧へ追加する。
     */
    void setZigZagPointList() {
        int before = this.zigZagPointList.Total();
        for (int i = 0; i < this.waveList.Total(); i++) {
            Wave *wave = this.waveList.At(i);
    
            if (wave != NULL) {
                int total = wave.zigZagPointList.Total();
                
                for (int j = total - 1; j > 0; j--) {
                    ZigZagPoint *zigZagPoint = wave.zigZagPointList.At(j);
        
                    if (zigZagPoint == NULL) {
                        continue;
                    }
        
                    ZigZagPoint *zigZagPointClone = zigZagPoint.clone();
        
                    if (zigZagPointClone == NULL) {
                        continue;
                    }
        
                    if (!this.zigZagPointList.Add(zigZagPointClone)) {
                        delete zigZagPointClone;
                    }
                }
            }
        }

        DrawWorkload::recordHorizontalCopies(this.zigZagPointList.Total() - before);
    }
};





















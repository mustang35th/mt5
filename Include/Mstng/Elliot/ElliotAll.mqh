//+------------------------------------------------------------------+
//|                                                    ElliotAll.mqh |
//|                                  Copyright 2025, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2025, MetaQuotes Ltd."
#property link      "https://www.mql5.com"
#property strict

#ifndef ELLIOT_ALL_MQH
#define ELLIOT_ALL_MQH

#include <Mstng\Analysis\MarketActivityAnalyzer.mqh>
#include <Mstng\Common\AlertCorrectionTimeFrame.mqh>
#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Common\H1RangeWarning.mqh>
#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Constant\TimeFrameInfoAll.mqh>
#include <Mstng\Elliot\Decision\HigherStochasticMainOrderDecision.mqh>
#include <Mstng\Elliot\Decision\TrendAlignDecision.mqh>
#include <Mstng\Elliot\Elliot.mqh>
#include <Mstng\Elliot\LossCut.mqh>
#include <Mstng\Elliot\TradeTimeInfo.mqh>
#include <Mstng\Strength\CurrencyStrengthExecutionInfo.mqh>
#include <Mstng\Util\TodayRate.mqh>
#include <Mstng\Util\UtilAll.mqh>

/**
 * ElliotAll クラスは、複数時間足のElliott波動分析を統合して管理する。
 * 時間足別Elliot生成、Oscillator共有、ロスカット候補、CSV/表示用文字列の
 * 生成、補助判定までを1か所で扱う。
 */
class ElliotAll : public CObject {
public:
    /** タイマーから分析を実行する場合true。テスターではfalse。 */
    bool isTimer;

    /** 分析対象の市場コンテキスト。 */
    MarketContext marketContext;

    /** 実行時に取得した通貨強弱情報。 */
    CurrencyStrengthExecutionInfo currencyStrengthExecutionInfo;

    /** 通貨強弱をエントリー条件として使用する場合true。 */
    bool isCurrencyStrengthEntryFilterEnabled;

    /** H1表示波ごとのエントリー回数制限を使用する場合true。 */
    bool isH1DisplayWaveEntryLimitEnabled;
    
    /** 通貨ペア名を分割した左側の通貨コード。 */
    string symbolNameLeft;

    /** 通貨ペア名を分割した右側の通貨コード。 */
    string symbolNameRight;
    
    /** サーバー時刻、JST、取引セッション情報。 */
    TradeTimeInfo tradeTimeInfo;
    
    /** 直近の分析処理時間。単位: ミリ秒。 */
    uint execTime;

    /** インジケーター側で設定されたタイマー間隔。単位: 秒。 */
    int timerSeconds;
    
    /** 当日高値・安値、Bid、Ask、スプレッド情報。 */
    TodayRate todayRate;

    /** 現在時間足のElliottポイントから算出したロスカット候補。 */
    LossCut lossCut;
    
    /**
     * 時間足別Elliot一覧。
     *
     * 各要素の所有権は本クラスが持ち、デストラクタで解放する。
     */
    CArrayObj elliotList;

    /** 通常チャートで水平線用の点列を描画時に初めて構築する場合true。 */
    bool deferHorizontalPoints;

    /** 通常チャートの分析で入力が一致した波動区間の再利用を許可する場合true。 */
    bool reusePastSegments;

    /** 対象時間足すべてのElliott分析が成功した場合true。 */
    bool isAnalysisSucceeded;

    /** 2足補正の下位側。元分析・1足補正ではPERIOD_CURRENT。 */
    ENUM_TIMEFRAMES secondCorrectionTimeFrame;
    
    /** 現在時間足に対応するElliot。elliotList内要素への非所有参照。 */
    Elliot *elliotCurrent;

    /**
     * H1エントリーのW1確認専用Elliot。
     *
     * elliotListの親子解析へ参加せず、本クラスが所有する。
     */
    Elliot *h1W1ConfirmationElliot;
    
    /** 分析結果メールを送信する場合true。 */
    bool isSendMail;

    /** Mail内容を検証用ファイルへ出力する場合true。 */
    bool isMailValidationFileEnabled;

    /** 分析結果メールの件名。 */
    string mailTitile;

    /** 通常版で設定した値幅注意の入力と、採用分析に対する結果。 */
    H1RangeWarning h1RangeWarning;
    
    //MarketActivityAnalyzer marketActivityAnalyzer;
    
    /** 上位足ストキャスMain0並び順多数決判定。 */
    HigherStochasticMainOrderDecision higherStochasticMainOrderDecision;
    
    /** 上位足トレンド一致判定。 */
    TrendAlignDecision trendAlignDecision;
    
    /**
     * デフォルトコンストラクタ。
     */
    ElliotAll() {
        this.initializeMembers();
    }
    
    /**
     * 分析対象を指定して初期化する。
     *
     * @param fromSymbolName 分析対象シンボル
     * @param fromTimeFrame 呼び出し元となる現在時間足
     */
    ElliotAll(string fromSymbolName, ENUM_TIMEFRAMES fromTimeFrame) {
        this.initializeMembers();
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
    ElliotAll(MarketContext &fromMarketContext) {
        this.initializeMembers();
        this.setMarketContext(fromMarketContext);
    }

    /**
     * デストラクタ。
     */
    ~ElliotAll() {
        this.reusableElliotList.Clear();
        delete this.timeFrameInfoAll;

        if (this.h1W1ConfirmationElliot != NULL) {
            delete this.h1W1ConfirmationElliot;
            this.h1W1ConfirmationElliot = NULL;
        }
        
        for (int i = 0; i < this.elliotList.Total(); i++) {
            Elliot *elliot = this.elliotList.At(i);
            
            delete elliot;
        }
    }

    /**
     * 分析対象の市場コンテキストを設定する。
     *
     * 既存の時間足別分析結果と時間足構成を破棄し、新しい市場向けに
     * 再初期化する。ハンドルプールは市場依存のため再設定が必要となる。
     *
     * @param fromMarketContext 分析対象の市場コンテキスト
     */
    void setMarketContext(MarketContext &fromMarketContext) {
        this.elliotList.Clear();
        this.reusableElliotList.Clear();
        this.deferHorizontalPoints = false;
        this.reusePastSegments = false;
        this.elliotCurrent = NULL;

        if (this.h1W1ConfirmationElliot != NULL) {
            delete this.h1W1ConfirmationElliot;
            this.h1W1ConfirmationElliot = NULL;
        }

        this.isAnalysisSucceeded = false;
        this.secondCorrectionTimeFrame = PERIOD_CURRENT;
        this.execTime = 0;
        this.oscillatorHandlePool = NULL;
        this.currencyStrengthExecutionInfo.reset();
        this.isCurrencyStrengthEntryFilterEnabled = false;
        this.isH1DisplayWaveEntryLimitEnabled = false;

        if (this.timeFrameInfoAll != NULL) {
            delete this.timeFrameInfoAll;
            this.timeFrameInfoAll = NULL;
        }

        this.initializeMarketContext(fromMarketContext);
        this.timeFrameInfoAll = new TimeFrameInfoAll();
    }
    
    /**
     * 同じ市場で次の分析を始める前に、前回結果と実行設定を初期化する。
     * 時間足管理・時間足別Elliot・一覧の配列領域を再利用し、波動結果は毎回破棄する。
     * 呼出側は、実行設定・共有ハンドル・通貨強弱を再設定してからanalyzeを呼ぶ。
     */
    void resetForAnalysis() {
        this.h1RangeWarning.clear();
        this.isAnalysisSucceeded = false;
        this.secondCorrectionTimeFrame = PERIOD_CURRENT;
        this.elliotCurrent = NULL;
        this.recycleElliots();
        this.setH1W1ConfirmationElliot(NULL);

        this.execTime = 0;
        this.mailTitile = "";
        this.tradeTimeInfo.clear();
        this.trendAlignDecision.clear();
        this.higherStochasticMainOrderDecision.clear();

        TodayRate emptyTodayRate;
        this.todayRate = emptyTodayRate;
        this.todayRate.setMarketContext(this.marketContext);
        LossCut emptyLossCut;
        this.lossCut = emptyLossCut;
        this.lossCut.setMarketContext(this.marketContext);

        this.timerSeconds = 0;
        this.isTimer = false;
        this.deferHorizontalPoints = false;
        this.reusePastSegments = false;
        this.isSendMail = false;
        this.isMailValidationFileEnabled = false;
        this.isH1DisplayWaveEntryLimitEnabled = false;
        this.isCurrencyStrengthEntryFilterEnabled = false;
        this.currencyStrengthExecutionInfo.reset();
        this.oscillatorHandlePool = NULL;
        this.startTimeFrame = PERIOD_CURRENT;
        this.analysisStartTimeFrame = PERIOD_CURRENT;

        if (this.timeFrameInfoAll != NULL) {
            for (int i = 0; i < this.timeFrameInfoAll.timeFrameInfoList.Total(); i++) {
                TimeFrameInfo *timeFrameInfo = this.timeFrameInfoAll.timeFrameInfoList.At(i);
                if (timeFrameInfo != NULL) {
                    timeFrameInfo.isElliotTarget = false;
                }
            }
        }
    }

    /**
     * 対象となる全時間足のElliott分析と付随情報の更新を実行する。
     *
     * 取引時間、当日レート、時間足別Elliott、トレンド一致、上位足
     * ストキャス多数決、ロスカット候補を順に設定し、処理時間を記録する。
     */
    void analyze() {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);
        
        uint startCount = GetTickCount();
        
        this.tradeTimeInfo.setData(TimeCurrent());
        
        ulong quoteStarted = 0;
        if (DrawWorkload::isActive()) {
            quoteStarted = GetMicrosecondCount();
        }

        this.todayRate.update(this.marketContext);
        if (DrawWorkload::isActive()) {
            DrawWorkload::recordStatus(todayQuoteUs, todayQuoteMaxUs, GetMicrosecondCount() - quoteStarted);
        }
        
        this.setTimeFrame(this.marketContext.timeFrame);
        
        this.setElliotAll();
        
        this.setTrendAlignDecision();
        
        this.setHigherStochasticMainOrderDecision();
        
        if (this.elliotCurrent != NULL) {
            this.lossCut.setData(this.elliotCurrent, this.todayRate);
        }
        
        
        if (this.logger.isDebugOutputEnabled()) {
            this.logger.debug(__FUNCTION__, this.getCsv());
        }
        
        this.execTime = GetTickCount() - startCount;
        
        if (this.logger.isDebugOutputEnabled()) {
            this.logger.debug(__FUNCTION__, StringFormat("<elapsed=%d ms>", this.execTime));
        }
        
        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);
    }
    
    /**
     * 採用済みの同一気配を使用して全時間足を分析する。
     *
     * 観測用の明示経路であり、通常のanalyze()の価格取得規則は変更しない。
     * 呼び出し側は解析前後のバー境界を確認し、同じ気配をSnapshotへ渡す。
     *
     * @param fromQuoteTick 解析開始時に採用した気配。
     * @return 気配が有効で全対象時間足の分析に成功した場合true。
     */
    bool analyze(const MqlTick &fromQuoteTick) {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);

        uint startCount = GetTickCount();
        this.isAnalysisSucceeded = false;
        this.secondCorrectionTimeFrame = PERIOD_CURRENT;
        this.tradeTimeInfo.setData(TimeCurrent());

        if (!this.todayRate.update(this.marketContext, fromQuoteTick)) {
            this.execTime = GetTickCount() - startCount;
            this.logger.error(__FUNCTION__, "adopted observation quote is invalid.");
            LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);

            return false;
        }

        this.setTimeFrame(this.marketContext.timeFrame);
        this.setElliotAll(this.marketContext.timeFrame == PERIOD_M5);

        this.setTrendAlignDecision();
        this.setHigherStochasticMainOrderDecision();

        if (this.elliotCurrent != NULL) {
            this.lossCut.setData(this.elliotCurrent, this.todayRate);
        }

        if (this.logger.isDebugOutputEnabled()) {
            this.logger.debug(__FUNCTION__, this.getCsv());
        }

        this.execTime = GetTickCount() - startCount;
        if (this.logger.isDebugOutputEnabled()) {
            this.logger.debug(__FUNCTION__, StringFormat("<elapsed=%d ms>", this.execTime));
        }

        LogUtil::printMethodEnd(this.logger, __FUNCTION__, this.isAnalysisSucceeded);

        return this.isAnalysisSucceeded;
    }

    /**
     * 直近の方向補正が中断された段階と時間足を返す。成功時は空文字。
     */
    string getCorrectionFailureReason() {
        return this.correctionFailureReason;
    }

    /**
     * 元分析の入力値を保持した別インスタンスへH1・M15・M5・M1用の補正波動を構築する。
     *
     * MN1から現在足まで元分析から独立したElliotを再利用する。H1はD1またはH4、M15はD1・H4・H1、M5・M1はD1・H4・H1・M15の
     * 分析方向だけを変更し、下位足を補正済みの親波動で再分析する。元分析は変更しない。
     * M5観測は元の価格系列で再分析し、足時刻・履歴本数を確認する。
     * 通常版とEAは従来どおり再取得前後の直近2足のOHLCも照合する。
     *
     * @param fromOriginal 分析成功済みの元H1・M15・M5・M1分析。
     * @param fromCorrectionTimeFrame H1分析はD1またはH4、M15分析はD1・H4・H1、M5・M1分析はD1・H4・H1・M15。
     * @param fromIsBuy 指定時間足の補正後方向。
     * @param fromSecondTimeFrame 2足補正の下位側。1足補正では指定しない。
     * @return 全時間足の再分析と入力確認に成功した場合true。
     */
    bool analyzeWithDirectionCorrection(
        ElliotAll *fromOriginal,
        const ENUM_TIMEFRAMES fromCorrectionTimeFrame,
        const bool fromIsBuy,
        const ENUM_TIMEFRAMES fromSecondTimeFrame = PERIOD_CURRENT
    ) {
        this.correctionFailureReason = "";
        if (fromOriginal == NULL || fromOriginal == GetPointer(this)) {
            this.correctionFailureReason = "補正元の分析参照が不正です。";

            return false;
        }

        this.resetForAnalysis();

        ENUM_TIMEFRAMES currentTimeFrame = fromOriginal.marketContext.timeFrame;
        bool isCorrectionSupported = AlertCorrectionTimeFrame::isAllowed(currentTimeFrame, fromCorrectionTimeFrame);
        if (fromSecondTimeFrame != PERIOD_CURRENT) {
            isCorrectionSupported = AlertCorrectionTimeFrame::isPair(currentTimeFrame, fromCorrectionTimeFrame, fromSecondTimeFrame);
        }

        if (!fromOriginal.isAnalysisSucceeded || !isCorrectionSupported) {
            this.correctionFailureReason = "元分析が未完了、または補正対象外の時間足です。";

            return false;
        }

        if (this.marketContext.symbolName != fromOriginal.marketContext.symbolName
                || this.marketContext.timeFrame != fromOriginal.marketContext.timeFrame
                || this.marketContext.digits != fromOriginal.marketContext.digits
                || this.marketContext.timeFrameLabel != fromOriginal.marketContext.timeFrameLabel) {
            this.setMarketContext(fromOriginal.marketContext);
        }

        LogUtil::printMethodStart(this.logger, __FUNCTION__);
        uint startCount = GetTickCount();

        this.isTimer = fromOriginal.isTimer;
        this.timerSeconds = fromOriginal.timerSeconds;
        this.tradeTimeInfo = fromOriginal.tradeTimeInfo;
        this.todayRate = fromOriginal.todayRate;
        this.currencyStrengthExecutionInfo = fromOriginal.currencyStrengthExecutionInfo;
        this.isCurrencyStrengthEntryFilterEnabled = fromOriginal.isCurrencyStrengthEntryFilterEnabled;
        this.isH1DisplayWaveEntryLimitEnabled = fromOriginal.isH1DisplayWaveEntryLimitEnabled;
        this.isSendMail = false;
        this.isMailValidationFileEnabled = false;
        this.mailTitile = "";
        this.setAnalysisStartTimeFrame(PERIOD_MN1);
        this.setTimeFrame(currentTimeFrame);

        ENUM_TIMEFRAMES timeFrames[];
        ArrayResize(timeFrames, 7);
        timeFrames[0] = PERIOD_MN1;
        timeFrames[1] = PERIOD_W1;
        timeFrames[2] = PERIOD_D1;
        timeFrames[3] = PERIOD_H4;
        timeFrames[4] = PERIOD_H1;
        timeFrames[5] = PERIOD_M15;
        timeFrames[6] = PERIOD_M5;
        if (currentTimeFrame == PERIOD_H1) {
            ArrayResize(timeFrames, 5);
        } else if (currentTimeFrame == PERIOD_M15) {
            ArrayResize(timeFrames, 6);
        } else if (currentTimeFrame == PERIOD_M1) {
            if (ArrayResize(timeFrames, 8) != 8) {
                this.correctionFailureReason = "M1補正の時間足配列を確保できません。";
                this.logger.error(__FUNCTION__, "corrected M1 timeframe allocation failed.");
                LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);
                return false;
            }

            timeFrames[7] = PERIOD_M1;
        }

        bool isSucceeded = this.areOriginalRatesUnchanged(
            fromOriginal, timeFrames, "補正前"
        );

        for (int i = 0; isSucceeded && i < ArraySize(timeFrames); i++) {
            Elliot *originalElliot = fromOriginal.getElliot(timeFrames[i]);
            Elliot *elliotHigher = NULL;
            if (i > 0) {
                elliotHigher = this.getElliot(timeFrames[i - 1]);
            }

            bool analysisIsBuy = originalElliot.isBuy;
            if (timeFrames[i] == fromCorrectionTimeFrame || timeFrames[i] == fromSecondTimeFrame) {
                analysisIsBuy = fromIsBuy;
            }

            Elliot *elliot = this.acquireElliot(originalElliot.marketContext);
            if (elliot == NULL) {
                this.correctionFailureReason = TimeUtil::convertTimeFrameToString(timeFrames[i])
                    + " の補正分析領域を確保できません。";
                this.logger.error(__FUNCTION__, "corrected Elliot allocation failed.");
                isSucceeded = false;
                break;
            }

            if (!elliot.analyzeFromSnapshot(originalElliot, elliotHigher, analysisIsBuy)) {
                string detail = "波動再分析に失敗しました。";
                ZigZagPriceData *prices = originalElliot.getObservationPrices();
                if (prices != NULL && prices.getFailure() != "") {
                    detail = prices.getFailure();
                }

                this.correctionFailureReason = TimeUtil::convertTimeFrameToString(timeFrames[i]) + " " + detail;
                this.logger.error(__FUNCTION__, StringFormat(
                    "corrected wave analysis failed. timeFrame=%s",
                    TimeUtil::convertTimeFrameToString(timeFrames[i])
                ));
                delete elliot;
                isSucceeded = false;
                break;
            }

            elliot.setParentElliot(elliot);
            if (!this.elliotList.Insert(elliot, 0)) {
                this.correctionFailureReason = TimeUtil::convertTimeFrameToString(timeFrames[i])
                    + " の補正結果を登録できません。";
                this.logger.error(__FUNCTION__, "corrected Elliot insertion failed.");
                delete elliot;
                isSucceeded = false;
                break;
            }
        }

        if (isSucceeded) {
            isSucceeded = this.areOriginalRatesUnchanged(
                fromOriginal, timeFrames, "補正後"
            );
        }

        if (isSucceeded) {
            this.elliotCurrent = this.getElliot(currentTimeFrame);
            isSucceeded = this.elliotCurrent != NULL;
            if (!isSucceeded) {
                this.correctionFailureReason = "補正後の基準足を取得できません。";
            }
        }

        if (isSucceeded) {
            this.secondCorrectionTimeFrame = fromSecondTimeFrame;
            this.setTrendAlignDecision();
            this.setHigherStochasticMainOrderDecision();
            this.lossCut.setData(this.elliotCurrent, this.todayRate);
        } else {
            this.elliotList.Clear();
            this.elliotCurrent = NULL;
        }

        this.isAnalysisSucceeded = isSucceeded;
        this.execTime = GetTickCount() - startCount;

        LogUtil::printMethodEnd(this.logger, __FUNCTION__, isSucceeded);

        return isSucceeded;
    }

    /**
     * 全時間足の分析結果をCSV文字列として取得する。
     *
     * @param isDetail trueの場合、レート、複合判定、時間足別詳細を含める
     * @return 共通情報と各時間足情報を連結したCSV文字列
     */
    string getCsv(bool isDetail = false) {
        return this.getCsv(isDetail, PERIOD_CURRENT);
    }

    /**
     * 指定した開始時間足以降の分析結果をCSV文字列として取得する。
     *
     * PERIOD_CURRENTを指定した場合は、全分析時間足を出力する。
     *
     * @param isDetail trueの場合、レート、複合判定、時間足別詳細を含める
     * @param fromStartTimeFrame CSV出力開始時間足
     * @return 共通情報と対象時間足情報を連結したCSV文字列
     */
    string getCsv(
        bool isDetail,
        ENUM_TIMEFRAMES fromStartTimeFrame
    ) {
        string csv = this.getCsvPrefix(isDetail);

        for (int i = this.elliotList.Total() - 1; i >= 0; i--) {
            Elliot *elliot = this.elliotList.At(i);

            if (fromStartTimeFrame != PERIOD_CURRENT
                    && PeriodSeconds(elliot.marketContext.timeFrame)
                        > PeriodSeconds(fromStartTimeFrame)) {
                continue;
            }
            
            csv += elliot.getCsv(isDetail);
        }
        
        return csv;
    }
    
    /**
     * 時間足別の明細を連結する前のCSV共通項目を返す。
     */
    string getCsvPrefix(const bool isDetail) {
        string csv = StringFormat("%s,%s,", this.marketContext.symbolName, this.tradeTimeInfo.getCsvData());

        if (isDetail) {
            csv += StringFormat("%s,%s,%s,", this.todayRate.bidLabel, this.todayRate.askLabel, this.todayRate.spreadLabel);
            csv += StringFormat("%s,%s,%s,", this.todayRate.highLabel, this.todayRate.lowLabel, this.todayRate.diffLabel);

            csv += StringFormat("%s,", this.trendAlignDecision.getCsvData());
            csv += StringFormat("%s,", this.higherStochasticMainOrderDecision.getCsvData());
        }

        return csv;
    }

    /**
     * 指定時間足のElliotを取得する。
     *
     * @param fromTimeFrame 取得対象時間足
     * @return elliotList内要素への非所有参照。存在しない場合NULL
     */
    Elliot *getElliot(ENUM_TIMEFRAMES fromTimeFrame) {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);
        if (this.logger.isDebugOutputEnabled()) {
            this.logger.debug(__FUNCTION__, StringFormat("fromTimeFrame = %s", TimeUtil::convertTimeFrameToString(fromTimeFrame)));
        }
        
        for (int i = 0; i < this.elliotList.Total(); i++) {
            Elliot *elliot = this.elliotList.At(i);
            
            if (elliot.marketContext.timeFrame == fromTimeFrame) {
                LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);
                
                return elliot;
            }
        }
        
        LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);
        
        return NULL;
    }
    
    /**
     * 指定時間足から相対位置で上位足のElliotを取得する。
     *
     * @param fromTimeFrame 基準時間足
     * @param upper 上位方向へ移動する時間足数
     * @return elliotList内要素への非所有参照。存在しない場合NULL
     */
    Elliot *getElliot(ENUM_TIMEFRAMES fromTimeFrame, int upper) {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);
        if (this.logger.isDebugOutputEnabled()) {
            this.logger.debug(__FUNCTION__, StringFormat("fromTimeFrame = %s, upper = %d", TimeUtil::convertTimeFrameToString(fromTimeFrame), upper));
        }
        
        int index = this.timeFrameInfoAll.getIndex(fromTimeFrame);
        ENUM_TIMEFRAMES timeFrameTo = this.timeFrameInfoAll.getTimeFrame(index + upper);
        
        if (this.logger.isDebugOutputEnabled()) {
            this.logger.debug(__FUNCTION__, StringFormat("timeFrameTo = %s", TimeUtil::convertTimeFrameToString(timeFrameTo)));
        }

        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);
        
        return this.getElliot(timeFrameTo);
    }
    
    /**
     * 全時間足の分析結果を表示用テキストとして取得する。
     *
     * @param fromIncludeOriginal 再カウント前の主波ラベルを併記する場合true。
     * @return 各Elliotの表示文字列を改行で連結したテキスト
     */
    string getText(const bool fromIncludeOriginal = false) {
        string text = "";
                
        for (int i = this.elliotList.Total() - 1; i >= 0; i--) {
            Elliot *elliot = this.elliotList.At(i);
            
            text += StringFormat("%s\n", elliot.getText(fromIncludeOriginal));
            
        }
        
        return text;
        
    }
    
    /**
     * 現在時間足から指定上位足まで売買方向が一致するか判定する。
     *
     * @param fromTimeFrame 判定対象となる最上位時間足
     * @return 全対象時間足の売買方向が一致する場合true
     */
    bool isBuySell(ENUM_TIMEFRAMES fromTimeFrame) {
        if (this.elliotCurrent == NULL) {
            return false;
        }
        
        for (int i = this.elliotList.Total() - 1; i >= 0; i--) {
            Elliot *elliot = this.elliotList.At(i);
            
            if (elliot != NULL) {
                if (this.elliotCurrent.marketContext.timeFrame < elliot.marketContext.timeFrame 
                        && elliot.marketContext.timeFrame <= fromTimeFrame) {
                    if (this.elliotCurrent.isBuy != elliot.isBuy) {
                        return false;
                    }
                }
            }
            
        }
        
        return true;
    }

    /**
     * H4またはH1と現在足の売買方向が一致し、現在足からM15まで一致するか判定する。
     *
     * @return H4またはH1が現在足と一致し、現在足からM15まで一致する場合true
     */
    bool isBuySellH4OrH1AndM15() {
        if (this.elliotCurrent == NULL) {
            return false;
        }

        ENUM_TIMEFRAMES currentTimeFrame = this.elliotCurrent.marketContext.timeFrame;

        if (currentTimeFrame != PERIOD_M1
                && currentTimeFrame != PERIOD_M5
                && currentTimeFrame != PERIOD_M15) {
            return false;
        }

        Elliot *elliotH4 = this.getElliot(PERIOD_H4);
        Elliot *elliotH1 = this.getElliot(PERIOD_H1);

        if (elliotH4 == NULL || elliotH1 == NULL) {
            return false;
        }

        bool isHigherAligned = this.elliotCurrent.isBuy == elliotH4.isBuy
            || this.elliotCurrent.isBuy == elliotH1.isBuy;

        if (!isHigherAligned) {
            return false;
        }

        return this.isBuySell(PERIOD_M15);
    }
    
    /**
     * 現在時間足から指定上位足までOscillator値が±3で一致するか判定する。
     *
     * @param fromTimeFrame 判定対象となる最上位時間足
     * @param isBuy trueの場合+3、falseの場合-3を期待する
     * @return 全対象時間足が期待値と一致する場合true
     */
    bool isBuySellCount3(ENUM_TIMEFRAMES fromTimeFrame, bool isBuy) {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);
        if (this.logger.isDebugOutputEnabled()) {
            this.logger.debug(__FUNCTION__, StringFormat("fromTimeFrame = %s", TimeUtil::convertTimeFrameToString(fromTimeFrame)));
            this.logger.debug(__FUNCTION__, StringFormat("isBuy = %s", (string)isBuy));
        }
        
        if (this.elliotCurrent == NULL) {
            LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);
            
            return false;
        }
        
        int count = 3;
        
        if (!isBuy) {
            count = -3;
        }
        
        for (int i = this.elliotList.Total() - 1; i >= 0; i--) {
            Elliot *elliot = this.elliotList.At(i);
            
            if (elliot != NULL) {
                if (this.logger.isDebugOutputEnabled()) {
                    this.logger.debug(__FUNCTION__, StringFormat("elliot.timeFrameLabel = %s", elliot.marketContext.timeFrameLabel));
                }
                
                if (this.elliotCurrent.marketContext.timeFrame <= elliot.marketContext.timeFrame 
                        && elliot.marketContext.timeFrame <= fromTimeFrame) {
                    
                    if (this.logger.isDebugOutputEnabled()) {
                        this.logger.debug(__FUNCTION__, StringFormat("elliot.oscillator.oscillatorCount = %d", elliot.oscillator.oscillatorCount));
                    }
                    
                    if (count != elliot.oscillator.oscillatorCount) {
                        this.logger.debug(__FUNCTION__, "return false");
                        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);
                        
                        return false;
                    }
                }
            }
        }
        
        this.logger.debug(__FUNCTION__, "return true");
        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);
        
        return true;
    }
    
    /**
     * 全時間足分析で共有するOscillatorハンドルプールを設定する。
     *
     * @param fromOscillatorHandlePool 呼び出し元が所有するハンドルプール
     */
    void setOscillatorHandlePool(OscillatorHandlePool *fromOscillatorHandlePool) {
        this.oscillatorHandlePool = fromOscillatorHandlePool;
    }

    /**
     * 全時間足分析で共有するOscillatorハンドルプールを取得する。
     *
     * @return 呼び出し元が所有するプールへの非所有参照。未設定の場合はNULL。
     */
    OscillatorHandlePool *getOscillatorHandlePool() {
        return this.oscillatorHandlePool;
    }

    /**
     * H1エントリーのW1確認専用Elliotを設定する。
     *
     * 既存値を解放し、渡されたポインタの所有権を引き受ける。
     * elliotListへは追加しないため、D1以下の親子解析へ影響しない。
     *
     * @param fromElliotW1 W1確認専用Elliot。未取得の場合NULL
     */
    void setH1W1ConfirmationElliot(Elliot *fromElliotW1) {
        if (this.h1W1ConfirmationElliot == fromElliotW1) {
            return;
        }

        if (this.h1W1ConfirmationElliot != NULL) {
            delete this.h1W1ConfirmationElliot;
        }

        this.h1W1ConfirmationElliot = fromElliotW1;
    }

    /**
     * H1エントリーのW1確認専用Elliotを取得する。
     *
     * @return 本クラスが所有するW1確認専用Elliot。未取得の場合NULL
     */
    Elliot *getH1W1ConfirmationElliot() {
        return this.h1W1ConfirmationElliot;
    }

    /**
     * Elliott分析を開始する最上位時間足を設定する。
     *
     * PERIOD_CURRENTを指定した場合は、既存互換としてタイマー実行時はMN1、
     * その他通常時はD1から分析する。
     *
     * @param fromTimeFrame 分析開始時間足。自動選択する場合PERIOD_CURRENT
     */
    void setAnalysisStartTimeFrame(ENUM_TIMEFRAMES fromTimeFrame) {
        this.analysisStartTimeFrame = fromTimeFrame;
    }

    /**
     * 実行時の通貨強弱情報を設定する。
     *
     * @param fromCurrencyStrengthExecutionInfo DB取得済みの通貨強弱情報
     */
    void setCurrencyStrengthExecutionInfo(
        CurrencyStrengthExecutionInfo &fromCurrencyStrengthExecutionInfo
    ) {
        this.currencyStrengthExecutionInfo = fromCurrencyStrengthExecutionInfo;
    }
    
    
private:
    /** 直近の方向補正で最初に検出した失敗理由。 */
    string correctionFailureReason;

    /** 結果を初期化して次回の通常分析に再利用する時間足別Elliot。最大8個を所有する。 */
    CArrayObj reusableElliotList;

    /** 処理経過およびエラー出力用ロガー。 */
    Logger logger;
    
    /**
     * 時間足別Oscillatorハンドルプールへの非所有参照。
     *
     * ライフサイクルは呼び出し元が管理する。
     */
    OscillatorHandlePool *oscillatorHandlePool;
    
    /** Elliott分析を開始する最上位時間足。 */
    ENUM_TIMEFRAMES startTimeFrame;

    /** 明示指定されたElliott分析開始時間足。PERIOD_CURRENTの場合は自動選択。 */
    ENUM_TIMEFRAMES analysisStartTimeFrame;

    /**
     * 時間足構成および分析対象フラグの管理クラス。
     *
     * 本クラスが所有し、デストラクタで解放する。
     */
    TimeFrameInfoAll *timeFrameInfoAll;

    /**
     * 固定した観測系列は足と履歴の変化を、再取得する系列は直近2足のOHLCも確認する。
     *
     * @param fromOriginal 元分析。
     * @param fromTimeFrames 確認対象時間足。
     * @param fromPhase 補正前または補正後。
     * @return 全時間足の入力値が一致する場合true。
     */
    bool areOriginalRatesUnchanged(
        ElliotAll *fromOriginal,
        ENUM_TIMEFRAMES &fromTimeFrames[],
        const string fromPhase
    ) {
        for (int i = 0; i < ArraySize(fromTimeFrames); i++) {
            Elliot *elliot = fromOriginal.getElliot(fromTimeFrames[i]);
            if (elliot == NULL
                    || elliot.marketContext.symbolName != this.marketContext.symbolName
                    || elliot.marketContext.timeFrame != fromTimeFrames[i]
                    || elliot.getLatestWave() == NULL || elliot.getLatestPoint() == NULL) {
                this.correctionFailureReason = fromPhase + " " + TimeUtil::convertTimeFrameToString(fromTimeFrames[i])
                    + " の元波動が不足しています。";
                this.logger.error(__FUNCTION__, "original timeframe analysis is incomplete.");
                return false;
            }

            ZigZagPriceData *prices = elliot.getObservationPrices();
            if (prices != NULL) {
                if (!prices.matches(elliot.marketContext) || !prices.isCurrent()
                        || prices.getTime(0) != elliot.currentOhlcBarTime
                        || prices.getTime(1) != elliot.previousOhlcBarTime
                        || iTime(this.marketContext.symbolName, fromTimeFrames[i], 1) != elliot.previousOhlcBarTime) {
                    this.correctionFailureReason = fromPhase + " " + TimeUtil::convertTimeFrameToString(fromTimeFrames[i])
                        + " の固定系列と足時刻または履歴本数が一致しません。";

                    return false;
                }

                continue;
            }

            MqlRates rates[];
            ArraySetAsSeries(rates, true);
            if (CopyRates(this.marketContext.symbolName, fromTimeFrames[i], 0, 2, rates) != 2) {
                this.correctionFailureReason = fromPhase + " " + TimeUtil::convertTimeFrameToString(fromTimeFrames[i])
                    + " の照合用価格を取得できません。";
                this.logger.error(__FUNCTION__, "CopyRates failed while checking correction input.");
                return false;
            }

            if (rates[0].time <= 0 || rates[1].time <= 0
                    || rates[0].time != elliot.currentOhlcBarTime
                    || rates[1].time != elliot.previousOhlcBarTime) {
                this.correctionFailureReason = fromPhase + " " + TimeUtil::convertTimeFrameToString(fromTimeFrames[i])
                    + " の足時刻が変わりました。";

                return false;
            }

            if (rates[0].open != elliot.currentOhlcInfo.open
                    || rates[0].high != elliot.currentOhlcInfo.high
                    || rates[0].low != elliot.currentOhlcInfo.low
                    || rates[0].close != elliot.currentOhlcInfo.close
                    || rates[1].open != elliot.previousOhlcInfo.open
                    || rates[1].high != elliot.previousOhlcInfo.high
                    || rates[1].low != elliot.previousOhlcInfo.low
                    || rates[1].close != elliot.previousOhlcInfo.close) {
                this.correctionFailureReason = fromPhase + " " + TimeUtil::convertTimeFrameToString(fromTimeFrames[i])
                    + " のOHLCが変わりました。";
                if (this.logger.isDebugOutputEnabled()) {
                    this.logger.debug(__FUNCTION__, StringFormat(
                        "correction input changed. timeFrame=%s",
                        TimeUtil::convertTimeFrameToString(fromTimeFrames[i])
                    ));
                }

                return false;
            }
        }

        return true;
    }

    /**
     * コンストラクタ共通の初期値を設定する。
     */
    void initializeMembers() {
        this.execTime = 0;
        this.timerSeconds = 0;
        this.isTimer = false;
        this.deferHorizontalPoints = false;
        this.reusePastSegments = false;
        this.isAnalysisSucceeded = false;
        this.secondCorrectionTimeFrame = PERIOD_CURRENT;
        this.isSendMail = false;
        this.isMailValidationFileEnabled = false;
        this.elliotCurrent = NULL;
        this.h1W1ConfirmationElliot = NULL;
        this.oscillatorHandlePool = NULL;
        this.timeFrameInfoAll = NULL;
        this.analysisStartTimeFrame = PERIOD_CURRENT;
        this.currencyStrengthExecutionInfo.reset();
        this.isCurrencyStrengthEntryFilterEnabled = false;
        this.isH1DisplayWaveEntryLimitEnabled = false;
    }

    /**
     * 市場コンテキストと互換用フィールドを初期化する。
     *
     * @param fromMarketContext 分析対象の市場コンテキスト
     */
    void initializeMarketContext(MarketContext &fromMarketContext) {
        this.marketContext = fromMarketContext;

        this.logger.setLevel(LOG_INFO);
        this.logger.setMarketContext(this.marketContext);
        this.todayRate.setMarketContext(this.marketContext);
        this.lossCut.setMarketContext(this.marketContext);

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
     * 上位足トレンド一致判定を設定する。
     */
    void setTrendAlignDecision() {
        this.trendAlignDecision.setData(
            this.getElliot(PERIOD_D1),
            this.getElliot(PERIOD_H4),
            this.getElliot(PERIOD_H1),
            this.getElliot(PERIOD_M15)
        );
    }
    
    /**
     * 上位足ストキャスMain0並び順多数決判定を設定する。
     */
    void setHigherStochasticMainOrderDecision() {
        this.higherStochasticMainOrderDecision.setData(
            this.getElliot(PERIOD_D1),
            this.getElliot(PERIOD_H4),
            this.getElliot(PERIOD_H1)
        );
    }
    
    /**
     * 分析済み一覧から所有権を移し、結果を初期化した外側のElliotだけを保持する。
     */
    void recycleElliots() {
        while (this.elliotList.Total() > 0) {
            Elliot *elliot = this.elliotList.Detach(this.elliotList.Total() - 1);
            if (elliot == NULL) {
                continue;
            }

            elliot.resetForAnalysis();
            if (this.reusableElliotList.Total() >= 8 || !this.reusableElliotList.Add(elliot)) {
                delete elliot;
            }
        }
    }

    /**
     * 同じ銘柄・時間足の未使用オブジェクトを取り出し、なければ新規作成する。
     * 戻り値の所有権は呼出側へ移る。再利用候補は登録時に初期化済み。
     */
    Elliot *acquireElliot(MarketContext &fromMarketContext) {
        for (int i = 0; i < this.reusableElliotList.Total(); i++) {
            Elliot *elliot = this.reusableElliotList.At(i);
            if (elliot != NULL && elliot.marketContext.symbolName == fromMarketContext.symbolName
                    && elliot.marketContext.timeFrame == fromMarketContext.timeFrame) {
                return this.reusableElliotList.Detach(i);
            }
        }

        return new Elliot(fromMarketContext);
    }

    /**
     * 分析対象時間足ごとのElliotを上位足から順に取得して分析する。
     *
     * 全対象時間足を生成できた場合にisAnalysisSucceededをtrueへ設定し、
     * 現在時間足に対応するelliotCurrentを保持する。
     * @param fromKeepPrices M5観測の方向補正用に価格系列を残す場合true。
     */
    void setElliotAll(const bool fromKeepPrices = false) {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);
        
        CArrayObj *timeFrameInfoList = &(timeFrameInfoAll.timeFrameInfoList);
        
        int total = timeFrameInfoList.Total();
        
        if (this.logger.isDebugOutputEnabled()) {
            this.logger.debug(__FUNCTION__, StringFormat("total = %d", total));
        }
        
        int countTarget = 0;
        int countElliot = 0;
        
        for (int i = total - 1; i >= 0; i--) {
            if (this.logger.isDebugOutputEnabled()) {
                this.logger.debug(__FUNCTION__, StringFormat("i = %d", i));
            }
            
            TimeFrameInfo *timeFrameInfo = timeFrameInfoList.At(i);
            
            if (this.logger.isDebugOutputEnabled()) {
                this.logger.debug(__FUNCTION__, StringFormat("timeFrameInfo = %s", timeFrameInfo.toString()));
            }
            
            if (timeFrameInfo.isElliotTarget) {
                countTarget++;
                
                ulong frameStarted = 0;
                if (DrawWorkload::isActive()) {
                    frameStarted = GetMicrosecondCount();
                }

                Elliot *elliot = this.setElliot(timeFrameInfo.timeFrame, fromKeepPrices);
                DrawWorkload::recordAnalysisFrame(timeFrameInfo.timeFrame, frameStarted);
                
                if (elliot == NULL) {
                    break;
                }
                
                if (!this.elliotList.Insert(elliot, 0)) {
                    delete elliot;
                    break;
                }

                countElliot++;
            }
        }
        
        if (countTarget == countElliot) {
            this.isAnalysisSucceeded = true;
        }
        
        this.elliotCurrent = this.getElliot(this.marketContext.timeFrame);
        
        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);
    }
    
    /**
     * 指定時間足のElliotを再利用または生成し、今回の直上位足と連携して分析する。
     *
     * @param fromTimeFrame 分析対象時間足
     * @param fromKeepPrices 観測の価格系列を保持する場合true。
     * @return 生成したElliot。分析失敗時NULL。成功時の所有権は呼び出し側へ移る
     */
    Elliot *setElliot(ENUM_TIMEFRAMES fromTimeFrame, const bool fromKeepPrices) {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);
        
        if (this.logger.isDebugOutputEnabled()) {
            this.logger.debug(__FUNCTION__, StringFormat("fromTimeFrame = %s", TimeUtil::convertTimeFrameToString(fromTimeFrame)));
        }
        
        MarketContext elliotMarketContext = this.marketContext;
        elliotMarketContext.setTimeFrame(fromTimeFrame);
        Elliot *elliot = this.acquireElliot(elliotMarketContext);
        if (elliot == NULL) {
            return NULL;
        }
        
        Elliot *elliotUppaer = NULL;
        
        if (fromTimeFrame != PERIOD_MN1) {
            elliotUppaer = this.getElliot(fromTimeFrame, 1);
        }
        
        
        if (this.deferHorizontalPoints && !fromKeepPrices) {
            elliot.deferHorizontalPointList();
        }

        if (this.reusePastSegments && !fromKeepPrices) {
            elliot.enablePastSegmentReuse();
        }

        if (!elliot.analyze(elliotUppaer, oscillatorHandlePool, fromKeepPrices)) {
            this.logger.error(__FUNCTION__, StringFormat("elliot.analyze false timeFrame = %s", TimeUtil::convertTimeFrameToString(fromTimeFrame)));

            delete elliot;
            
            LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);
            
            return NULL;
        }
        
        elliot.setParentElliot(elliot);
        
        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);
        
        return elliot;
    }
    
    /**
     * Elliott分析対象の時間足範囲を設定する。
     *
     * 明示された分析開始足を優先する。未指定の場合は、タイマー実行時はMN1、
     * その他通常時はD1を開始時間足として現在時間足までを対象にする。
     *
     * @param fromTimeFrame 呼び出し元時間足。現在は保持済みtimeFrameを終了足に使用する
     */
    void setTimeFrame(ENUM_TIMEFRAMES fromTimeFrame) {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);
        
        if (this.analysisStartTimeFrame != PERIOD_CURRENT) {
            this.startTimeFrame = this.analysisStartTimeFrame;
        } else if (this.isTimer) {
            this.startTimeFrame = PERIOD_MN1;
        } else {
            this.startTimeFrame = PERIOD_D1;
        }
        
        this.timeFrameInfoAll.setElliotTarget(
            this.startTimeFrame,
            this.marketContext.timeFrame
        );
        
        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);
    }
};

#endif // ELLIOT_ALL_MQH















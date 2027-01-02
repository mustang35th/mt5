//+------------------------------------------------------------------+
//|                                        ExpertAdvisorMTF_3in3.mqh |
//|                                  Copyright 2025, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2025, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_EXPERT_ADVISOR_EXPERT_ADVISOR_MTF_3IN3_MQH
#define MSTNG_EXPERT_ADVISOR_EXPERT_ADVISOR_MTF_3IN3_MQH

#include <Mstng\Common\AlertCorrectionTimeFrame.mqh>
#include <Mstng\Elliot\Decision\H1RangeWarningAnalyzer.mqh>
#include <Mstng\ExpertAdvisor\AbstractExpertAdvisor.mqh>
#include <Mstng\ExpertAdvisor\Alert\Mtf3In3AlertResult.mqh>
#include <Mstng\ExpertAdvisor\Entry\ElliotCorrectionResources.mqh>
#include <Mstng\ExpertAdvisor\Entry\ElliotEntryReason.mqh>
#include <Mstng\ExpertAdvisor\Entry\Mtf3In3AddedPointPolicy.mqh>
#include <Mstng\ExpertAdvisor\Entry\Mtf3In3DirectionCorrection.mqh>
#include <Mstng\ExpertAdvisor\Entry\Mtf3In3Ema200DistancePolicy.mqh>
#include <Mstng\ExpertAdvisor\H1\H1DirectionAlignmentDecision.mqh>
#include <Mstng\ExpertAdvisor\H1\H1DirectionAlignmentMode.mqh>
#include <Mstng\ExpertAdvisor\H1\H1DirectionAlignmentResult.mqh>
#include <Mstng\ExpertAdvisor\H1\H1Ema200ConfirmationMode.mqh>
#include <Mstng\ExpertAdvisor\H1\H1W1ConfirmationMode.mqh>
#include <Mstng\ExpertAdvisor\H1\H1W1ConfirmationResult.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankValidator.mqh>

/**
 * 複数時間足のElliott波動、GMMAおよびEMA200を使用してエントリーを判定する。
 */
class ExpertAdvisorMTF_3in3 : public AbstractExpertAdvisor {
public:

    /**
     * 分析対象と描画設定を指定して初期化する。
     *
     * @param fromSymbolName 分析対象シンボル。
     * @param fromTimeFrame 分析対象時間足。
     * @param fromIsDrawArrow シグナル矢印を描画する場合true。
     * @param fromH1W1ConfirmationMode H1エントリーのW1確認モード。
     * @param fromH1DirectionAlignmentMode H1エントリーの方向一致モード。
     * @param fromH1Ema200ConfirmationMode H1エントリーのEMA200確認モード。
     */
    ExpertAdvisorMTF_3in3(
        string fromSymbolName,
        ENUM_TIMEFRAMES fromTimeFrame,
        bool fromIsDrawArrow = true,
        H1W1ConfirmationMode fromH1W1ConfirmationMode =
            H1_W1_CONFIRMATION_OBSERVE_ONLY,
        H1DirectionAlignmentMode fromH1DirectionAlignmentMode =
            H1_DIRECTION_ALIGNMENT_D1_TO_H1,
        H1Ema200ConfirmationMode fromH1Ema200ConfirmationMode =
            H1_EMA200_CONFIRMATION_H1_ONLY
    ) {
        MarketContext context(fromSymbolName, fromTimeFrame);
        this.initialize(
            context,
            fromIsDrawArrow,
            fromH1W1ConfirmationMode,
            fromH1DirectionAlignmentMode,
            fromH1Ema200ConfirmationMode
        );
    }

    /**
     * 市場コンテキストと描画設定を指定して初期化する。
     *
     * @param fromMarketContext 分析対象の市場コンテキスト。
     * @param fromIsDrawArrow シグナル矢印を描画する場合true。
     * @param fromH1W1ConfirmationMode H1エントリーのW1確認モード。
     * @param fromH1DirectionAlignmentMode H1エントリーの方向一致モード。
     * @param fromH1Ema200ConfirmationMode H1エントリーのEMA200確認モード。
     */
    ExpertAdvisorMTF_3in3(
        MarketContext &fromMarketContext,
        bool fromIsDrawArrow = true,
        H1W1ConfirmationMode fromH1W1ConfirmationMode =
            H1_W1_CONFIRMATION_OBSERVE_ONLY,
        H1DirectionAlignmentMode fromH1DirectionAlignmentMode =
            H1_DIRECTION_ALIGNMENT_D1_TO_H1,
        H1Ema200ConfirmationMode fromH1Ema200ConfirmationMode =
            H1_EMA200_CONFIRMATION_H1_ONLY
    ) {
        this.initialize(
            fromMarketContext,
            fromIsDrawArrow,
            fromH1W1ConfirmationMode,
            fromH1DirectionAlignmentMode,
            fromH1Ema200ConfirmationMode
        );
    }

    /**
     * デストラクタ。
     */
    ~ExpertAdvisorMTF_3in3() {
        this.releaseCorrectedElliotAll();
    }

    /**
     * 直近のanalyze()で最初に未達となったシグナル条件、未評価または全通過を返す。
     */
    Mtf3In3JudgeStep getJudgeStep() const {
        return this.judgeStep;
    }

    /**
     * 保存用に今回のENTRYで参照したH1親波の値幅判定を返す。
     * 未評価時は初期状態のままとし、通知用の判定は使用しない。
     */
    H1RangeWarning getEntryH1Range() const {
        return this.entryH1Range;
    }

    /**
     * 通常版とMonitorが使う上位足の追加点上限を設定する。負数は無制限。
     */
    void setHigherAddedPointLimit(const int fromLimit) {
        this.higherAddedPointLimit = fromLimit;
    }

    /**
     * 通常版が設定したH1値幅注意を、通知前に確定する場合true。
     * 他の呼出元は既定のfalseを維持し、注意情報を変更しない。
     */
    void setH1RangeWarningPreparationEnabled(const bool fromEnabled) {
        this.h1RangeWarningPreparationEnabled = fromEnabled;
    }

    /**
     * M1・M5でZigZag確定またはGMMAを待つ未消費のシグナルだけを準備色にする。
     * 波動条件は採用した分析、回数は補正前の基準ポイントと方向で確認する。
     * @param fromSignalCount Monitorは通貨ごとの確定回数を指定する。省略時は分析時の回数を使う。
     * @return BUYは1、SELLは-1、準備対象外は0。
     */
    int getBackgroundPreparationDirection(SignalCount *fromSignalCount = NULL) {
        if (this.marketContext.timeFrame != PERIOD_M1 && this.marketContext.timeFrame != PERIOD_M5) {
            return 0;
        }

        Mtf3In3JudgeStep step = this.getJudgeStep();
        if (step != MTF3IN3_JUDGE_ZIGZAG && step != MTF3IN3_JUDGE_GMMA_TREND
                && step != MTF3IN3_JUDGE_GMMA_CROSS) {
            return 0;
        }

        // ZigZagで止まった場合だけ、まだ評価されていない対象時間足の波動条件を確認する。
        if (step == MTF3IN3_JUDGE_ZIGZAG && !this.isTimeFrameWaveConditionMatched()) {
            return 0;
        }

        SignalCount *signalCount = fromSignalCount;
        if (signalCount == NULL) {
            signalCount = this.analysisSignalCount;
        }

        ElliotAll *sourceAnalysis = this.getSourceElliotAll();
        if (sourceAnalysis == NULL || sourceAnalysis.elliotCurrent == NULL || signalCount == NULL) {
            return 0;
        }

        ZigZagPoint *point = sourceAnalysis.elliotCurrent.getLatestPoint2();
        if (point == NULL || point.barTime <= 0 || signalCount.getCount(
                point.barTime, sourceAnalysis.elliotCurrent.isBuy) >= this.entryCountResult) {
            return 0;
        }

        if (this.isBuy) {
            return 1;
        }

        return -1;
    }

    /**
     * 今回のM1エントリー判定で背景を準備色にする方向を取得する。
     *
     * @return BUYは1、SELLは-1、準備対象外は0。
     */
    virtual int getM1BackgroundPreparationDirection() {
        return 0;
    }

    /**
     * 直近のMTF_3in3アラート判定結果を取得する。
     *
     * @return analyze()で確定したアラートおよびエントリー判定結果。
     */
    Mtf3In3AlertResult getAlertResult() {
        Mtf3In3AlertResult result;
        result.reset();

        result.isJudge = this.isJudgeMatched;
        result.signalCount = this.signalCountResult;
        result.entryCount = this.entryCountResult;

        if (this.isJudgeMatched
                && this.signalCountResult == this.entryCountResult) {
            result.isEntryCountMatch = true;
        }

        result.isEntryEvaluated = this.isEntryEvaluated;
        result.isAlert = this.isAlert;
        result.isEntry = this.isEntry;
        result.isSendMail = this.isSendMail;
        result.isBuy = this.isBuy;
        result.w1ConfirmationMode = this.w1ConfirmationResult.mode;
        result.w1ConfirmationState = this.w1ConfirmationResult.state;
        result.isW1ConfirmationAvailable =
            this.w1ConfirmationResult.isAvailable;
        result.isW1ConfirmationValid =
            this.w1ConfirmationResult.isValid;
        result.isW1DirectionMatched =
            this.w1ConfirmationResult.isDirectionMatched;
        result.w1Ema200Direction =
            this.w1ConfirmationResult.ema200Direction;
        result.isW1Ema200Matched =
            this.w1ConfirmationResult.isEma200Matched;
        result.isW1ConfirmationPassed =
            this.w1ConfirmationResult.isPassed;
        result.h1DirectionAlignmentMode =
            this.h1DirectionAlignmentResult.mode;
        result.h1DirectionAlignmentState =
            this.h1DirectionAlignmentResult.state;
        result.isH1DirectionAlignmentAvailable =
            this.h1DirectionAlignmentResult.isAvailable;
        result.isH1DirectionAlignmentValid =
            this.h1DirectionAlignmentResult.isValid;
        result.h1DirectionAlignmentDirection =
            this.h1DirectionAlignmentResult.direction;
        result.isH1Mn1DirectionMatched =
            this.h1DirectionAlignmentResult.isMn1DirectionMatched;
        result.isH1W1DirectionMatched =
            this.h1DirectionAlignmentResult.isW1DirectionMatched;
        result.isH1DirectionAlignmentPassed =
            this.h1DirectionAlignmentResult.isPassed;

        if (!this.isEntryEvaluated) {
            return result;
        }

        result.entryResult = this.entryResult;
        result.currentElliotLabel = this.currentElliotLabel;
        result.isEntryWave = this.isEntryWaveResult;
        result.closeEma200DiffPips = this.closeEma200DiffPipsResult;
        result.maxCloseEma200DiffPips = this.maxCloseEma200DiffPipsResult;
        result.isEma200DistanceWithin = this.isEma200DistanceWithinResult;

        return result;
    }

    /**
     * 直近のエントリー判定に採用した分析結果を取得する。
     *
     * 戻り値は変更・解放せず、次回分析・市場変更・本インスタンス破棄より前に
     * 必要な値をスナップショットへコピーする。
     *
     * @return 採用した分析への非所有参照。未採用の場合はNULL。
     */
    ElliotAll *getJudgmentElliotAll() {
        return this.elliotAll;
    }

    /**
     * 通常版の方向補正を有効にする。
     */
    void enableIndicatorDirectionCorrection() {
        this.directionCorrection.enabled = true;
    }

    /**
     * 判定用分析を採用できなかった理由を取得する。
     *
     * @return 詳細診断に未対応、または選択成功の場合は空文字列。
     */
    virtual string getJudgmentAnalysisRejectReason() {
        return this.directionCorrection.reason;
    }

    /**
     * 直近のanalyze()で、採用する補正分析の準備に失敗したか取得する。
     * 方向条件の不一致とは区別するための診断であり、既存判定は変更しない。
     *
     * @return 対応する戦略で補正分析の再試行が必要な場合true。
     */
    virtual bool isJudgmentPreparationPending() {
        return false;
    }

    /**
     * 直近の判定で分析方向を補正した時間足を取得する。
     *
     * @return 補正を採用した場合はその時間足、未採用時はPERIOD_CURRENT。
     */
    virtual ENUM_TIMEFRAMES getCorrectionTimeFrame() {
        if (this.correctedElliotAll != NULL && this.elliotAll == this.correctedElliotAll) {
            return this.correctedTimeFrame;
        }

        return PERIOD_CURRENT;
    }

    /**
     * 直近の判定に採用した分析からアラート文言を取得する。
     *
     * @return チャートと同じ文言。分析未採用の場合は空文字列。
     */
    string getJudgmentAlertText() {
        if (this.elliotAll == NULL) {
            return "";
        }

        return this.getChartAlertText();
    }

protected:
    /** この戦略が所有し、次回の分析にも再利用する補正結果。 */
    ElliotAll *correctedElliotAll;

    /** 補正対象の時間足。未補正時はPERIOD_CURRENT。 */
    ENUM_TIMEFRAMES correctedTimeFrame;

    /** 通常版のみで使用する補正判定。 */
    Mtf3In3DirectionCorrection directionCorrection;

    /** 今回の採用分析で計算したENTRY用のH1親波統計。分析を跨いで使用しない。 */
    H1RangeWarning entryH1Range;

    /** H1エントリーのEMA200確認モード。 */
    H1Ema200ConfirmationMode h1Ema200ConfirmationMode;

    /** H1エントリーの方向一致モード。 */
    H1DirectionAlignmentMode h1DirectionAlignmentMode;

    /** 直近のH1方向一致診断結果。 */
    H1DirectionAlignmentResult h1DirectionAlignmentResult;

    /** H1エントリーのW1確認モード。 */
    H1W1ConfirmationMode h1W1ConfirmationMode;

    /** 直近のW1確認診断結果。 */
    H1W1ConfirmationResult w1ConfirmationResult;

    /**
     * H1の週足・方向一致・EMA200の確認モードをまとめて反映する。
     */
    void setH1ConfirmationModes(const H1W1ConfirmationMode fromH1W1ConfirmationMode,
            const H1DirectionAlignmentMode fromH1DirectionAlignmentMode,
            const H1Ema200ConfirmationMode fromH1Ema200ConfirmationMode) {
        this.h1DirectionAlignmentMode = fromH1DirectionAlignmentMode;
        this.h1Ema200ConfirmationMode = fromH1Ema200ConfirmationMode;
        this.h1W1ConfirmationMode = fromH1W1ConfirmationMode;
    }

    /**
     * M15・H1の表示文字列に、採用した補正の時間足だけを追記する。
     */
    string withJudgmentCorrection(const string fromText) {
        ENUM_TIMEFRAMES correctionTimeFrame = this.getCorrectionTimeFrame();
        if (fromText == "" || correctionTimeFrame == PERIOD_CURRENT) {
            return fromText;
        }

        return fromText + AlertCorrectionTimeFrame::chartSuffix(correctionTimeFrame,
            this.elliotAll.secondCorrectionTimeFrame, true);
    }

    /**
     * M15・H1の採用時間足から、メールに補正分析を添付するか決める。
     */
    void sendAdoptedJudgmentMail() {
        ENUM_TIMEFRAMES correctionTimeFrame = this.getCorrectionTimeFrame();
        this.sendJudgmentAlertMail(correctionTimeFrame != PERIOD_CURRENT, correctionTimeFrame);
    }

    /**
     * 各時間足が判定した補正の有無に従い、補正時だけ判定後の分析を添付する。
     */
    void sendJudgmentAlertMail(const bool fromCorrected, const ENUM_TIMEFRAMES fromCorrectionTimeFrame) {
        ElliotAll *sourceAnalysis = this.getSourceElliotAll();
        if (fromCorrected) {
            Mail::sendMail(sourceAnalysis, this.isSendMail, this.elliotAll,
                fromCorrectionTimeFrame, this.getChartAlertText());
            return;
        }

        Mail::sendMail(sourceAnalysis, this.isSendMail);
    }

    /**
     * 分析失敗または終了時に補正結果を解放する。
     */
    void releaseCorrectedElliotAll() {
        ElliotCorrectionResources::reset(this.correctedElliotAll, this.correctedTimeFrame);
    }

    /**
     * 診断と補正結果を初期化し、補正分析の確保済み領域は保持する。
     */
    virtual void resetStrategySpecificAnalysisOutcome() override {
        this.directionCorrection.reset();
        if (this.entryH1Range.enabled) {
            this.entryH1Range.clear();
        }

        this.judgeStep = MTF3IN3_JUDGE_NOT_EVALUATED;
        this.resetTimeFrameDirectionAlignmentResult();
        this.resetTimeFrameHigherConfirmationResult();
        ElliotCorrectionResources::prepareForAnalysis(this.correctedElliotAll, this.correctedTimeFrame);
    }

    /**
     * 採用分析と取得済みレートから注意結果を一度だけ確定し、メール・保存で共有する。
     */
    virtual void prepareAlertNotification() override {
        if (!this.h1RangeWarningPreparationEnabled) {
            return;
        }

        ElliotAll *sourceAnalysis = this.getSourceElliotAll();
        if (sourceAnalysis == NULL) {
            return;
        }

        H1RangeWarning warning;
        H1RangeWarningAnalyzer::buildForNotification(this.elliotAll, this.isBuy,
            this.entryH1Range, sourceAnalysis.h1RangeWarning, warning);
        sourceAnalysis.h1RangeWarning = warning;
    }

    /**
     * スプレッド、トレンド、波動および各テクニカル条件からシグナルを判定する。
     *
     * @return すべての判定条件を満たす場合true。
     */
    bool isJudge() {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);
        
        this.judgeStep = this.evaluateJudgeStep();
        bool isJudge = this.judgeStep == MTF3IN3_JUDGE_PASSED;

        if (this.logger.isDebugOutputEnabled()) {
            this.logger.debug(__FUNCTION__, StringFormat("isJudge = %s", (string)isJudge));
        }

        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);
        
        return isJudge;
    }        

    /**
     * Elliott波動条件を確認し、エントリーおよびメール送信フラグを設定する。
     */
    void setEntry() {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);
        
        this.resetEntryValidation();
        this.alertText = this.buildAlertText();
        
        ElliotAll *sourceAnalysis = this.getSourceElliotAll();
        sourceAnalysis.mailTitile = StringFormat("【%s】", this.alertText);

        Elliot *entryWaveElliot = this.elliotCurrent;
        if (entryWaveElliot == NULL || entryWaveElliot.getLatestPoint() == NULL) {
            this.entryResult = ElliotEntryReason::ELLIOT_LABEL_REJECTED;
            LogUtil::printMethodEnd(this.logger, __FUNCTION__, false);
            return;
        }

        ZigZagPoint *latestPoint = entryWaveElliot.getLatestPoint();
        this.currentElliotLabel = latestPoint.elliotLabel;
        this.isEntryWaveResult = this.isEntryWave(entryWaveElliot);
        string timeFrameRejectReason = "";
        bool isTimeFrameEntryAllowed =
            this.isTimeFrameEntryConditionMatched(timeFrameRejectReason);

        double closeEma200DiffPips =
            this.elliotCurrent.oscillator.ema200.closeEma200DiffPips;
        this.closeEma200DiffPipsResult = MathAbs(closeEma200DiffPips);
        this.maxCloseEma200DiffPipsResult = this.getTimeFrameMaxCloseEma200DiffPips();
        this.isEma200DistanceWithinResult = this.isTimeFrameEma200DistanceWithin();

        string rejectReason = this.resolveEntryRejectReason(isTimeFrameEntryAllowed, timeFrameRejectReason);
        if (rejectReason != "") {
            this.entryResult = rejectReason;
        } else if (this.tryRegisterEntryScope()) {
            this.isEntry = true;
            this.entryResult = ElliotEntryReason::ENTRY;

            if (this.shouldSendMail()) {
                this.isSendMail = true;
            }
        }

        if (this.logger.isDebugOutputEnabled()) {
            this.logger.debug(__FUNCTION__, StringFormat("isEntry = %s", (string)this.isEntry));
            this.logger.debug(__FUNCTION__, StringFormat("isSendMail = %s", (string)this.isSendMail));
        }
        
        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);
    }

    /**
     * 時間足固有の波動条件を判定する。
     *
     * @return 時間足固有の波動条件を満たす場合true。
     */
    virtual bool isTimeFrameWaveConditionMatched() {
        return this.isEntryWave(this.elliotHigher2)
            && this.isEntryWave(this.elliotHigher1)
            && this.isEntryWave(this.elliotCurrent);
    }

    /**
     * 時間足固有のZigZag確定条件を判定する。
     *
     * @return 現在足の最新ZigZagポイントが確定している場合true。
     */
    virtual bool isTimeFrameZigZagConfirmedConditionMatched() {
        return this.expertAdvisorElliot.isZigZagConfirmed(
            this.elliotCurrent
        );
    }

    /**
     * 時間足固有のGMMA条件を評価する。標準は現在足のトレンド・クロスを確認する。
     */
    virtual Mtf3In3JudgeStep evaluateGmmaJudgeStep() {
        if (!this.expertAdvisorOscillator.isGmmaTrend_2(this.elliotCurrent, this.isBuy)) {
            return MTF3IN3_JUDGE_GMMA_TREND;
        }

        if (!this.expertAdvisorOscillator.isGmmaCross_2(this.elliotCurrent, this.isBuy)) {
            return MTF3IN3_JUDGE_GMMA_CROSS;
        }

        return MTF3IN3_JUDGE_PASSED;
    }

    /**
     * シグナル回数を加算する前にEMA200を確認し、最初の未達条件を返す。
     */
    virtual Mtf3In3JudgeStep evaluateEma200JudgeStep() {
        if (!this.isTimeFrameEma200ConditionMatched()) {
            return MTF3IN3_JUDGE_EMA200;
        }

        return MTF3IN3_JUDGE_PASSED;
    }

    /**
     * 時間足固有のEMA200方向条件を判定する。
     *
     * @return 時間足固有のEMA200方向条件を満たす場合true。
     */
    virtual bool isTimeFrameEma200ConditionMatched() {
        return this.expertAdvisorEma200.isEma200BuySellOrNone(
            this.elliotHigher2
        )
            && this.expertAdvisorEma200.isEma200BuySell(
                this.elliotHigher1
            )
            && this.expertAdvisorEma200.isEma200BuySell(
                this.elliotCurrent
            );
    }

    /**
     * 時間足固有の上位足確認条件を判定する。
     *
     * @return 時間足固有の上位足確認条件を満たす場合true。
     */
    virtual bool isTimeFrameHigherConfirmationConditionMatched() {
        return true;
    }

    /**
     * 現在足からD1までの分析方向一致を判定する。
     *
     * @return 対象足の分析方向がすべて一致する場合true。
     */
    virtual bool isTimeFrameAnalysisDirectionConditionMatched() {
        return this.elliotAll.isBuySell(PERIOD_D1);
    }

    /**
     * 時間足固有の売買方向一致条件を判定する。
     *
     * @return 時間足固有の方向一致条件を満たす場合true。
     */
    virtual bool isTimeFrameDirectionAlignmentConditionMatched() {
        return true;
    }

    /**
     * M15・H1で採用分析を判定し、補正した場合だけ元分析を照合に使う。
     */
    bool evaluateH1DirectionAlignment() {
        H1DirectionAlignmentDecision decision;
        ElliotAll *originalAnalysis = NULL;
        ENUM_TIMEFRAMES correctionTimeFrame = this.getCorrectionTimeFrame();
        if (correctionTimeFrame != PERIOD_CURRENT) {
            originalAnalysis = this.getSourceElliotAll();
        }

        return decision.evaluate(
            this.h1DirectionAlignmentMode,
            this.elliotAll,
            this.h1DirectionAlignmentResult,
            originalAnalysis,
            correctionTimeFrame
        );
    }

    /**
     * 順位の有効性と方向を確認した後、売買方向に合う1位または8位を許可する。
     */
    bool matchesExtremeRank(const int fromBaseRank, const int fromQuoteRank) {
        return CurrencyStrengthRankValidator::hasExtremeForSide(fromBaseRank, fromQuoteRank, this.isBuy);
    }

    /**
     * 時間足固有の追加エントリー条件を判定する。
     *
     * @param fromRejectReason 条件未達時の結果コード。
     * @return 時間足固有の追加条件を満たす場合true。
     */
    virtual bool isTimeFrameEntryConditionMatched(
        string &fromRejectReason
    ) {
        fromRejectReason = "";

        return true;
    }

    /**
     * 現在足とEMA200の距離制限を使用するか判定する。
     *
     * @return 距離制限を使用する場合true。
     */
    virtual bool isTimeFrameEma200DistanceRequired() {
        return true;
    }

    /**
     * 現在足のEMA200距離上限を取得する。
     *
     * @return 許容距離pips。
     */
    virtual double getTimeFrameMaxCloseEma200DiffPips() {
        Mtf3In3Ema200DistancePolicy policy;

        return policy.getMaxCloseEma200DiffPips(this.marketContext.timeFrame);
    }

    /**
     * 現在足の有効なEMA200距離が上限以内か判定する。
     *
     * @return 上限と同値を含め、絶対距離が許容範囲内の場合true。
     */
    bool isTimeFrameEma200DistanceWithin() {
        if (this.elliotCurrent == NULL) {
            return false;
        }

        double distancePips = this.elliotCurrent.oscillator.ema200.closeEma200DiffPips;
        double maxDistancePips = this.getTimeFrameMaxCloseEma200DiffPips();
        if (!MathIsValidNumber(distancePips) || MathAbs(distancePips) == EMPTY_VALUE
                || !MathIsValidNumber(maxDistancePips) || maxDistancePips == EMPTY_VALUE
                || maxDistancePips <= 0.0) {
            return false;
        }

        return MathAbs(distancePips) <= maxDistancePips;
    }

    /**
     * 時間足固有のエントリー範囲を登録する。
     *
     * @return 登録不要、または新規登録できた場合true。
     */
    virtual bool tryRegisterEntryScope() {
        return true;
    }

    /**
     * エントリー成立時にメールを送信するか判定する。
     *
     * @return メールを送信する場合true。
     */
    virtual bool shouldSendMail() {
        return false;
    }

    /**
     * 上位足と現在足の波動情報からアラート表示文字列を生成する。
     *
     * @return アラート表示文字列。
     */
    virtual string buildAlertText() {
        return this.getTwoTimeFrameAlertText();
    }

    /**
     * 指定したElliotの最新ポイントが第1波または第3波か判定する。
     *
     * @param fromElliot 判定対象。
     * @return 最新ポイントが第1波または第3波の場合true。
     */
    virtual bool isEntryWave(Elliot *fromElliot) {
        return this.isElliot1or3(fromElliot);
    }

    /**
     * M5第3波・C波のフィボナッチエクスパンション上限を確認する。
     *
     * @return M5第3波・C波以外、またはFEが許容上限以下の場合true。
     */
    bool isM5EntryFibonacciExpansionWithin() {
        return this.isM5Elliot3OrCFibonacciExpansionWithin();
    }

    /**
     * M5エントリー対象のH1表示波を使用済みとして登録する。
     *
     * @return H1表示波を新規登録できた場合true。
     */
    bool tryRegisterH1EntryScope() {
        return this.tryRegisterH1DisplayWaveEntry();
    }

    /**
     * 元分析の上位1足と現在足の波動情報からアラート表示文字列を生成する。
     *
     * @return アラート表示文字列。
     */
    string getTwoTimeFrameAlertText() {
        ElliotAll *sourceAnalysis = this.getSourceElliotAll();
        Elliot *sourceCurrent = sourceAnalysis.elliotCurrent;
        Elliot *sourceHigher = sourceAnalysis.getElliot(this.marketContext.timeFrame, 1);
        if (sourceCurrent == NULL || sourceHigher == NULL
                || sourceHigher.getLatestWave() == NULL) {
            return "";
        }

        Wave *latestWaveHigher = sourceHigher.getLatestWave();
        string text = latestWaveHigher.trendLabel;
        text += sourceHigher.getLatestPointElliotLabel();
        text += "-";
        text += sourceCurrent.getLatestPointElliotLabel();

        return text;
    }

    /**
     * 元分析の上位2足と現在足の波動情報からアラート表示文字列を生成する。
     *
     * @return アラート表示文字列。
     */
    string getThreeTimeFrameAlertText() {
        return this.getThreeTimeFrameAlertText(this.getSourceElliotAll());
    }

    /**
     * 指定した分析の上位2足と現在足からアラート表示文字列を生成する。
     *
     * @param fromAnalysis 表示に使用する分析結果。
     * @param fromIncludeOriginal 再カウント前の主波ラベルを併記する場合true。
     * @return 上位2足の波動方向と3足の波動ラベル。分析が不足する場合は空文字列。
     */
    string getThreeTimeFrameAlertText(ElliotAll *fromAnalysis, const bool fromIncludeOriginal = false) {
        if (fromAnalysis == NULL) {
            return "";
        }

        Elliot *analysisCurrent = fromAnalysis.elliotCurrent;
        Elliot *analysisHigher1 = fromAnalysis.getElliot(this.marketContext.timeFrame, 1);
        Elliot *analysisHigher2 = fromAnalysis.getElliot(this.marketContext.timeFrame, 2);
        if (analysisCurrent == NULL || analysisHigher1 == NULL || analysisHigher2 == NULL
                || analysisHigher2.getLatestWave() == NULL) {
            return "";
        }

        Wave *latestWaveHigher2 = analysisHigher2.getLatestWave();
        string text = latestWaveHigher2.trendLabel;
        text += this.getAlertPointLabel(analysisHigher2, fromIncludeOriginal);
        text += "-";
        text += this.getAlertPointLabel(analysisHigher1, fromIncludeOriginal);
        text += "-";
        text += this.getAlertPointLabel(analysisCurrent, fromIncludeOriginal);

        return text;
    }
    
    
private:
    /** 通常版のH1値幅注意を通知前に確定する場合true。分析間で保持する設定。 */
    bool h1RangeWarningPreparationEnabled;

    /** D1から直上足までの追加点の許容数。EA・Listは無制限。 */
    int higherAddedPointLimit;

    /** 最後に実行した共通シグナル判定の停止位置。 */
    Mtf3In3JudgeStep judgeStep;

    /**
     * シグナル条件を順に評価し、初めて不通過になった位置で終了する。
     * 各条件は一度だけ呼び、評価されなかった条件の状態は更新しない。
     */
    Mtf3In3JudgeStep evaluateJudgeStep() {
        if (!this.isSpread()) {
            return MTF3IN3_JUDGE_SPREAD;
        }

        if (this.isBuy != this.isUptrend) {
            return MTF3IN3_JUDGE_WAVE_DIRECTION;
        }

        if (this.directionCorrection.enabled) {
            if (!this.directionCorrection.matches(this.getSourceElliotAll(), this.elliotAll, this.getCorrectionTimeFrame(), this.isBuy)) {
                return MTF3IN3_JUDGE_ANALYSIS_DIRECTION;
            }
        } else if (!this.isTimeFrameAnalysisDirectionConditionMatched()) {
            return MTF3IN3_JUDGE_ANALYSIS_DIRECTION;
        }

        if (!this.isTimeFrameDirectionAlignmentConditionMatched()) {
            return MTF3IN3_JUDGE_DIRECTION_ALIGNMENT;
        }

        // 現在足は従来どおり判定し、上位足だけを採用分析で数える。初回回数の加算前に止める。
        if (!this.isTimeFrameZigZagConfirmedConditionMatched()
                || !Mtf3In3AddedPointPolicy::allows(this.elliotAll, this.higherAddedPointLimit)) {
            return MTF3IN3_JUDGE_ZIGZAG;
        }

        if (!this.isTimeFrameWaveConditionMatched()) {
            return MTF3IN3_JUDGE_WAVE;
        }

        Mtf3In3JudgeStep gmmaStep = this.evaluateGmmaJudgeStep();
        if (gmmaStep != MTF3IN3_JUDGE_PASSED) {
            return gmmaStep;
        }

        Mtf3In3JudgeStep ema200Step = this.evaluateEma200JudgeStep();
        if (ema200Step != MTF3IN3_JUDGE_PASSED) {
            return ema200Step;
        }

        if (!this.isTimeFrameHigherConfirmationConditionMatched()) {
            return MTF3IN3_JUDGE_HIGHER_CONFIRMATION;
        }

        return MTF3IN3_JUDGE_PASSED;
    }

    /**
     * チャート用に、変更がある場合だけ再カウント前の主波ラベルを併記する。
     *
     * @param fromElliot 表示対象の分析。
     * @param fromIncludeOriginal 再カウント前の主波ラベルを併記する場合true。
     * @return 最新ポイントの主波・副次波と、必要な場合だけ元主波ラベル。
     */
    string getAlertPointLabel(Elliot *fromElliot, const bool fromIncludeOriginal) {
        ZigZagPoint *point = fromElliot.getLatestPoint();
        if (point == NULL) {
            return "";
        }

        string text = point.getElliotLabel();
        if (fromIncludeOriginal && !StringUtil::isEmpty(point.elliotLabel)
                && !StringUtil::isEmpty(point.orgElliotLabel)
                && point.orgElliotLabel != point.elliotLabel) {
            text += "[" + point.orgElliotLabel + "]";
        }

        return text;
    }

    /** M5第3波・C波のフィボナッチエクスパンション許容上限%。 */
    static const double maxM5Elliot3OrCFibonacciExpansionPercent;

    /** 直近のエントリー判定結果コード。 */
    string entryResult;

    /** 直近の現在時間足Elliottラベル。 */
    string currentElliotLabel;

    /** 直近の現在時間足がエントリー対象波動の場合true。 */
    bool isEntryWaveResult;

    /** 直近のClose1とEMA200[1]の距離pips。 */
    double closeEma200DiffPipsResult;

    /** 直近のClose1とEMA200[1]の許容距離pips。 */
    double maxCloseEma200DiffPipsResult;

    /** 直近のClose1とEMA200[1]の距離が許容範囲内の場合true。 */
    bool isEma200DistanceWithinResult;

    /**
     * 市場コンテキストを使用して共通設定とEA固有設定を初期化する。
     *
     * @param fromMarketContext 分析対象の市場コンテキスト。
     * @param fromIsDrawArrow シグナル矢印を描画する場合true。
     * @param fromH1W1ConfirmationMode H1エントリーのW1確認モード。
     * @param fromH1DirectionAlignmentMode H1エントリーの方向一致モード。
     * @param fromH1Ema200ConfirmationMode H1エントリーのEMA200確認モード。
     */
    void initialize(
        MarketContext &fromMarketContext,
        bool fromIsDrawArrow,
        H1W1ConfirmationMode fromH1W1ConfirmationMode,
        H1DirectionAlignmentMode fromH1DirectionAlignmentMode,
        H1Ema200ConfirmationMode fromH1Ema200ConfirmationMode
    ) {
        this.correctedElliotAll = NULL;
        this.correctedTimeFrame = PERIOD_CURRENT;
        this.logger.setLevel(LOG_INFO);

        this.init(fromMarketContext, fromIsDrawArrow);

        this.h1RangeWarningPreparationEnabled = false;
        this.higherAddedPointLimit = -1;
        this.setH1ConfirmationModes(fromH1W1ConfirmationMode, fromH1DirectionAlignmentMode, fromH1Ema200ConfirmationMode);
        this.judgeStep = MTF3IN3_JUDGE_NOT_EVALUATED;
        this.h1DirectionAlignmentResult.reset();
        this.w1ConfirmationResult.reset();
        this.isDarwText = true;
        this.name = "MTF_3in3";
        this.fontSize = 20;
        this.resetEntryValidation();
    }

    /**
     * H1方向一致診断を今回の分析用の未判定状態へ初期化する。
     */
    void resetTimeFrameDirectionAlignmentResult() {
        this.h1DirectionAlignmentResult.reset();

        if (this.marketContext.timeFrame != PERIOD_H1) {
            return;
        }

        if (!isH1DirectionAlignmentModeValid(
                this.h1DirectionAlignmentMode
        )) {
            this.h1DirectionAlignmentResult.mode = "INVALID";
            this.h1DirectionAlignmentResult.state = "INVALID";
            this.h1DirectionAlignmentResult.isPassed = false;

            return;
        }

        this.h1DirectionAlignmentResult.mode =
            getH1DirectionAlignmentModeText(
                this.h1DirectionAlignmentMode
            );
        this.h1DirectionAlignmentResult.state = "NOT_EVALUATED";
        this.h1DirectionAlignmentResult.isPassed = false;
    }

    /**
     * 上位足確認診断を今回の分析用の未判定状態へ初期化する。
     */
    void resetTimeFrameHigherConfirmationResult() {
        this.w1ConfirmationResult.reset();

        if (this.marketContext.timeFrame != PERIOD_H1) {
            return;
        }

        if (!isH1W1ConfirmationModeValid(this.h1W1ConfirmationMode)) {
            this.w1ConfirmationResult.state = "INVALID";
            this.w1ConfirmationResult.isPassed = false;

            return;
        }

        this.w1ConfirmationResult.mode =
            getH1W1ConfirmationModeText(this.h1W1ConfirmationMode);

        if (this.h1W1ConfirmationMode == H1_W1_CONFIRMATION_OFF) {
            this.w1ConfirmationResult.state = "OFF";

            return;
        }

        this.w1ConfirmationResult.state = "NOT_EVALUATED";
        this.w1ConfirmationResult.isPassed = false;
    }

    /**
     * 波動・時間足固有条件・EMA200距離の順に最初の見送り理由を返す。
     * 空文字の場合だけ呼出側で表示波を登録し、登録失敗時の結果コードを保持する。
     */
    string resolveEntryRejectReason(const bool fromTimeFrameAllowed, const string fromTimeFrameReason) {
        if (!this.isEntryWaveResult) {
            return ElliotEntryReason::ELLIOT_LABEL_REJECTED;
        }

        if (!fromTimeFrameAllowed) {
            if (StringUtil::isEmpty(fromTimeFrameReason)) {
                return ElliotEntryReason::TIME_FRAME_ENTRY_REJECTED;
            }

            return fromTimeFrameReason;
        }

        if (this.isTimeFrameEma200DistanceRequired() && !this.isEma200DistanceWithinResult) {
            return ElliotEntryReason::EMA200_DISTANCE_REJECTED;
        }

        return "";
    }

    /**
     * エントリー条件の検証結果を初期化する。
     */
    void resetEntryValidation() {
        this.entryResult = ElliotEntryReason::NOT_EVALUATED;
        this.currentElliotLabel = "";
        this.isEntryWaveResult = false;
        this.closeEma200DiffPipsResult = 0.0;
        this.maxCloseEma200DiffPipsResult = 0.0;
        this.isEma200DistanceWithinResult = false;
    }

    /**
     * M5エントリー対象のH1表示波を使用済みとして登録する。
     *
     * H1の波開始時刻、上位波・下位波の複合ラベルおよび方向で識別し、
     * 同一表示波への2回目以降のエントリーを拒否する。
     *
     * @return M5以外、またはH1表示波を新規登録できた場合true。
     */
    bool tryRegisterH1DisplayWaveEntry() {
        ElliotAll *sourceAnalysis = this.getSourceElliotAll();
        if (!sourceAnalysis.isH1DisplayWaveEntryLimitEnabled) {
            return true;
        }

        if (this.marketContext.timeFrame != PERIOD_M5) {
            return true;
        }

        if (this.analysisSignalCount == NULL) {
            this.entryResult = ElliotEntryReason::H1_DISPLAY_WAVE_TRACKER_UNAVAILABLE;
            this.logger.error(__FUNCTION__, "analysisSignalCount is NULL");

            return false;
        }

        Elliot *sourceH1 = sourceAnalysis.getElliot(PERIOD_H1);
        if (sourceH1 == NULL) {
            this.entryResult = ElliotEntryReason::H1_DISPLAY_WAVE_INVALID;
            this.logger.error(__FUNCTION__, "elliotHigher2 is NULL");

            return false;
        }

        Wave *latestWaveHigher2 = sourceH1.getLatestWave();
        ZigZagPoint *latestPointHigher2 = sourceH1.getLatestPoint();
        ZigZagPoint *waveStartPointHigher2 = sourceH1.getLatestPoint2();

        if (latestWaveHigher2 == NULL
                || latestPointHigher2 == NULL
                || waveStartPointHigher2 == NULL) {
            this.entryResult = ElliotEntryReason::H1_DISPLAY_WAVE_INVALID;
            this.logger.error(__FUNCTION__, "H1 display wave point is NULL");

            return false;
        }

        datetime waveStartTime = waveStartPointHigher2.barTime;
        string waveLabel = latestPointHigher2.getElliotLabel();
        bool isH1Uptrend = latestWaveHigher2.isUptrend;

        if (waveStartTime <= 0 || StringUtil::isEmpty(waveLabel)) {
            this.entryResult = ElliotEntryReason::H1_DISPLAY_WAVE_INVALID;
            this.logger.error(
                __FUNCTION__,
                StringFormat(
                    "H1 display wave key is invalid. start=%s label=%s",
                    TimeToString(waveStartTime, TIME_DATE | TIME_MINUTES),
                    waveLabel
                )
            );

            return false;
        }

        if (this.analysisSignalCount.isEntryWaveUsed(
                waveStartTime,
                waveLabel,
                isH1Uptrend
        )) {
            this.entryResult = ElliotEntryReason::H1_DISPLAY_WAVE_ENTRY_ALREADY_USED;
            this.logger.info(
                __FUNCTION__,
                StringFormat(
                    "H1 display wave entry already used. start=%s label=%s isUptrend=%s",
                    TimeToString(waveStartTime, TIME_DATE | TIME_MINUTES),
                    waveLabel,
                    (string)isH1Uptrend
                )
            );

            return false;
        }

        bool isMarked = this.analysisSignalCount.markEntryWaveUsed(
            waveStartTime,
            waveLabel,
            isH1Uptrend
        );

        if (!isMarked) {
            this.entryResult = ElliotEntryReason::H1_DISPLAY_WAVE_REGISTER_FAILED;
            this.logger.error(
                __FUNCTION__,
                StringFormat(
                    "H1 display wave registration failed. start=%s label=%s isUptrend=%s",
                    TimeToString(waveStartTime, TIME_DATE | TIME_MINUTES),
                    waveLabel,
                    (string)isH1Uptrend
                )
            );

            return false;
        }

        return true;
    }

    /**
     * 指定したElliotの最新ポイントが第1波または第3波か判定する。
     *
     * @param elliot 判定対象。
     * @return 最新ポイントが第1波または第3波の場合true。
     */
    bool isElliot1or3(Elliot *elliot) {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);

        bool isDebugOutputEnabled = this.logger.isDebugOutputEnabled();
        
        if (isDebugOutputEnabled) {
            this.logger.debug(__FUNCTION__, StringFormat("elliot.strPeriod = %s", elliot.marketContext.timeFrameLabel));
        }
        
        bool isElliot1or3 = false;
        
        ZigZagPoint *latestPoint = elliot.getLatestPoint();
        string elliotLabel = latestPoint.elliotLabel;
        
        if (elliotLabel == "1" || elliotLabel == "3") {
            isElliot1or3 = true;
        }
        
        if (isDebugOutputEnabled) {
            this.logger.debug(__FUNCTION__, StringFormat("isElliot1or3 = %s", (string)isElliot1or3));
        }

        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);
        
        return isElliot1or3;
    }

    /**
     * 現在足がM5第3波・C波の場合にフィボナッチエクスパンション上限を確認する。
     *
     * @return M5第3波・C波以外、またはFEが許容上限以下の場合true。
     */
    bool isM5Elliot3OrCFibonacciExpansionWithin() {
        Elliot *entryWaveElliot = this.elliotCurrent;
        if (entryWaveElliot == NULL) {
            return false;
        }

        if (entryWaveElliot.marketContext.timeFrame != PERIOD_M5) {
            return true;
        }

        ZigZagPoint *latestPoint = entryWaveElliot.getLatestPoint();

        if (latestPoint == NULL) {
            return false;
        }

        if (latestPoint.elliotLabel != "3" && latestPoint.elliotLabel != "C") {
            return true;
        }

        double fibonacciExpansionPercent =
            latestPoint.fibonacciExpansionPercent;

        if (!MathIsValidNumber(fibonacciExpansionPercent)
                || fibonacciExpansionPercent == EMPTY_VALUE
                || fibonacciExpansionPercent <= 0.0) {
            this.logger.error(
                __FUNCTION__,
                StringFormat(
                    "invalid M5 Elliott wave %s FE. value=%f",
                    latestPoint.elliotLabel,
                    fibonacciExpansionPercent
                )
            );

            return false;
        }

        fibonacciExpansionPercent = NormalizeDouble(
            fibonacciExpansionPercent,
            1
        );

        if (fibonacciExpansionPercent
                <= ExpertAdvisorMTF_3in3::maxM5Elliot3OrCFibonacciExpansionPercent) {
            return true;
        }

        return false;
    }

    /**
     * 上位足と現在足が3波中の3波に該当するか判定する。
     *
     * @return 3波中の3波に該当する場合true。
     */
    bool isElliot3in3() {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);
        
        bool isElliot3in3 = false;
        
        ZigZagPoint *latestPointHigher1 = this.elliotHigher1.getLatestPoint();
        string elliotLabelHigher1 = latestPointHigher1.elliotLabel;
        string subElliotLabelHigher1 = latestPointHigher1.subElliotLabel;
        
        ZigZagPoint *latestPointCurrent = this.elliotCurrent.getLatestPoint();
        string elliotLabelCurrent = latestPointCurrent.elliotLabel;
        string subElliotLabelCurrent = latestPointCurrent.subElliotLabel;
        
        if (elliotLabelHigher1 == "1"
                //&& subElliotLabelHigher1 == "iii"
                && this.isSubElliotLabel(subElliotLabelHigher1)
        ) {
            if (elliotLabelCurrent == "3") {
                isElliot3in3 = true;
            }
        }
        
        if (elliotLabelHigher1 == "3"
                && this.isSubElliotLabel(subElliotLabelHigher1)) {
            if (elliotLabelCurrent == "3"
                    && this.isSubElliotLabel(subElliotLabelHigher1)) {
                isElliot3in3 = true;
            }
        }
        
        this.logger.debug(__FUNCTION__, StringFormat("isElliot3in3 = %s", (string)isElliot3in3));
        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);
        
        return isElliot3in3;
    }

    /**
     * 下位波動ラベルが判定対象として有効か確認する。
     *
     * @param subElliotLabel 下位波動ラベル。
     * @return 空文字または第iii波の場合true。
     */
    bool isSubElliotLabel(string subElliotLabel) {
        bool isSubElliotLabel = false;
        
        if (StringUtil::isEmpty(subElliotLabel) || subElliotLabel == "iii") {
            isSubElliotLabel = true;
        }
        
        return isSubElliotLabel;
    }

    /**
     * 指定したElliotの最新ポイントが推進波か判定する。
     *
     * @param elliot 判定対象。
     * @return 最新ポイントが第1波、第3波または第5波の場合true。
     */
    bool isElliot(Elliot *elliot) {
        LogUtil::printMethodStart(this.logger, __FUNCTION__);
        
        this.logger.debug(__FUNCTION__, StringFormat("elliot.strPeriod = %s", elliot.marketContext.timeFrameLabel));
        
        bool isElliot = false;
        
        ZigZagPoint *latestPoint = elliot.getLatestPoint();
        string elliotLabel = latestPoint.elliotLabel;
        
        if (elliotLabel == "1" || elliotLabel == "3" || elliotLabel == "5") {
            isElliot = true;
        }
        
        this.logger.debug(__FUNCTION__, StringFormat("isElliot = %s", (string)isElliot));
        LogUtil::printMethodEnd(this.logger, __FUNCTION__, true);
        
        return isElliot;
    }
    
};

const double ExpertAdvisorMTF_3in3::maxM5Elliot3OrCFibonacciExpansionPercent = 161.8;

#endif // MSTNG_EXPERT_ADVISOR_EXPERT_ADVISOR_MTF_3IN3_MQH

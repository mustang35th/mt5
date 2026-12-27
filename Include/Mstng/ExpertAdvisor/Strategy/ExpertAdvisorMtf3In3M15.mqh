//+------------------------------------------------------------------+
//|                                      ExpertAdvisorMtf3In3M15.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_EXPERT_ADVISOR_EXPERT_ADVISOR_MTF3_IN3_M15_MQH
#define MSTNG_EXPERT_ADVISOR_EXPERT_ADVISOR_MTF3_IN3_M15_MQH

#include <Mstng\ExpertAdvisor\Entry\Mtf3In3H1Policy.mqh>
#include <Mstng\ExpertAdvisor\ExpertAdvisorMTF_3in3.mqh>
#include <Mstng\ExpertAdvisor\H1\H1DirectionAlignmentDecision.mqh>
#include <Mstng\ExpertAdvisor\H1\H1Ema200ConfirmationDecision.mqh>
#include <Mstng\ExpertAdvisor\H1\H1EntryWaveDecision.mqh>
#include <Mstng\ExpertAdvisor\H1\H1W1ConfirmationDecision.mqh>

/**
 * M15を現在足としてMTF_3in3エントリーを判定する。
 *
 * H1と同じ上位足条件に、M15の方向・波動・GMMA・EMA200および
 * 最新ZigZagポイントの確定条件を追加する。全条件が成立するまで
 * シグナル回数を消費せず、D1・H4・H1の方向補正はM15まで再分析する。
 * GMMAはM15だけを判定し、H1のGMMAは条件に使用しない。
 * 設定時はH4・H1の再カウント前の進行波FE上限も回数加算前に判定する。
 * 通常版M15はMN1方向とW1 EMA200をANDとし、H4の波番号とFEを制限しない。
 * 通貨別EMA200距離制限が有効な場合、JPY建て50pips・その他25pipsを回数加算前に要求する。
 * 長中期のみの通貨強弱条件が有効な場合、売買方向の一致と順位差2以上または方向に合う1位・8位を要求する。
 */
class ExpertAdvisorMtf3In3M15 : public ExpertAdvisorMTF_3in3 {
public:
    /**
     * 市場コンテキストと描画設定を指定して初期化する。
     *
     * @param fromMarketContext 分析対象の市場コンテキスト。
     * @param fromIsDrawArrow シグナル矢印を描画する場合true。
     * @param fromDirectionCorrectionEnabled D1・H4・H1の方向補正を使用する場合true。
     * @param fromH4MaxFibonacciExpansionPercent H4のFE上限。0は判定無効。
     * @param fromH1MaxFibonacciExpansionPercent H1のFE上限。0は判定無効。
     * @param fromRequireMn1AndW1Ema200 MN1方向とW1 EMA200の両方を必須にする場合true。
     * @param fromH4WaveRestrictionEnabled H4の波番号と第5波構造を制限する場合true。
     * @param fromCurrencyEma200DistanceEnabled 通貨別EMA200距離上限を使用する場合true。
     * @param fromLongMediumCurrencyStrengthEnabled 通貨強弱を長中期のみ・順位差2以上または方向に合う1位・8位で判定する場合true。
     */
    ExpertAdvisorMtf3In3M15(
        MarketContext &fromMarketContext,
        bool fromIsDrawArrow = true,
        bool fromDirectionCorrectionEnabled = false,
        double fromH4MaxFibonacciExpansionPercent = 0.0,
        double fromH1MaxFibonacciExpansionPercent = 0.0,
        bool fromRequireMn1AndW1Ema200 = false,
        bool fromH4WaveRestrictionEnabled = true,
        bool fromCurrencyEma200DistanceEnabled = false,
        bool fromLongMediumCurrencyStrengthEnabled = false
    ) : ExpertAdvisorMTF_3in3(
        fromMarketContext,
        fromIsDrawArrow,
        Mtf3In3H1Policy::getW1ConfirmationMode(fromRequireMn1AndW1Ema200),
        Mtf3In3H1Policy::getDirectionAlignmentMode(fromRequireMn1AndW1Ema200),
        Mtf3In3H1Policy::getEma200ConfirmationMode()
    ) {
        this.isCurrencyEma200DistanceEnabled = fromCurrencyEma200DistanceEnabled;
        this.isLongMediumCurrencyStrengthEnabled = fromLongMediumCurrencyStrengthEnabled;
        this.isDirectionCorrectionEnabled = fromDirectionCorrectionEnabled;
        this.isH4WaveRestrictionEnabled = fromH4WaveRestrictionEnabled;
        this.h4MaxFibonacciExpansionPercent = fromH4MaxFibonacciExpansionPercent;
        this.h1MaxFibonacciExpansionPercent = fromH1MaxFibonacciExpansionPercent;
        this.correctedElliotAll = NULL;
        this.correctedTimeFrame = PERIOD_CURRENT;
    }

    /**
     * 所有する補正分析を解放する。
     */
    ~ExpertAdvisorMtf3In3M15() {
        this.releaseCorrectedElliotAll();
    }

    /**
     * 判定に採用した方向補正の時間足を取得する。
     *
     * @return 補正時はD1、H4またはH1、補正なしはPERIOD_CURRENT。
     */
    virtual ENUM_TIMEFRAMES getCorrectionTimeFrame() override {
        if (this.correctedElliotAll != NULL && this.elliotAll == this.correctedElliotAll) {
            return this.correctedTimeFrame;
        }

        return PERIOD_CURRENT;
    }

protected:
    /**
     * 通常版M15の専用条件では長中期だけに売買方向の一致を要求する。
     * 中短期の順位は共通処理で有効性を確認するが、方向は制限しない。
     *
     * @param fromExecutionInfo 取得状態・対象時刻・順位を確認済みの通貨強弱。
     * @return 対象期間の方向が売買方向と一致する場合true。
     */
    virtual bool isCurrencyStrengthDirectionConditionMatched(
        const CurrencyStrengthExecutionInfo &fromExecutionInfo
    ) override {
        if (!this.isLongMediumCurrencyStrengthEnabled) {
            return AbstractExpertAdvisor::isCurrencyStrengthDirectionConditionMatched(fromExecutionInfo);
        }

        int longMediumDifference = fromExecutionInfo.getLongMediumRankDifference();
        if (this.isBuy) {
            return longMediumDifference > 0;
        }

        return longMediumDifference < 0;
    }

    /**
     * 通常版M15の専用条件では長中期の最低順位差を2にする。
     * 方向に合う1位・8位は長中期の順位条件で別途許可する。
     *
     * @return 専用条件が有効なら2、無効なら従来の基準。
     */
    virtual int getCurrencyStrengthMinimumRankDifference() override {
        if (this.isLongMediumCurrencyStrengthEnabled) {
            return 2;
        }

        return AbstractExpertAdvisor::getCurrencyStrengthMinimumRankDifference();
    }

    /**
     * 通常版M15の長中期は、順位差または方向に合う1位・8位で通過させる。
     * BUYは基軸1位または決済8位、SELLは基軸8位または決済1位を許可する。
     * 長中期の方向一致と全順位の有効性は共通の呼び出し元で必須とする。
     *
     * @param fromExecutionInfo 取得状態・時刻・順位方向を確認済みの通貨強弱。
     * @param fromMinimumDifference 有効範囲を確認済みの最低順位差。
     * @return 長中期の順位差または端順位条件を満たす場合true。
     */
    virtual bool isLongMediumCurrencyStrengthConditionMatched(
        const CurrencyStrengthExecutionInfo &fromExecutionInfo,
        const int fromMinimumDifference
    ) override {
        if (!this.isLongMediumCurrencyStrengthEnabled) {
            return AbstractExpertAdvisor::isLongMediumCurrencyStrengthConditionMatched(
                fromExecutionInfo, fromMinimumDifference);
        }

        if (AbstractExpertAdvisor::isLongMediumCurrencyStrengthConditionMatched(
                fromExecutionInfo, fromMinimumDifference)) {
            return true;
        }

        if (this.isBuy) {
            return fromExecutionInfo.pairRankInfo.baseLongMediumTermAverageRank == 1
                || fromExecutionInfo.pairRankInfo.quoteLongMediumTermAverageRank == 8;
        }

        return fromExecutionInfo.pairRankInfo.baseLongMediumTermAverageRank == 8
            || fromExecutionInfo.pairRankInfo.quoteLongMediumTermAverageRank == 1;
    }

    /**
     * 通常版M15の専用条件では中短期の順位差を制限しない。
     * 取得状態・時刻・全順位の有効性は共通処理で確認する。
     *
     * @param fromExecutionInfo 取得状態・対象時刻・順位を確認済みの通貨強弱。
     * @param fromMinimumDifference 戦略ごとの最低順位差。
     * @return 専用条件が有効ならtrue、無効なら従来の中短期判定。
     */
    virtual bool isMediumShortCurrencyStrengthConditionMatched(
        const CurrencyStrengthExecutionInfo &fromExecutionInfo,
        const int fromMinimumDifference
    ) override {
        if (this.isLongMediumCurrencyStrengthEnabled) {
            return true;
        }

        return AbstractExpertAdvisor::isMediumShortCurrencyStrengthConditionMatched(
            fromExecutionInfo, fromMinimumDifference);
    }

    /**
     * 前回の補正結果を消去し、分析オブジェクトを保持したまま今回の診断を初期化する。
     */
    virtual void resetStrategySpecificAnalysisOutcome() override {
        ExpertAdvisorMTF_3in3::resetStrategySpecificAnalysisOutcome();
        if (this.correctedElliotAll != NULL) {
            this.correctedElliotAll.resetForAnalysis();
        }

        this.correctedTimeFrame = PERIOD_CURRENT;
    }

    /**
     * 元M15方向を基準にD1・H4・H1のうち通常版は最大2足、従来版は最大1足を補正し、M15まで再分析する。
     *
     * @param fromOriginal 元のM15分析。所有権は呼び出し元が保持する。
     * @return 全条件で参照する分析。分析不正または補正上限超過はNULL。
     */
    virtual ElliotAll *selectJudgmentElliotAll(ElliotAll *fromOriginal) override {
        if (this.directionCorrection.enabled) {
            return this.directionCorrection.select(fromOriginal, this.marketContext, this.isDirectionCorrectionEnabled,
                this.correctedElliotAll, this.correctedTimeFrame);
        }

        if (this.marketContext.timeFrame != PERIOD_M15
                || fromOriginal == NULL || !fromOriginal.isAnalysisSucceeded
                || fromOriginal.marketContext.timeFrame != PERIOD_M15
                || fromOriginal.marketContext.symbolName != this.marketContext.symbolName) {
            return NULL;
        }

        Elliot *originalD1 = fromOriginal.getElliot(PERIOD_D1);
        Elliot *originalH4 = fromOriginal.getElliot(PERIOD_H4);
        Elliot *originalH1 = fromOriginal.getElliot(PERIOD_H1);
        Elliot *originalM15 = fromOriginal.getElliot(PERIOD_M15);
        Mtf3In3HigherTimeFrameDecision decision;
        if (!decision.isDirectionStateValid(originalD1, PERIOD_D1)
                || !decision.isDirectionStateValid(originalH4, PERIOD_H4)
                || !decision.isDirectionStateValid(originalH1, PERIOD_H1)
                || !decision.isDirectionStateValid(originalM15, PERIOD_M15)
                || fromOriginal.elliotCurrent != originalM15) {
            return NULL;
        }

        if (!this.isDirectionCorrectionEnabled) {
            return fromOriginal;
        }

        int mismatchCount = 0;
        ENUM_TIMEFRAMES correctionTimeFrame = PERIOD_CURRENT;
        if (originalD1.isBuy != originalM15.isBuy) {
            mismatchCount++;
            correctionTimeFrame = PERIOD_D1;
        }
        if (originalH4.isBuy != originalM15.isBuy) {
            mismatchCount++;
            correctionTimeFrame = PERIOD_H4;
        }
        if (originalH1.isBuy != originalM15.isBuy) {
            mismatchCount++;
            correctionTimeFrame = PERIOD_H1;
        }

        if (mismatchCount == 0) {
            return fromOriginal;
        }

        if (mismatchCount > 1) {
            return NULL;
        }

        if (this.correctedElliotAll == NULL) {
            this.correctedElliotAll = new ElliotAll(this.marketContext);
        }

        if (this.correctedElliotAll == NULL
                || !this.correctedElliotAll.analyzeWithDirectionCorrection(
                    fromOriginal, correctionTimeFrame, originalM15.isBuy)) {
            this.logger.error(__FUNCTION__, "M15 corrected analysis failed");
            this.releaseCorrectedElliotAll();
            return NULL;
        }

        this.correctedTimeFrame = correctionTimeFrame;

        return this.correctedElliotAll;
    }

    /**
     * H1と同じスプレッド上限を判定する。
     *
     * @return スプレッドが5.0 pips以下の場合true。
     */
    virtual bool isSpread() override {
        return this.elliotAll.todayRate.spread <= 5.0;
    }

    /**
     * H1の共通方向条件とM15の同方向を判定する。
     *
     * @return 全方向条件が成立する場合true。
     */
    virtual bool isTimeFrameDirectionAlignmentConditionMatched() override {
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
     * 回数加算前にH4・H1・M15の波動条件と、H4・H1のFE上限を判定する。
     * H4の波動制限が無効の場合、H4の分析取得だけを確認する。
     *
     * @return M15用の波動条件を満たす場合true。
     */
    virtual bool isTimeFrameWaveConditionMatched() override {
        if (this.marketContext.timeFrame != PERIOD_M15) {
            return false;
        }

        return this.isH4WaveConditionMatched()
            && this.isEntryWave(this.elliotHigher1)
            && this.isEntryWave(this.elliotCurrent)
            && this.isHigherFibonacciExpansionWithin(
                this.elliotHigher2, PERIOD_H4, this.h4MaxFibonacciExpansionPercent)
            && this.isHigherFibonacciExpansionWithin(
                this.elliotHigher1, PERIOD_H1, this.h1MaxFibonacciExpansionPercent);
    }

    /**
     * H1と同じ第5波の構造条件を各時間足へ適用する。
     *
     * @param fromElliot H4、H1またはM15の分析。
     * @return 第1波、第3波または第3波に副次波がない有効な第5波の場合true。
     */
    virtual bool isEntryWave(Elliot *fromElliot) override {
        if (fromElliot == NULL) {
            return false;
        }

        ENUM_TIMEFRAMES timeFrame = fromElliot.marketContext.timeFrame;
        if (timeFrame != PERIOD_H4 && timeFrame != PERIOD_H1 && timeFrame != PERIOD_M15) {
            return false;
        }

        H1EntryWaveDecision decision;
        H1EntryWaveResult result;

        return decision.evaluate(fromElliot, timeFrame, result);
    }

    /**
     * H1共通EMA200条件にM15 EMA200の同方向一致と、有効時の通貨別距離上限を追加する。
     *
     * @return EMA200方向条件と、有効時の距離条件が成立する場合true。
     */
    virtual bool isTimeFrameEma200ConditionMatched() override {
        H1Ema200ConfirmationDecision h1Decision;
        Mtf3In3HigherTimeFrameDecision decision;

        return h1Decision.evaluate(
            this.h1Ema200ConfirmationMode, this.isBuy,
            this.elliotH1, this.elliotH4, this.elliotD1
        ) && decision.isEma200DirectionMatched(this.elliotCurrent, PERIOD_M15, this.isBuy)
            && (!this.isCurrencyEma200DistanceEnabled || this.isM15Ema200DistanceWithin());
    }

    /**
     * H1のWave方向を再確認し、設定に従ってW1の方向・EMA200を判定する。
     *
     * @return H1条件を維持してM15のエントリー判定を続行できる場合true。
     */
    virtual bool isTimeFrameHigherConfirmationConditionMatched() override {
        if (this.elliotH1 == NULL || this.elliotH1.getLatestWave() == NULL
                || this.elliotH1.isUptrend() != this.isBuy) {
            return false;
        }

        H1W1ConfirmationDecision decision;

        return decision.evaluate(
            this.h1W1ConfirmationMode, this.isBuy,
            this.elliotAll.getElliot(PERIOD_W1), this.w1ConfirmationResult
        );
    }

    /**
     * 通貨別EMA200距離制限の有効状態を取得する。
     *
     * @return 通貨別距離上限を使用する場合true。
     */
    virtual bool isTimeFrameEma200DistanceRequired() override {
        return this.isCurrencyEma200DistanceEnabled;
    }

    /**
     * メール注意表示と同じ通貨別上限を判定・保存に使用する。
     *
     * @return JPY建て50pips、その他25pips。通貨取得失敗時はEMPTY_VALUE。
     */
    virtual double getTimeFrameMaxCloseEma200DiffPips() override {
        if (!this.isCurrencyEma200DistanceEnabled) {
            return ExpertAdvisorMTF_3in3::getTimeFrameMaxCloseEma200DiffPips();
        }

        string quoteCurrency = SymbolInfoString(this.marketContext.symbolName, SYMBOL_CURRENCY_PROFIT);
        if (quoteCurrency == "") {
            return EMPTY_VALUE;
        }

        if (quoteCurrency == "JPY") {
            return 50.0;
        }

        return 25.0;
    }

    /**
     * 通常版ZigZagElliotのM15エントリー成立時にメールを送信する。
     *
     * @return 通常版ZigZagElliotかつGMO対象の場合true。
     */
    virtual bool shouldSendMail() override {
        return MQLInfoString(MQL_PROGRAM_NAME) == "ZigZagElliot"
            && Mail::isGmoTarget(this.marketContext.symbolName);
    }

    /**
     * H4、H1およびM15の波動情報からアラート表示文字列を生成する。
     *
     * @return アラート表示文字列。
     */
    virtual string buildAlertText() override {
        return this.getThreeTimeFrameAlertText();
    }

    /**
     * 採用分析のH4・H1・M15波動と補正時間足をチャートへ表示する。
     *
     * @return 判定に採用した分析のアラート文言。
     */
    virtual string getChartAlertText() override {
        string chartAlertText = this.getThreeTimeFrameAlertText(this.elliotAll, true);
        ENUM_TIMEFRAMES correctionTimeFrame = this.getCorrectionTimeFrame();
        if (chartAlertText != "" && correctionTimeFrame != PERIOD_CURRENT) {
            if (this.elliotAll.secondCorrectionTimeFrame != PERIOD_CURRENT) {
                chartAlertText += AlertCorrectionTimeFrame::pairSuffix(this.correctedTimeFrame, this.elliotAll.secondCorrectionTimeFrame);
            } else {
                chartAlertText += " [" + TimeUtil::convertTimeFrameToString(correctionTimeFrame) + "C]";
            }
        }

        return chartAlertText;
    }

    /**
     * 補正採用時は画面と同じ件名、および補正前後の6時間足分析をメールへ渡す。
     */
    virtual void sendAlertMail() override {
        ElliotAll *sourceAnalysis = this.getSourceElliotAll();
        ENUM_TIMEFRAMES correctionTimeFrame = this.getCorrectionTimeFrame();
        if (correctionTimeFrame != PERIOD_CURRENT) {
            Mail::sendMail(sourceAnalysis, this.isSendMail, this.elliotAll,
                correctionTimeFrame, this.getChartAlertText());
            return;
        }

        Mail::sendMail(sourceAnalysis, this.isSendMail);
    }

private:
    /** 通貨強弱を長中期のみ・順位差2以上または方向に合う1位・8位で判定する場合true。 */
    bool isLongMediumCurrencyStrengthEnabled;

    /** 通貨別EMA200距離上限を回数加算前に判定する場合true。 */
    bool isCurrencyEma200DistanceEnabled;

    /** H4の波番号と第5波構造を制限する場合true。 */
    bool isH4WaveRestrictionEnabled;

    /** H4のFE上限。0は判定無効。 */
    double h4MaxFibonacciExpansionPercent;

    /** H1のFE上限。0は判定無効。 */
    double h1MaxFibonacciExpansionPercent;

    /** D1・H4・H1の方向補正を使用する場合true。 */
    bool isDirectionCorrectionEnabled;

    /** 全条件の判定に採用する補正分析。本クラスが所有する。 */
    ElliotAll *correctedElliotAll;

    /** 補正した時間足。補正なしはPERIOD_CURRENT。 */
    ENUM_TIMEFRAMES correctedTimeFrame;

    /**
     * M15確定足終値・EMA200の取得を確認し、丸め前の絶対距離を判定する。
     *
     * @return 有効な価格・距離が取得でき、通貨別上限以内の場合true。
     */
    bool isM15Ema200DistanceWithin() {
        if (this.elliotCurrent == NULL) {
            return false;
        }

        double close1 = this.elliotCurrent.oscillator.ema200.close1;
        double ema200Shift1 = this.elliotCurrent.oscillator.ema200.ema200Shift1;
        if (!MathIsValidNumber(close1) || close1 == EMPTY_VALUE || close1 <= 0.0
                || !MathIsValidNumber(ema200Shift1) || ema200Shift1 == EMPTY_VALUE
                || ema200Shift1 <= 0.0) {
            return false;
        }

        return this.isTimeFrameEma200DistanceWithin();
    }

    /**
     * H4の波動制限を適用し、制限なしの場合も分析取得を確認する。
     *
     * @return H4の波動条件、または制限なし時の分析取得条件を満たす場合true。
     */
    bool isH4WaveConditionMatched() {
        if (this.isH4WaveRestrictionEnabled) {
            return this.isEntryWave(this.elliotHigher2);
        }

        if (this.elliotHigher2 == NULL
                || this.elliotHigher2.marketContext.timeFrame != PERIOD_H4
                || this.elliotHigher2.getLatestWave() == NULL) {
            return false;
        }

        ZigZagPoint *latestPoint = this.elliotHigher2.getLatestPoint();
        if (latestPoint == NULL) {
            return false;
        }

        return !StringUtil::isEmpty(latestPoint.elliotLabel);
    }

    /**
     * 採用分析の元波番号とFEを使用し、上位足の伸び過ぎを判定する。
     *
     * 元1波は対象外とし、元3波以降の奇数波は有効な正のFEを要求する。
     * 表示に合わせ、FEと上限を小数1桁へ丸めて比較する。
     *
     * @param fromElliot 判定に採用した上位足分析。
     * @param fromTimeFrame 判定対象として期待する時間足。
     * @param fromMaxPercent FE上限。0は判定無効。
     * @return 無効、元1波、または有効なFEが上限以下の場合true。
     */
    bool isHigherFibonacciExpansionWithin(
        Elliot *fromElliot,
        const ENUM_TIMEFRAMES fromTimeFrame,
        const double fromMaxPercent
    ) {
        if (fromMaxPercent == 0.0) {
            return true;
        }

        string timeFrameLabel = TimeUtil::convertTimeFrameToString(fromTimeFrame);
        if (!MathIsValidNumber(fromMaxPercent) || fromMaxPercent == EMPTY_VALUE
                || fromMaxPercent < 0.0 || NormalizeDouble(fromMaxPercent, 1) <= 0.0) {
            this.logger.error(__FUNCTION__, "invalid M15 " + timeFrameLabel + " FE limit");
            return false;
        }

        if (fromElliot == NULL || fromElliot.marketContext.timeFrame != fromTimeFrame
                || fromElliot.getLatestPoint() == NULL) {
            this.logger.error(__FUNCTION__, "M15 " + timeFrameLabel + " FE point unavailable");
            return false;
        }

        ZigZagPoint *latestPoint = fromElliot.getLatestPoint();
        int originalIndex = latestPoint.orgElliotIndex;
        if (originalIndex == 1) {
            return true;
        }

        if (originalIndex < 3 || originalIndex % 2 == 0) {
            this.logger.error(__FUNCTION__, StringFormat(
                "M15 %s FE original wave invalid: %d", timeFrameLabel, originalIndex));
            return false;
        }

        double expansionPercent = latestPoint.fibonacciExpansionPercent;
        if (!MathIsValidNumber(expansionPercent) || expansionPercent == EMPTY_VALUE
                || expansionPercent <= 0.0) {
            this.logger.error(__FUNCTION__, StringFormat(
                "M15 %s FE invalid: %f (original wave %d)",
                timeFrameLabel, expansionPercent, originalIndex));
            return false;
        }

        expansionPercent = NormalizeDouble(expansionPercent, 1);
        double maxPercent = NormalizeDouble(fromMaxPercent, 1);
        if (expansionPercent > maxPercent) {
            this.logger.info(__FUNCTION__, StringFormat(
                "M15 %s FE %.1f > %.1f (original wave %d)",
                timeFrameLabel, expansionPercent, maxPercent, originalIndex));
            return false;
        }

        return true;
    }

    /**
     * 所有する補正分析を解放し、次回への持ち越しを防止する。
     */
    void releaseCorrectedElliotAll() {
        if (this.correctedElliotAll != NULL) {
            delete this.correctedElliotAll;
            this.correctedElliotAll = NULL;
        }
        this.correctedTimeFrame = PERIOD_CURRENT;
    }
};

#endif // MSTNG_EXPERT_ADVISOR_EXPERT_ADVISOR_MTF3_IN3_M15_MQH

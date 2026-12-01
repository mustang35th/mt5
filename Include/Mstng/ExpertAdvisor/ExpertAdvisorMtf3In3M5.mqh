//+------------------------------------------------------------------+
//|                                       ExpertAdvisorMtf3In3M5.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+
#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_EXPERT_ADVISOR_EXPERT_ADVISOR_MTF3_IN3_M5_MQH
#define MSTNG_EXPERT_ADVISOR_EXPERT_ADVISOR_MTF3_IN3_M5_MQH

#include <Mstng\ExpertAdvisor\ExpertAdvisorMTF_3in3.mqh>
#include <Mstng\ExpertAdvisor\Mtf3In3HigherTimeFrameDecision.mqh>

/**
 * M5を現在足としてMTF_3in3エントリーを判定する。
 *
 * 通常版はM15・M5の主波1・3・5、従来ポリシーはM5の1・3・A・C波を対象とし、M5固有の
 * FE上限、H1表示波の重複制限および成立時のメール送信を管理する。
 * 通常版M5ではD1・H4・H1・M15のうち、M5と逆方向の1足を補正する。
 * 補正後のD1からM5の方向一致と、実測のH1のEMA200一致を使用する。
 * 通貨強弱は有効な同時刻の長中期・中短期が売買方向に一致することだけを要求する。
 * その他の呼び出し元では従来の上位足条件と片足方向補正を維持する。
 */
class ExpertAdvisorMtf3In3M5 : public ExpertAdvisorMTF_3in3 {
public:
    /**
     * 市場コンテキストと描画設定を指定して初期化する。
     *
     * @param fromMarketContext 分析対象の市場コンテキスト。
     * @param fromIsDrawArrow シグナル矢印を描画する場合true。
     * @param fromRequireMn1AndW1Ema200 MN1方向とW1 EMA200の両方を必須にする場合true。
     * @param fromD1ToM5EntryPolicyEnabled D1/H4/H1/M15片足補正とH1のEMA200一致を使用する場合true。
     * @param fromCurrencyStrengthMinimumRankDifference 比較用M5の順位差基準。通常版の方向一致判定では使用しない。
     */
    ExpertAdvisorMtf3In3M5(
        MarketContext &fromMarketContext,
        bool fromIsDrawArrow = true,
        bool fromRequireMn1AndW1Ema200 = false,
        bool fromD1ToM5EntryPolicyEnabled = false,
        int fromCurrencyStrengthMinimumRankDifference = 4
    ) : ExpertAdvisorMTF_3in3(fromMarketContext, fromIsDrawArrow) {
        this.isMn1AndW1Ema200Required = fromRequireMn1AndW1Ema200;
        this.isD1ToM5EntryPolicyEnabled = fromD1ToM5EntryPolicyEnabled;
        this.currencyStrengthMinimumRankDifference = fromCurrencyStrengthMinimumRankDifference;
        this.correctedElliotAll = NULL;
        this.correctedTimeFrame = PERIOD_CURRENT;
        this.judgmentAnalysisRejectReason = "";
    }

    /**
     * 所有する補正分析を解放する。
     */
    ~ExpertAdvisorMtf3In3M5() {
        this.releaseCorrectedElliotAll();
    }

    /**
     * 直近の判定に採用した補正時間足を取得する。
     *
     * @return 補正分析の採用時はD1・H4・H1・M15。それ以外はPERIOD_CURRENT。
     */
    virtual ENUM_TIMEFRAMES getCorrectionTimeFrame() override {
        if (this.correctedElliotAll != NULL
                && this.elliotAll == this.correctedElliotAll) {
            return this.correctedTimeFrame;
        }

        return PERIOD_CURRENT;
    }

    /**
     * 直近の判定用分析の選択で確定した拒否理由を取得する。
     *
     * @return 方向不一致、補正対象外、分析失敗の理由。選択成功時は空文字列。
     */
    virtual string getJudgmentAnalysisRejectReason() override {
        return this.judgmentAnalysisRejectReason;
    }

protected:
    /**
     * 通常版M5ではD1を補正対象と補正後の方向一致判定に含める。比較専用クラスだけが除外する。
     *
     * @return 通常版ではtrue。
     */
    virtual bool isD1DirectionRequired() {
        return true;
    }

    /**
     * 通常版M5のEMA200確認をH1に限定する。比較専用クラスは従来の3足確認を維持する。
     */
    virtual bool isH1OnlyEma200Required() {
        return true;
    }

    /**
     * 通常版M5は長中期・中短期の方向一致だけを要求する。
     * 比較専用クラスは従来の順位差・端順位・増減方向条件を維持する。
     */
    virtual bool isCurrencyStrengthDirectionOnly() override {
        return this.isD1ToM5EntryPolicyEnabled;
    }

    /**
     * 比較用M5の順位差基準を取得する。通常版・従来ポリシーは方向一致のみとする。
     *
     * @return 長中期・中短期の各OR判定に使用する最低順位差。
     */
    virtual int getCurrencyStrengthMinimumRankDifference() override {
        if (this.isD1ToM5EntryPolicyEnabled && !this.isCurrencyStrengthDirectionOnly()) {
            return this.currencyStrengthMinimumRankDifference;
        }

        return 1;
    }

    /**
     * 比較用M5の長中期は、順位差または方向に合う1位・8位で通過させる。
     *
     * BUYは基軸1位または決済8位、SELLは基軸8位または決済1位を許可する。
     * 中短期の順位条件と両期間の方向一致は共通の呼び出し元で必須とする。
     *
     * @param fromExecutionInfo 取得状態・時刻・順位方向を確認済みの通貨強弱。
     * @param fromMinimumDifference 有効範囲を確認済みの最低順位差。
     * @return 長中期の順位差または端順位条件を満たす場合true。
     */
    virtual bool isLongMediumCurrencyStrengthConditionMatched(
        const CurrencyStrengthExecutionInfo &fromExecutionInfo,
        const int fromMinimumDifference
    ) override {
        if (AbstractExpertAdvisor::isLongMediumCurrencyStrengthConditionMatched(
                fromExecutionInfo, fromMinimumDifference)) {
            return true;
        }

        if (!this.isD1ToM5EntryPolicyEnabled) {
            return false;
        }

        if (this.isBuy) {
            return fromExecutionInfo.pairRankInfo.baseLongMediumTermAverageRank == 1
                || fromExecutionInfo.pairRankInfo.quoteLongMediumTermAverageRank == 8;
        }

        return fromExecutionInfo.pairRankInfo.baseLongMediumTermAverageRank == 8
            || fromExecutionInfo.pairRankInfo.quoteLongMediumTermAverageRank == 1;
    }

    /**
     * 比較用M5の中短期は、順位差または方向に合う1位・8位で通過させる。
     *
     * BUYは基軸1位または決済8位、SELLは基軸8位または決済1位を許可する。
     * 長中期の順位条件と両期間の方向一致は共通の呼び出し元で必須とする。
     *
     * @param fromExecutionInfo 取得状態・時刻・順位方向を確認済みの通貨強弱。
     * @param fromMinimumDifference 有効範囲を確認済みの最低順位差。
     * @return 中短期の順位差または端順位条件を満たす場合true。
     */
    virtual bool isMediumShortCurrencyStrengthConditionMatched(
        const CurrencyStrengthExecutionInfo &fromExecutionInfo,
        const int fromMinimumDifference
    ) override {
        if (AbstractExpertAdvisor::isMediumShortCurrencyStrengthConditionMatched(
                fromExecutionInfo, fromMinimumDifference)) {
            return true;
        }

        if (!this.isD1ToM5EntryPolicyEnabled) {
            return false;
        }

        if (this.isBuy) {
            return fromExecutionInfo.pairRankInfo.baseMediumShortTermAverageRank == 1
                || fromExecutionInfo.pairRankInfo.quoteMediumShortTermAverageRank == 8;
        }

        return fromExecutionInfo.pairRankInfo.baseMediumShortTermAverageRank == 8
            || fromExecutionInfo.pairRankInfo.quoteMediumShortTermAverageRank == 1;
    }

    /**
     * M5エントリーのスプレッドが全通貨共通の許容範囲内か判定する。
     *
     * @return スプレッドが5.0 pips以下の場合true。
     */
    virtual bool isSpread() override {
        return this.elliotAll.todayRate.spread <= 5.0;
    }

    /**
     * 前回の補正結果を消去し、分析オブジェクトを保持したまま今回の判定を初期化する。
     */
    virtual void resetStrategySpecificAnalysisOutcome() override {
        ExpertAdvisorMTF_3in3::resetStrategySpecificAnalysisOutcome();
        if (this.correctedElliotAll != NULL) {
            this.correctedElliotAll.resetForAnalysis();
        }

        this.correctedTimeFrame = PERIOD_CURRENT;
        this.judgmentAnalysisRejectReason = "";
    }

    /**
     * 元方向から、今回の全エントリー条件へ使用する分析を選択する。
     *
     * 通常版はD1・H4・H1・M15の逆方向1足だけを補正する。
     * 従来ポリシーの補正対象はH4・H1とする。全足一致なら元分析を採用し、
     * 逆方向が2足以上、入力不正または補正失敗の場合は判定対象外とする。
     *
     * @param fromOriginal 補正前の分析結果。所有権は呼び出し元が保持する。
     * @return 採用する分析への非所有参照。判定対象外の場合はNULL。
     */
    virtual ElliotAll *selectJudgmentElliotAll(ElliotAll *fromOriginal) override {
        this.judgmentAnalysisRejectReason = "M5_JUDGMENT_INPUT_INVALID";
        if (this.marketContext.timeFrame != PERIOD_M5
                || fromOriginal == NULL || !fromOriginal.isAnalysisSucceeded
                || fromOriginal.marketContext.timeFrame != PERIOD_M5
                || fromOriginal.marketContext.symbolName != this.marketContext.symbolName) {
            return NULL;
        }

        Elliot *originalCurrent = fromOriginal.getElliot(PERIOD_M5);
        ENUM_TIMEFRAMES correctionTimeFrame = PERIOD_CURRENT;

        if (this.isD1ToM5EntryPolicyEnabled) {
            if (!this.resolveD1ToM5CorrectionTimeFrame(fromOriginal, correctionTimeFrame)) {
                return NULL;
            }

            if (correctionTimeFrame == PERIOD_CURRENT) {
                this.judgmentAnalysisRejectReason = "";

                return fromOriginal;
            }
        } else {
            Elliot *originalH4 = fromOriginal.getElliot(PERIOD_H4);
            Elliot *originalH1 = fromOriginal.getElliot(PERIOD_H1);
            Mtf3In3HigherTimeFrameDecision decision;
            if (!decision.isDirectionStateValid(originalH4, PERIOD_H4)
                    || !decision.isDirectionStateValid(originalH1, PERIOD_H1)
                    || !decision.isDirectionStateValid(originalCurrent, PERIOD_M5)) {
                return NULL;
            }

            bool isH4Matched = originalH4.isBuy == originalCurrent.isBuy;
            bool isH1Matched = originalH1.isBuy == originalCurrent.isBuy;
            if (isH4Matched && isH1Matched) {
                this.judgmentAnalysisRejectReason = "";

                return fromOriginal;
            }

            if (!isH4Matched && !isH1Matched) {
                this.judgmentAnalysisRejectReason = "M5_CORRECTION_NOT_APPLICABLE";

                return NULL;
            }

            correctionTimeFrame = PERIOD_H1;
            if (!isH4Matched) {
                correctionTimeFrame = PERIOD_H4;
            }
        }

        if (this.correctedElliotAll == NULL) {
            this.correctedElliotAll = new ElliotAll(this.marketContext);
        }

        if (this.correctedElliotAll == NULL
                || !this.correctedElliotAll.analyzeWithDirectionCorrection(
                    fromOriginal, correctionTimeFrame, originalCurrent.isBuy)) {
            this.logger.error(__FUNCTION__, "M5 corrected analysis failed");
            this.releaseCorrectedElliotAll();
            this.judgmentAnalysisRejectReason = "M5_CORRECTION_ANALYSIS_FAILED";

            return NULL;
        }

        this.correctedTimeFrame = correctionTimeFrame;
        this.judgmentAnalysisRejectReason = "";

        return this.correctedElliotAll;
    }

    /**
     * M5ではEMA200距離を診断用に保持し、エントリー制限を一旦無効にする。
     *
     * @return 常にfalse。
     */
    virtual bool isTimeFrameEma200DistanceRequired() override {
        return false;
    }

    /**
     * ポリシーに応じた対象足のEMA200がM5分析方向と一致するか判定する。
     * 通常版はH1だけ、D1緩和比較版はH1・M15・M5、従来ポリシーはD1・H4も確認する。
     *
     * @return 対象足すべてが有効かつ同方向の場合true。NONEは許可しない。
     */
    virtual bool isTimeFrameEma200ConditionMatched() override {
        if (this.marketContext.timeFrame != PERIOD_M5 || this.elliotAll == NULL) {
            return false;
        }

        Mtf3In3HigherTimeFrameDecision decision;
        if (this.isD1ToM5EntryPolicyEnabled && this.isH1OnlyEma200Required()) {
            return decision.isEma200DirectionMatched(this.elliotAll.getElliot(PERIOD_H1),
                PERIOD_H1, this.isBuy);
        }

        ENUM_TIMEFRAMES timeFrames[] = {PERIOD_D1, PERIOD_H4, PERIOD_H1, PERIOD_M15, PERIOD_M5};
        int firstTimeFrameIndex = 0;
        if (this.isD1ToM5EntryPolicyEnabled) {
            firstTimeFrameIndex = 2;
        }

        for (int i = firstTimeFrameIndex; i < ArraySize(timeFrames); i++) {
            if (!decision.isEma200DirectionMatched(
                    this.elliotAll.getElliot(timeFrames[i]), timeFrames[i], this.isBuy)) {
                return false;
            }
        }

        return true;
    }

    /**
     * 通常版では明示した補正1足を含め、D1・H4・H1・M15・M5の方向一致を判定する。
     * 従来ポリシーではM15と、H4またはH1の同方向一致を確認する。
     *
     * @return M5固有の分析方向条件を満たす場合true。
     */
    virtual bool isTimeFrameAnalysisDirectionConditionMatched() override {
        if (this.marketContext.timeFrame != PERIOD_M5 || this.elliotAll == NULL) {
            return false;
        }

        if (this.isD1ToM5EntryPolicyEnabled) {
            Mtf3In3HigherTimeFrameDecision decision;
            ENUM_TIMEFRAMES correctionTimeFrame = this.getCorrectionTimeFrame();
            ElliotAll *sourceAnalysis = this.getSourceElliotAll();
            if (correctionTimeFrame != PERIOD_CURRENT && sourceAnalysis == NULL) {
                return false;
            }

            ENUM_TIMEFRAMES timeFrames[] = {PERIOD_D1, PERIOD_H4, PERIOD_H1, PERIOD_M15, PERIOD_M5};
            for (int i = 0; i < ArraySize(timeFrames); i++) {
                Elliot *elliot = this.elliotAll.getElliot(timeFrames[i]);
                if (timeFrames[i] == correctionTimeFrame) {
                    if (!decision.isCorrectedDirectionStateValid(
                            elliot, sourceAnalysis.getElliot(timeFrames[i]), timeFrames[i], this.isBuy)) {
                        return false;
                    }
                } else if (!decision.isDirectionStateValid(elliot, timeFrames[i])) {
                    return false;
                } else if (elliot.isBuy != this.isBuy
                        && (timeFrames[i] != PERIOD_D1 || this.isD1DirectionRequired())) {
                    return false;
                }
            }

            return true;
        }

        return this.elliotAll.isBuySellH4OrH1AndM15();
    }

    /**
     * 従来ポリシーのMN1・W1・D1追加条件をM5分析方向で判定する。
     * D1～M5ポリシーでは方向とEMA200を専用判定で確認し、追加条件を使用しない。
     *
     * @return 上位足条件を満たす場合true。
     */
    virtual bool isTimeFrameDirectionAlignmentConditionMatched() override {
        if (this.marketContext.timeFrame != PERIOD_M5 || this.elliotAll == NULL) {
            return false;
        }

        if (this.isD1ToM5EntryPolicyEnabled) {
            return true;
        }

        Mtf3In3HigherTimeFrameDecision decision;
        string rejectReason;
        bool isPassed = decision.evaluate(this.elliotAll, this.isBuy, rejectReason);
        if (isPassed && this.isMn1AndW1Ema200Required) {
            Elliot *elliotMn1 = this.elliotAll.getElliot(PERIOD_MN1);
            if (elliotMn1.isBuy != this.isBuy) {
                rejectReason = "MN1_DIRECTION_MISMATCH";
                isPassed = false;
            } else if (!decision.isEma200DirectionMatched(
                    this.elliotAll.getElliot(PERIOD_W1), PERIOD_W1, this.isBuy)) {
                rejectReason = "W1_EMA200_MISMATCH";
                isPassed = false;
            }
        }

        if (!isPassed) {
            this.logger.debug(__FUNCTION__, "higher timeframe rejected: " + rejectReason);
        }

        return isPassed;
    }

    /**
     * 通常版はM15・M5両方の主波1・3・5を、初回回数の加算前に確認する。
     * 従来ポリシーではM5の主波だけを判定する。
     *
     * @return M5用の波動条件を満たす場合true。
     */
    virtual bool isTimeFrameWaveConditionMatched() override {
        if (this.marketContext.timeFrame != PERIOD_M5 || this.elliotAll == NULL) {
            return false;
        }

        if (!this.isEntryWave(this.elliotCurrent)) {
            return false;
        }

        if (this.isD1ToM5EntryPolicyEnabled) {
            Elliot *m15Analysis = this.elliotAll.getElliot(PERIOD_M15);
            if (m15Analysis == NULL || m15Analysis.marketContext.timeFrame != PERIOD_M15) {
                return false;
            }

            ZigZagPoint *latestPoint = m15Analysis.getLatestPoint();
            if (latestPoint == NULL) {
                return false;
            }

            return latestPoint.elliotLabel == "1" || latestPoint.elliotLabel == "3"
                || (this.isFifthWaveEntryAllowed() && latestPoint.elliotLabel == "5");
        }

        return true;
    }

    /**
     * M5の最新主波を判定する。通常版は1・3・5、従来ポリシーは1・3・A・Cを許可する。
     *
     * @param fromElliot 判定対象。副次波ラベルは使用しない。
     * @return M5の主波がエントリー対象の場合true。
     */
    virtual bool isEntryWave(Elliot *fromElliot) override {
        if (fromElliot == NULL || fromElliot.marketContext.timeFrame != PERIOD_M5) {
            return false;
        }

        ZigZagPoint *latestPoint = fromElliot.getLatestPoint();
        if (latestPoint == NULL) {
            return false;
        }

        string elliotLabel = latestPoint.elliotLabel;

        if (this.isD1ToM5EntryPolicyEnabled) {
            return elliotLabel == "1" || elliotLabel == "3"
                || (this.isFifthWaveEntryAllowed() && elliotLabel == "5");
        }

        return elliotLabel == "1" || elliotLabel == "3"
            || elliotLabel == "A" || elliotLabel == "C";
    }

    /**
     * 通常版のM15・M5で主波5を許可する。過去比較版だけ従来条件を保持できる。
     */
    virtual bool isFifthWaveEntryAllowed() {
        return true;
    }

    /**
     * M5第3波・C波のフィボナッチエクスパンション上限を確認する。
     *
     * @param fromRejectReason 条件未達時の結果コード。
     * @return M5固有の追加条件を満たす場合true。
     */
    virtual bool isTimeFrameEntryConditionMatched(
        string &fromRejectReason
    ) override {
        fromRejectReason = "";

        if (this.isM5EntryFibonacciExpansionWithin()) {
            return true;
        }

        fromRejectReason = "M5_ELLIOT3_FE_REJECTED";
        if (this.elliotCurrent != NULL) {
            ZigZagPoint *latestPoint = this.elliotCurrent.getLatestPoint();
            if (latestPoint != NULL && latestPoint.elliotLabel == "C") {
                fromRejectReason = "M5_ELLIOTC_FE_REJECTED";
            }
        }

        return false;
    }

    /**
     * M5エントリー対象のH1表示波を使用済みとして登録する。
     *
     * @return 登録不要、またはH1表示波を新規登録できた場合true。
     */
    virtual bool tryRegisterEntryScope() override {
        return this.tryRegisterH1EntryScope();
    }

    /**
     * M5エントリー成立時にメールを送信するか判定する。
     *
     * @return 通常版ZigZagElliotを含め、M5の成立時はtrue。
     */
    virtual bool shouldSendMail() override {
        return true;
    }

    /**
     * 元分析のH1、M15およびM5から既存履歴用のアラート文字列を生成する。
     *
     * @return アラート表示文字列。
     */
    virtual string buildAlertText() override {
        return this.getThreeTimeFrameAlertText();
    }

    /**
     * 判定に採用したH1・M15・M5の波動をチャートへ表示する。
     *
     * @return 採用した波動ラベル。補正分析の場合は補正した時間足を末尾へ付ける。
     */
    virtual string getChartAlertText() override {
        string chartAlertText = this.getThreeTimeFrameAlertText(this.elliotAll, true);
        if (chartAlertText == "" || this.correctedElliotAll == NULL
                || this.elliotAll != this.correctedElliotAll) {
            return chartAlertText;
        }

        if (this.isD1ToM5EntryPolicyEnabled) {
            chartAlertText += " [" + TimeUtil::convertTimeFrameToString(this.correctedTimeFrame) + "補正]";
        } else if (this.correctedTimeFrame == PERIOD_H1) {
            chartAlertText += " [H1C]";
        } else if (this.correctedTimeFrame == PERIOD_H4) {
            chartAlertText += " [H4C]";
        }

        return chartAlertText;
    }

    /**
     * 補正採用時は画面と同じ件名、および補正前後の全分析をメールへ渡す。
     *
     * 送信設定と共通情報は元分析を使用し、分析結果の所有権は移動しない。
     */
    virtual void sendAlertMail() override {
        ElliotAll *sourceAnalysis = this.getSourceElliotAll();
        if (this.correctedElliotAll != NULL
                && this.elliotAll == this.correctedElliotAll) {
            Mail::sendMail(
                sourceAnalysis,
                this.isSendMail,
                this.elliotAll,
                this.correctedTimeFrame,
                this.getChartAlertText()
            );
            return;
        }

        Mail::sendMail(sourceAnalysis, this.isSendMail);
    }

private:
    /** 直近の判定用分析を採用できなかった理由。売買条件には使用しない。 */
    string judgmentAnalysisRejectReason;

    /** 通常版M5の順位差基準。長中期・中短期はそれぞれ方向に合う1位・8位でも通過。 */
    int currencyStrengthMinimumRankDifference;

    /** MN1方向とW1 EMA200の両方を必須にする場合true。 */
    bool isMn1AndW1Ema200Required;

    /** D1/H4/H1/M15片足補正とH1のEMA200一致を使用する場合true。 */
    bool isD1ToM5EntryPolicyEnabled;

    /** 全エントリー条件の判定に使用する補正分析。本クラスが所有する。 */
    ElliotAll *correctedElliotAll;

    /** 補正分析で方向を変更した時間足。補正なしはPERIOD_CURRENT。 */
    ENUM_TIMEFRAMES correctedTimeFrame;

    /**
     * 通常版M5の元方向を確認し、逆方向の1足だけを補正対象として返す。
     *
     * @param fromOriginal 補正前のM5分析。
     * @param fromCorrectionTimeFrame 補正対象。全足一致または拒否時はPERIOD_CURRENT。
     * @return D1・H4・H1・M15の逆方向が1足以下の場合true。比較専用クラスはD1を数えない。
     */
    bool resolveD1ToM5CorrectionTimeFrame(
        ElliotAll *fromOriginal,
        ENUM_TIMEFRAMES &fromCorrectionTimeFrame
    ) {
        fromCorrectionTimeFrame = PERIOD_CURRENT;
        Mtf3In3HigherTimeFrameDecision decision;
        Elliot *originalCurrent = fromOriginal.getElliot(PERIOD_M5);
        if (!decision.isDirectionStateValid(originalCurrent, PERIOD_M5)
                || fromOriginal.elliotCurrent != originalCurrent) {
            return false;
        }

        ENUM_TIMEFRAMES timeFrames[] = {PERIOD_D1, PERIOD_H4, PERIOD_H1, PERIOD_M15};
        ENUM_TIMEFRAMES correctionTimeFrame = PERIOD_CURRENT;
        int mismatchCount = 0;
        for (int i = 0; i < ArraySize(timeFrames); i++) {
            Elliot *elliot = fromOriginal.getElliot(timeFrames[i]);
            if (!decision.isDirectionStateValid(elliot, timeFrames[i])) {
                return false;
            }

            if (elliot.isBuy != originalCurrent.isBuy) {
                if (timeFrames[i] == PERIOD_D1 && !this.isD1DirectionRequired()) {
                    continue;
                }

                mismatchCount++;
                correctionTimeFrame = timeFrames[i];
            }
        }

        if (mismatchCount > 1) {
            this.judgmentAnalysisRejectReason = "M5_CORRECTION_NOT_APPLICABLE";

            return false;
        }

        fromCorrectionTimeFrame = correctionTimeFrame;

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

#endif // MSTNG_EXPERT_ADVISOR_EXPERT_ADVISOR_MTF3_IN3_M5_MQH

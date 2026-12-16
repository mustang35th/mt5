//+------------------------------------------------------------------+
//|                        ExpertAdvisorMtf3In3M15EntrySmokeTest.mq5 |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"
#property version   "1.01"

#include <Mstng\ExpertAdvisor\Strategy\ExpertAdvisorMtf3In3Factory.mqh>

/** 失敗した検証項目数。 */
int gFailureCount = 0;

/**
 * 相場依存の再分析生成だけを置き換え、補正後の公開ENTRY経路を検証する。
 * 補正fixtureの所有権は保持せず、NULLの場合は実際の分析選択を使用する。
 */
class M15CorrectionFixtureExpertAdvisor : public ExpertAdvisorMtf3In3M15 {
public:
    /**
     * 判定用fixtureと方向補正を有効にした戦略を初期化する。
     */
    M15CorrectionFixtureExpertAdvisor(
        MarketContext &fromMarketContext,
        ElliotAll *fromJudgment,
        double fromH4MaxFibonacciExpansionPercent = 0.0,
        double fromH1MaxFibonacciExpansionPercent = 0.0,
        bool fromRequireMn1AndW1Ema200 = false,
        bool fromH4WaveRestrictionEnabled = true,
        bool fromCurrencyEma200DistanceEnabled = false
    ) : ExpertAdvisorMtf3In3M15(
        fromMarketContext, false, true,
        fromH4MaxFibonacciExpansionPercent, fromH1MaxFibonacciExpansionPercent,
        fromRequireMn1AndW1Ema200, fromH4WaveRestrictionEnabled,
        fromCurrencyEma200DistanceEnabled
    ) {
        this.judgmentFixture = fromJudgment;
    }

    /**
     * 実際の分析選択を呼び出し、再分析不要の分岐を検証する。
     */
    ElliotAll *selectOriginalAnalysis(ElliotAll *fromOriginal) {
        return ExpertAdvisorMtf3In3M15::selectJudgmentElliotAll(fromOriginal);
    }

    /**
     * 実送信と共有ファイル出力を無効にして、本番のメール引数受け渡しを検証する。
     */
    void emitMailWithoutSending() {
        ElliotAll *sourceAnalysis = this.getSourceElliotAll();
        if (sourceAnalysis == NULL) {
            return;
        }
        sourceAnalysis.isTimer = false;
        sourceAnalysis.isMailValidationFileEnabled = false;
        bool wasMailEligible = this.isSendMail;
        this.isSendMail = false;
        this.sendAlertMail();
        this.isSendMail = wasMailEligible;
    }

    /**
     * 合成した判定分析を使用した場合だけH1補正として扱う。
     */
    virtual ENUM_TIMEFRAMES getCorrectionTimeFrame() override {
        if (this.judgmentFixture != NULL && this.elliotAll == this.judgmentFixture) {
            return PERIOD_H1;
        }
        return ExpertAdvisorMtf3In3M15::getCorrectionTimeFrame();
    }

protected:
    /**
     * 指定済みfixtureを返し、実際の方向・波動・オシレーター条件へ渡す。
     */
    virtual ElliotAll *selectJudgmentElliotAll(ElliotAll *fromOriginal) override {
        if (this.judgmentFixture != NULL) {
            return this.judgmentFixture;
        }
        return ExpertAdvisorMtf3In3M15::selectJudgmentElliotAll(fromOriginal);
    }

private:
    /** 呼び出し側が所有するH1補正後の合成分析。 */
    ElliotAll *judgmentFixture;
};

/**
 * 条件を検証し、失敗した項目を記録する。
 *
 * @param fromCaseName 検証名。
 * @param fromCondition 期待する条件。
 */
void assertCondition(const string fromCaseName, const bool fromCondition) {
    if (!fromCondition) {
        gFailureCount++;
        Print("FAIL " + fromCaseName);
    }
}

/**
 * 波動分析とオシレーターの方向を揃える。
 *
 * @param fromElliot 設定対象。
 * @param fromIsBuy BUY方向の場合true。
 */
void setDirection(Elliot *fromElliot, const bool fromIsBuy) {
    fromElliot.isBuy = fromIsBuy;
    fromElliot.oscillator.isBuy = fromIsBuy;
    fromElliot.buySellLabel = "SELL";
    if (fromIsBuy) {
        fromElliot.buySellLabel = "BUY";
    }
}

/**
 * EMA200の方向フラグと表示値を揃える。
 *
 * @param fromElliot 設定対象。
 * @param fromIsBuy BUY方向の場合true。
 */
void setEma200Direction(Elliot *fromElliot, const bool fromIsBuy) {
    fromElliot.oscillator.ema200.isBuy = fromIsBuy;
    fromElliot.oscillator.ema200.isSell = !fromIsBuy;
    fromElliot.oscillator.ema200.buySellLabel = "SELL";
    if (fromIsBuy) {
        fromElliot.oscillator.ema200.buySellLabel = "BUY";
    }
}

/**
 * MN1からM15までの全条件を満たす分析結果を生成する。
 *
 * 実際の相場データを読み込まず、公開analyze()の判定経路を検証する。
 * EMA200距離は旧M15上限を超える値にし、H1最新点は未確定とする。
 *
 * @param fromIsBuy BUY方向の場合true。
 * @param fromEntryWave H4、H1、M15の最新波動番号。
 * @param fromSymbolName 判定対象シンボル。
 * @return 呼び出し側が所有する分析結果。生成失敗時NULL。
 */
ElliotAll *createAnalysis(
    const bool fromIsBuy,
    const int fromEntryWave = 5,
    const string fromSymbolName = "EURUSD"
) {
    ElliotAll *analysis = new ElliotAll(fromSymbolName, PERIOD_M15);
    if (analysis == NULL) {
        return NULL;
    }

    ENUM_TIMEFRAMES timeFrames[] = {
        PERIOD_MN1, PERIOD_W1, PERIOD_D1, PERIOD_H4, PERIOD_H1, PERIOD_M15
    };
    for (int i = 0; i < ArraySize(timeFrames); i++) {
        Elliot *elliot = new Elliot(fromSymbolName, timeFrames[i]);
        if (elliot == NULL || !analysis.elliotList.Add(elliot)) {
            if (elliot != NULL) {
                delete elliot;
            }
            delete analysis;
            return NULL;
        }
        setDirection(elliot, fromIsBuy);
        setEma200Direction(elliot, fromIsBuy);
        elliot.oscillator.gmmaTrendCount = -2;
        elliot.oscillator.gmmaCrossCount = -2;
        if (fromIsBuy) {
            elliot.oscillator.gmmaTrendCount = 2;
            elliot.oscillator.gmmaCrossCount = 2;
        }
        elliot.oscillator.ema200.closeEma200DiffPips = 1000.0;

        int waveIndex = 2;
        if (timeFrames[i] == PERIOD_H4 || timeFrames[i] == PERIOD_H1
                || timeFrames[i] == PERIOD_M15) {
            waveIndex = fromEntryWave;
        }
        CArrayObj points;
        for (int j = 0; j <= waveIndex; j++) {
            ZigZagPoint *point = new ZigZagPoint(elliot.marketContext);
            if (point == NULL || !points.Add(point)) {
                if (point != NULL) {
                    delete point;
                }
                delete analysis;
                return NULL;
            }
            point.elliotIndex = j;
            point.isElliotAlphabet = false;
            point.setElliotLabel();
            point.subElliotIndex = 0;
            point.subElliotLabel = "";
            point.isAddedPoint = false;
            point.barTime = D'2026.09.01 00:00' + j * 900;
        }
        Wave *wave = new Wave(elliot.marketContext, points, true, fromIsBuy);
        if (wave == NULL || !elliot.waveList.Add(wave)) {
            if (wave != NULL) {
                delete wave;
            }
            delete analysis;
            return NULL;
        }
    }
    Elliot *elliotH1 = analysis.getElliot(PERIOD_H1);
    ZigZagPoint *pointH1 = elliotH1.getLatestPoint();
    pointH1.isAddedPoint = true;
    analysis.elliotCurrent = analysis.getElliot(PERIOD_M15);
    analysis.isAnalysisSucceeded = true;
    analysis.isSendMail = false;
    analysis.isCurrencyStrengthEntryFilterEnabled = false;
    analysis.todayRate.spread = 5.0;
    return analysis;
}

/**
 * 初回ENTRYの成立と、待機中に回数を消費していないことを確認する。
 *
 * @param fromCaseName 検証名。
 * @param fromExpertAdvisor 判定済みの戦略。
 */
void assertFirstEntry(
    const string fromCaseName,
    ExpertAdvisorMtf3In3M15 &fromExpertAdvisor
) {
    Mtf3In3AlertResult result = fromExpertAdvisor.getAlertResult();
    assertCondition(fromCaseName + " ENTRY", result.isEntry && result.isAlert
        && result.isEntryEvaluated && result.entryResult == "ENTRY");
    assertCondition(fromCaseName + " first count", result.signalCount == 1);
    assertCondition(fromCaseName + " mail eligibility", result.isSendMail
        == (MQLInfoString(MQL_PROGRAM_NAME) == "ZigZagElliot"));
}

/**
 * 指定した1条件だけを不成立にする。
 *
 * @param fromAnalysis 変更する分析結果。
 * @param fromTimeFrame 対象時間足。
 * @param fromFault 不成立にする条件名。
 * @param fromIsBuy 元のエントリー方向。
 */
void applyFault(
    ElliotAll *fromAnalysis,
    const ENUM_TIMEFRAMES fromTimeFrame,
    const string fromFault,
    const bool fromIsBuy
) {
    Elliot *elliot = fromAnalysis.getElliot(fromTimeFrame);
    Wave *wave = elliot.getLatestWave();
    ZigZagPoint *point = elliot.getLatestPoint();
    ZigZagPoint *wave3 = wave.zigZagPointList.At(3);
    if (fromFault == "DIRECTION") {
        setDirection(elliot, !fromIsBuy);
    } else if (fromFault == "WAVE_DIRECTION") {
        wave.isUptrend = !fromIsBuy;
    } else if (fromFault == "EMA200") {
        setEma200Direction(elliot, !fromIsBuy);
    } else if (fromFault == "GMMA_TREND") {
        elliot.oscillator.gmmaTrendCount /= 2;
    } else if (fromFault == "GMMA_CROSS") {
        elliot.oscillator.gmmaCrossCount /= 2;
    } else if (fromFault == "UNCONFIRMED") {
        point.isAddedPoint = true;
    } else if (fromFault == "WAVE2") {
        point.elliotIndex = 2;
        point.setElliotLabel();
    } else if (fromFault == "WAVE5_SUB_INDEX") {
        wave3.subElliotIndex = 1;
    } else if (fromFault == "WAVE5_SUB_LABEL") {
        wave3.subElliotLabel = "iii";
    } else if (fromFault == "WAVE5_WITHOUT_WAVE3") {
        wave3.elliotIndex = 2;
        wave3.setElliotLabel();
    } else if (fromFault == "WAVE5_NOT_MOTIVE") {
        wave.isMotive = false;
    } else if (fromFault == "SPREAD") {
        fromAnalysis.todayRate.spread = 5.1;
    } else if (fromFault == "MN1_AND_W1_EMA200") {
        setDirection(fromAnalysis.getElliot(PERIOD_MN1), !fromIsBuy);
        setEma200Direction(fromAnalysis.getElliot(PERIOD_W1), !fromIsBuy);
    } else {
        assertCondition("unknown fault " + fromFault, false);
    }
}

/**
 * 不成立後、同じM15起点の条件成立時に初回ENTRYできることを検証する。
 *
 * @param fromTimeFrame 不成立にする時間足。
 * @param fromFault 不成立にする条件名。
 * @param fromIsBuy BUY方向の場合true。
 * @param fromUseNormalPolicy AND条件とH4波番号制限解除を使用する場合true。
 */
void validateWaitAndRetry(
    const ENUM_TIMEFRAMES fromTimeFrame,
    const string fromFault,
    const bool fromIsBuy,
    const bool fromUseNormalPolicy = false
) {
    string caseName = EnumToString(fromTimeFrame) + " " + fromFault
        + " buy=" + (string)fromIsBuy + " normal=" + (string)fromUseNormalPolicy;
    ElliotAll *waiting = createAnalysis(fromIsBuy);
    ElliotAll *ready = createAnalysis(fromIsBuy);
    if (waiting == NULL || ready == NULL) {
        assertCondition(caseName + " fixture", false);
        delete waiting;
        delete ready;
        return;
    }
    applyFault(waiting, fromTimeFrame, fromFault, fromIsBuy);
    MarketContext context("EURUSD", PERIOD_M15);
    SignalCount signalCount(context);
    ExpertAdvisorMtf3In3M15 expertAdvisor(
        context, false, false, 0.0, 0.0, fromUseNormalPolicy, !fromUseNormalPolicy
    );
    expertAdvisor.analyze(waiting, GetPointer(signalCount));
    assertCondition(caseName + " wait", !expertAdvisor.isEntry);
    expertAdvisor.analyze(waiting, GetPointer(signalCount));
    assertCondition(caseName + " repeat wait", !expertAdvisor.isEntry);
    expertAdvisor.analyze(ready, GetPointer(signalCount));
    assertFirstEntry(caseName + " retry", expertAdvisor);
    expertAdvisor.analyze(ready, GetPointer(signalCount));
    assertCondition(caseName + " duplicate", !expertAdvisor.isEntry);
    delete waiting;
    delete ready;
}

/**
 * 1波、3波、有効5波のBUY・SELLと上位足のOR条件を検証する。
 */
void validateAcceptedCases() {
    int waveIndices[] = { 1, 3, 5 };
    for (int i = 0; i < 2; i++) {
        for (int j = 0; j < ArraySize(waveIndices); j++) {
            ElliotAll *analysis = createAnalysis(i == 0, waveIndices[j]);
            if (analysis == NULL) {
                assertCondition("accepted fixture", false);
                continue;
            }
            MarketContext context("EURUSD", PERIOD_M15);
            SignalCount signalCount(context);
            ExpertAdvisorMtf3In3M15 expertAdvisor(context, false, false);
            expertAdvisor.analyze(analysis, GetPointer(signalCount));
            assertFirstEntry("wave=" + IntegerToString(waveIndices[j])
                + " buy=" + (string)(i == 0), expertAdvisor);
            delete analysis;
        }
    }
    for (int i = 0; i < 2; i++) {
        ElliotAll *analysis = createAnalysis(true);
        if (analysis == NULL) {
            assertCondition("higher alternative fixture", false);
            continue;
        }
        if (i == 0) {
            setDirection(analysis.getElliot(PERIOD_MN1), false);
        } else {
            setEma200Direction(analysis.getElliot(PERIOD_W1), false);
        }
        MarketContext context("EURUSD", PERIOD_M15);
        SignalCount signalCount(context);
        ExpertAdvisorMtf3In3M15 expertAdvisor(context, false, false);
        expertAdvisor.analyze(analysis, GetPointer(signalCount));
        assertFirstEntry("higher alternative=" + IntegerToString(i), expertAdvisor);
        delete analysis;
    }
}

/**
 * H1のGMMAが中立または反対方向でもM15のENTRYを許可する。
 */
void validateH1GmmaIgnored() {
    for (int i = 0; i < 2; i++) {
        bool isBuy = i == 0;
        for (int j = 0; j < 2; j++) {
            ElliotAll *analysis = createAnalysis(isBuy);
            if (analysis == NULL) {
                assertCondition("H1 GMMA ignored fixture", false);
                continue;
            }
            Elliot *elliotH1 = analysis.getElliot(PERIOD_H1);
            elliotH1.oscillator.gmmaTrendCount *= -j;
            elliotH1.oscillator.gmmaCrossCount *= -j;
            MarketContext context("EURUSD", PERIOD_M15);
            SignalCount signalCount(context);
            ExpertAdvisorMtf3In3M15 expertAdvisor(context, false, false);
            expertAdvisor.analyze(analysis, GetPointer(signalCount));
            assertFirstEntry("H1 GMMA ignored case=" + IntegerToString(j)
                + " buy=" + (string)isBuy, expertAdvisor);
            delete analysis;
        }
    }
}

/**
 * M15確定待ちの間にもH1条件を再確認し、回復後だけENTRYする。
 */
void validateHigherConditionWhileWaiting() {
    ElliotAll *analysis = createAnalysis(true);
    if (analysis == NULL) {
        assertCondition("higher wait fixture", false);
        return;
    }
    MarketContext context("EURUSD", PERIOD_M15);
    SignalCount signalCount(context);
    ExpertAdvisorMtf3In3M15 expertAdvisor(context, false, false);
    ZigZagPoint *pointM15 = analysis.elliotCurrent.getLatestPoint();
    Elliot *elliotH1 = analysis.getElliot(PERIOD_H1);
    pointM15.isAddedPoint = true;
    expertAdvisor.analyze(analysis, GetPointer(signalCount));
    assertCondition("pending M15", !expertAdvisor.isEntry);
    pointM15.isAddedPoint = false;
    setEma200Direction(elliotH1, false);
    expertAdvisor.analyze(analysis, GetPointer(signalCount));
    assertCondition("H1 lost while M15 confirmed", !expertAdvisor.isEntry);
    setEma200Direction(elliotH1, true);
    expertAdvisor.analyze(analysis, GetPointer(signalCount));
    assertFirstEntry("H1 restored", expertAdvisor);
    delete analysis;
}

/**
 * 逆方向0足では元分析を採用し、2足以上では回数を消費せず拒否する。
 * 1足補正の再分析生成は相場データが必要なため、このfixtureでは実行しない。
 */
void validateCorrectionSelection() {
    int oppositeMasks[] = { 0, 3, 5, 6, 7 };
    ENUM_TIMEFRAMES timeFrames[] = { PERIOD_D1, PERIOD_H4, PERIOD_H1 };
    for (int i = 0; i < 2; i++) {
        bool isBuy = i == 0;
        for (int j = 0; j < ArraySize(oppositeMasks); j++) {
            ElliotAll *analysis = createAnalysis(isBuy);
            if (analysis == NULL) {
                assertCondition("correction selection fixture", false);
                continue;
            }
            for (int k = 0; k < ArraySize(timeFrames); k++) {
                if ((oppositeMasks[j] & (1 << k)) != 0) {
                    setDirection(analysis.getElliot(timeFrames[k]), !isBuy);
                }
            }
            string caseName = "correction selection mask=" + IntegerToString(oppositeMasks[j])
                + " buy=" + (string)isBuy;
            MarketContext context("EURUSD", PERIOD_M15);
            SignalCount signalCount(context);
            M15CorrectionFixtureExpertAdvisor expertAdvisor(context, NULL);
            ElliotAll *selected = expertAdvisor.selectOriginalAnalysis(analysis);
            if (oppositeMasks[j] == 0) {
                assertCondition(caseName + " original", selected == analysis);
            } else {
                assertCondition(caseName + " rejected", selected == NULL);
                expertAdvisor.analyze(analysis, GetPointer(signalCount));
                assertCondition(caseName + " no entry", !expertAdvisor.isEntry);
                for (int k = 0; k < ArraySize(timeFrames); k++) {
                    setDirection(analysis.getElliot(timeFrames[k]), isBuy);
                }
            }
            expertAdvisor.analyze(analysis, GetPointer(signalCount));
            assertFirstEntry(caseName + " aligned", expertAdvisor);
            assertCondition(caseName + " no correction",
                expertAdvisor.getCorrectionTimeFrame() == PERIOD_CURRENT);
            delete analysis;
        }
    }
}

/**
 * H1補正後も確定・EMA200・Wave方向・M15 GMMAを再確認する。
 * 元H1の実測方向を保持した合成snapshotで、待機後の初回ENTRYを検証する。
 */
void validateH1CorrectionWaitAndRetry(const bool fromUseNormalPolicy = false) {
    for (int i = 0; i < 2; i++) {
        bool isBuy = i == 0;
        string caseName = "H1 corrected buy=" + (string)isBuy
            + " normal=" + (string)fromUseNormalPolicy;
        ElliotAll *original = createAnalysis(isBuy);
        ElliotAll *selected = createAnalysis(isBuy);
        if (original == NULL || selected == NULL) {
            assertCondition(caseName + " fixture", false);
            delete original;
            delete selected;
            continue;
        }
        Elliot *originalH1 = original.getElliot(PERIOD_H1);
        Elliot *selectedH1 = selected.getElliot(PERIOD_H1);
        setDirection(originalH1, !isBuy);
        originalH1.getLatestWave().isUptrend = !isBuy;
        selectedH1.oscillator.isBuy = !isBuy;
        originalH1.oscillator.gmmaTrendCount = 0;
        originalH1.oscillator.gmmaCrossCount = 0;
        selectedH1.oscillator.gmmaTrendCount = 0;
        selectedH1.oscillator.gmmaCrossCount = 0;
        ZigZagPoint *originalPoint = original.elliotCurrent.getLatestPoint();
        ZigZagPoint *selectedPoint = selected.elliotCurrent.getLatestPoint();
        originalPoint.isAddedPoint = true;
        selectedPoint.isAddedPoint = true;
        MarketContext context("EURUSD", PERIOD_M15);
        SignalCount signalCount(context);
        M15CorrectionFixtureExpertAdvisor expertAdvisor(
            context, selected, 0.0, 0.0, fromUseNormalPolicy, !fromUseNormalPolicy
        );
        expertAdvisor.analyze(original, GetPointer(signalCount));
        assertCondition(caseName + " M15 pending", !expertAdvisor.isEntry);

        originalPoint.isAddedPoint = false;
        selectedPoint.isAddedPoint = false;
        setEma200Direction(originalH1, !isBuy);
        setEma200Direction(selectedH1, !isBuy);
        expertAdvisor.analyze(original, GetPointer(signalCount));
        assertCondition(caseName + " actual H1 EMA200 opposite", !expertAdvisor.isEntry);

        setEma200Direction(originalH1, isBuy);
        setEma200Direction(selectedH1, isBuy);
        selectedH1.getLatestWave().isUptrend = !isBuy;
        expertAdvisor.analyze(original, GetPointer(signalCount));
        assertCondition(caseName + " corrected H1 wave opposite", !expertAdvisor.isEntry);

        selectedH1.getLatestWave().isUptrend = isBuy;
        original.elliotCurrent.oscillator.gmmaTrendCount = 0;
        selected.elliotCurrent.oscillator.gmmaTrendCount = 0;
        expertAdvisor.analyze(original, GetPointer(signalCount));
        assertCondition(caseName + " M15 GMMA pending", !expertAdvisor.isEntry);

        int gmmaTrendCount = -2;
        if (isBuy) {
            gmmaTrendCount = 2;
        }
        original.elliotCurrent.oscillator.gmmaTrendCount = gmmaTrendCount;
        selected.elliotCurrent.oscillator.gmmaTrendCount = gmmaTrendCount;
        expertAdvisor.analyze(original, GetPointer(signalCount));
        assertFirstEntry(caseName + " restored", expertAdvisor);
        assertCondition(caseName + " M15 direction preserved", expertAdvisor.isBuy == isBuy);
        assertCondition(caseName + " H1 metadata", expertAdvisor.getCorrectionTimeFrame() == PERIOD_H1);

        selected.elliotCurrent.getLatestPoint2().barTime += 900;
        expertAdvisor.analyze(original, GetPointer(signalCount));
        assertCondition(caseName + " corrected origin remains duplicate", !expertAdvisor.isEntry);
        original.elliotCurrent.getLatestPoint2().barTime += 900;
        expertAdvisor.analyze(original, GetPointer(signalCount));
        assertFirstEntry(caseName + " new original M15 origin", expertAdvisor);
        delete original;
        delete selected;
    }
}

/**
 * 同じ起点の重複を拒否し、新起点または反対方向を別シグナルとして扱う。
 */
void validateSignalIdentity() {
    ElliotAll *buyAnalysis = createAnalysis(true);
    ElliotAll *sellAnalysis = createAnalysis(false);
    if (buyAnalysis == NULL || sellAnalysis == NULL) {
        assertCondition("signal identity fixture", false);
        delete buyAnalysis;
        delete sellAnalysis;
        return;
    }
    MarketContext context("EURUSD", PERIOD_M15);
    SignalCount signalCount(context);
    ExpertAdvisorMtf3In3M15 expertAdvisor(context, false, false);
    expertAdvisor.analyze(buyAnalysis, GetPointer(signalCount));
    assertFirstEntry("original BUY", expertAdvisor);
    expertAdvisor.analyze(buyAnalysis, GetPointer(signalCount));
    assertCondition("same origin duplicate", !expertAdvisor.isEntry);
    expertAdvisor.analyze(sellAnalysis, GetPointer(signalCount));
    assertFirstEntry("same origin opposite direction", expertAdvisor);
    ZigZagPoint *origin = buyAnalysis.elliotCurrent.getLatestPoint2();
    origin.barTime += 900;
    expertAdvisor.analyze(buyAnalysis, GetPointer(signalCount));
    assertFirstEntry("next M15 origin", expertAdvisor);
    delete buyAnalysis;
    delete sellAnalysis;
}

/**
 * 対象時間足の再カウント前番号とFEを設定する。
 *
 * @param fromAnalysis 変更する分析結果。
 * @param fromTimeFrame 対象時間足。
 * @param fromOriginalIndex 再カウント前の波動番号。
 * @param fromPercent FE値。
 */
void setFibonacciFixture(
    ElliotAll *fromAnalysis,
    const ENUM_TIMEFRAMES fromTimeFrame,
    const int fromOriginalIndex,
    const double fromPercent
) {
    ZigZagPoint *point = fromAnalysis.getElliot(fromTimeFrame).getLatestPoint();
    point.orgElliotIndex = fromOriginalIndex;
    point.orgElliotLabel = IntegerToString(fromOriginalIndex);
    point.fibonacciExpansionPercent = fromPercent;
}

/**
 * H4・H1のFEを満たし、判定対象外のM15 FEが不正な分析を生成する。
 *
 * @param fromIsBuy BUY方向の場合true。
 * @return 呼び出し側が所有する分析結果。生成失敗時NULL。
 */
ElliotAll *createFibonacciAnalysis(const bool fromIsBuy) {
    ElliotAll *analysis = createAnalysis(fromIsBuy, 3);
    if (analysis != NULL) {
        setFibonacciFixture(analysis, PERIOD_H4, 3, 140.0);
        setFibonacciFixture(analysis, PERIOD_H1, 3, 140.0);
        setFibonacciFixture(analysis, PERIOD_M15, 3, EMPTY_VALUE);
    }
    return analysis;
}

/**
 * Factory経由のM15 AND条件と、H4波番号・FE制限解除をBUY・SELLで検証する。
 */
void validateNormalPolicyFactory() {
    for (int i = 0; i < 2; i++) {
        bool isBuy = i == 0;
        for (int j = 0; j < 4; j++) {
            string caseName = "normal factory mask=" + IntegerToString(j)
                + " buy=" + (string)isBuy;
            ElliotAll *analysis = createFibonacciAnalysis(isBuy);
            if (analysis == NULL) {
                assertCondition(caseName + " fixture", false);
                continue;
            }

            setDirection(analysis.getElliot(PERIOD_MN1), isBuy == ((j & 1) != 0));
            setEma200Direction(analysis.getElliot(PERIOD_W1), isBuy == ((j & 2) != 0));
            applyFault(analysis, PERIOD_H4, "WAVE2", isBuy);
            setFibonacciFixture(analysis, PERIOD_H4, 2, EMPTY_VALUE);
            MarketContext context("EURUSD", PERIOD_M15);
            SignalCount signalCount(context);
            ExpertAdvisorMTF_3in3 *expertAdvisor = ExpertAdvisorMtf3In3Factory::create(
                context, false,
                Mtf3In3H1Policy::getW1ConfirmationMode(),
                Mtf3In3H1Policy::getDirectionAlignmentMode(),
                Mtf3In3H1Policy::getEma200ConfirmationMode(),
                false, 0.0, 161.8, true, false
            );
            if (expertAdvisor == NULL) {
                assertCondition(caseName + " strategy", false);
                delete analysis;
                continue;
            }

            expertAdvisor.analyze(analysis, GetPointer(signalCount));
            Mtf3In3AlertResult result = expertAdvisor.getAlertResult();
            assertCondition(caseName + " AND result", result.isEntry == (j == 3));
            if (j != 3) {
                assertCondition(caseName + " no count", !result.isJudge && result.signalCount == 0);
                setDirection(analysis.getElliot(PERIOD_MN1), isBuy);
                setEma200Direction(analysis.getElliot(PERIOD_W1), isBuy);
                expertAdvisor.analyze(analysis, GetPointer(signalCount));
                result = expertAdvisor.getAlertResult();
            }

            assertCondition(caseName + " first entry", result.isEntry && result.signalCount == 1);
            assertCondition(caseName + " direction mode", result.h1DirectionAlignmentMode == "MN1_TO_H1_REQUIRED");
            assertCondition(caseName + " W1 mode", result.w1ConfirmationMode == "DIRECTION_AND_EMA200");
            delete expertAdvisor;
            delete analysis;
        }
    }
}

/**
 * H4の追加波番号と第5波構造を通常版だけで許可し、既定の旧条件を維持する。
 */
void validateUnrestrictedH4Cases() {
    int labels[] = {2, 4, 1, 2, 3, 7, 9, 5, 5, 5};
    bool alphabetLabels[] = {false, false, true, true, true, false, false, false, false, false};
    for (int i = 0; i < 2; i++) {
        bool isBuy = i == 0;
        for (int j = 0; j < ArraySize(labels); j++) {
            string caseName = "unrestricted H4 case=" + IntegerToString(j)
                + " buy=" + (string)isBuy;
            ElliotAll *analysis = createAnalysis(isBuy);
            if (analysis == NULL) {
                assertCondition(caseName + " fixture", false);
                continue;
            }

            Elliot *elliotH4 = analysis.getElliot(PERIOD_H4);
            ZigZagPoint *point = elliotH4.getLatestPoint();
            point.elliotIndex = labels[j];
            point.isElliotAlphabet = alphabetLabels[j];
            point.setElliotLabel();
            Wave *wave = elliotH4.getLatestWave();
            wave.isMotive = !alphabetLabels[j];
            if (j == 7) {
                applyFault(analysis, PERIOD_H4, "WAVE5_SUB_LABEL", isBuy);
            } else if (j == 8) {
                applyFault(analysis, PERIOD_H4, "WAVE5_WITHOUT_WAVE3", isBuy);
            } else if (j == 9) {
                applyFault(analysis, PERIOD_H4, "WAVE5_NOT_MOTIVE", isBuy);
            }

            setFibonacciFixture(analysis, PERIOD_H4, 0, EMPTY_VALUE);
            setFibonacciFixture(analysis, PERIOD_H1, 3, 140.0);
            MarketContext context("EURUSD", PERIOD_M15);
            SignalCount defaultCount(context);
            SignalCount normalCount(context);
            ExpertAdvisorMtf3In3M15 defaultAdvisor(context, false, false, 0.0, 161.8);
            ExpertAdvisorMtf3In3M15 normalAdvisor(context, false, false, 0.0, 161.8, true, false);
            defaultAdvisor.analyze(analysis, GetPointer(defaultCount));
            assertCondition(caseName + " default rejects", !defaultAdvisor.isEntry);
            normalAdvisor.analyze(analysis, GetPointer(normalCount));
            assertFirstEntry(caseName, normalAdvisor);
            delete analysis;
        }
    }
}

/**
 * H4波番号制限解除後も欠損データを拒否し、復旧後の初回ENTRYを維持する。
 */
void validateUnrestrictedH4Unavailable() {
    for (int i = 0; i < 4; i++) {
        string caseName = "unrestricted H4 unavailable=" + IntegerToString(i);
        ElliotAll *waiting = createAnalysis(true);
        ElliotAll *ready = createAnalysis(true);
        if (waiting == NULL || ready == NULL) {
            assertCondition(caseName + " fixture", false);
            delete waiting;
            delete ready;
            continue;
        }

        Elliot *elliotH4 = waiting.getElliot(PERIOD_H4);
        if (i == 0) {
            elliotH4.getLatestPoint().elliotLabel = "";
        } else if (i == 1) {
            elliotH4.getLatestWave().zigZagPointList.Clear();
        } else if (i == 2) {
            elliotH4.waveList.Clear();
        } else {
            elliotH4.marketContext.timeFrame = PERIOD_D1;
        }

        MarketContext context("EURUSD", PERIOD_M15);
        SignalCount signalCount(context);
        ExpertAdvisorMtf3In3M15 expertAdvisor(context, false, false, 0.0, 0.0, true, false);
        expertAdvisor.analyze(waiting, GetPointer(signalCount));
        Mtf3In3AlertResult result = expertAdvisor.getAlertResult();
        assertCondition(caseName + " no count", !result.isJudge && result.signalCount == 0);
        expertAdvisor.analyze(ready, GetPointer(signalCount));
        assertFirstEntry(caseName + " restored", expertAdvisor);
        delete waiting;
        delete ready;
    }
}

/**
 * H4 FEが不明でも許可し、H1 FE超過・不正値では回数を消費せず待機する。
 */
void validateNormalPolicyH1Fibonacci() {
    double rejectedValues[] = {161.86, 0.0, EMPTY_VALUE};
    for (int i = 0; i < 2; i++) {
        for (int j = 0; j < ArraySize(rejectedValues); j++) {
            string caseName = "normal H1 FE case=" + IntegerToString(j)
                + " buy=" + (string)(i == 0);
            ElliotAll *analysis = createFibonacciAnalysis(i == 0);
            if (analysis == NULL) {
                assertCondition(caseName + " fixture", false);
                continue;
            }

            setFibonacciFixture(analysis, PERIOD_H4, 0, EMPTY_VALUE);
            setFibonacciFixture(analysis, PERIOD_H1, 3, rejectedValues[j]);
            MarketContext context("EURUSD", PERIOD_M15);
            SignalCount signalCount(context);
            ExpertAdvisorMtf3In3M15 expertAdvisor(context, false, false, 0.0, 161.8, true, false);
            expertAdvisor.analyze(analysis, GetPointer(signalCount));
            Mtf3In3AlertResult result = expertAdvisor.getAlertResult();
            assertCondition(caseName + " no count", !result.isJudge && result.signalCount == 0);
            setFibonacciFixture(analysis, PERIOD_H1, 3, 161.84);
            expertAdvisor.analyze(analysis, GetPointer(signalCount));
            assertFirstEntry(caseName + " rounded recovery", expertAdvisor);
            delete analysis;
        }
    }
}

/**
 * H4・H1の上限境界、表示丸め、待機後の初回ENTRYをBUY・SELLで検証する。
 */
void validateFibonacciBoundaryWaitAndRetry() {
    ENUM_TIMEFRAMES timeFrames[] = { PERIOD_H4, PERIOD_H1 };
    for (int i = 0; i < 2; i++) {
        for (int j = 0; j < ArraySize(timeFrames); j++) {
            string caseName = "FE boundary " + EnumToString(timeFrames[j])
                + " buy=" + (string)(i == 0);
            ElliotAll *analysis = createFibonacciAnalysis(i == 0);
            if (analysis == NULL) {
                assertCondition(caseName + " fixture", false);
                continue;
            }
            MarketContext context("EURUSD", PERIOD_M15);
            SignalCount signalCount(context);
            ExpertAdvisorMtf3In3M15 expertAdvisor(context, false, false, 161.8, 161.8);
            setFibonacciFixture(analysis, timeFrames[j], 3, 161.86);
            expertAdvisor.analyze(analysis, GetPointer(signalCount));
            assertCondition(caseName + " over limit", !expertAdvisor.isEntry);
            expertAdvisor.analyze(analysis, GetPointer(signalCount));
            assertCondition(caseName + " repeat wait", !expertAdvisor.isEntry);
            setFibonacciFixture(analysis, timeFrames[j], 3, 161.84);
            expertAdvisor.analyze(analysis, GetPointer(signalCount));
            assertFirstEntry(caseName + " rounded retry", expertAdvisor);
            expertAdvisor.analyze(analysis, GetPointer(signalCount));
            assertCondition(caseName + " duplicate", !expertAdvisor.isEntry);
            analysis.elliotCurrent.getLatestPoint2().barTime += 900;
            setFibonacciFixture(analysis, timeFrames[j], 3, 161.8);
            expertAdvisor.analyze(analysis, GetPointer(signalCount));
            assertFirstEntry(caseName + " exact limit", expertAdvisor);
            delete analysis;
        }
    }
}

/**
 * 現在1波でも元3・5・7波のFEを判定し、不正値・不明な元番号を拒否する。
 * 元1波はFEがなくても免除し、各時間足で同じ判定になることを確認する。
 */
void validateFibonacciOriginalWaveCases() {
    ENUM_TIMEFRAMES timeFrames[] = { PERIOD_H4, PERIOD_H1 };
    int originalIndices[] = { 1, 0, 2, -1, 3, 3, 3, 3, 3, 3, 5, 5, 7, 7 };
    double percentages[] = {
        EMPTY_VALUE, 140.0, 140.0, 140.0, 0.0, -1.0, EMPTY_VALUE,
        0.0, 140.0, 200.0, 140.0, 200.0, 140.0, 200.0
    };
    bool expectedEntries[] = {
        true, false, false, false, false, false, false,
        false, true, false, true, false, true, false
    };
    percentages[7] = MathArcsin(2.0);
    assertCondition("FE NaN fixture", !MathIsValidNumber(percentages[7]));
    for (int i = 0; i < ArraySize(timeFrames); i++) {
        for (int j = 0; j < ArraySize(originalIndices); j++) {
            string caseName = "FE original wave " + EnumToString(timeFrames[i])
                + " case=" + IntegerToString(j);
            ElliotAll *analysis = createFibonacciAnalysis(true);
            if (analysis == NULL) {
                assertCondition(caseName + " fixture", false);
                continue;
            }
            setFibonacciFixture(analysis, timeFrames[i], originalIndices[j], percentages[j]);
            ZigZagPoint *point = analysis.getElliot(timeFrames[i]).getLatestPoint();
            point.elliotIndex = 1;
            point.setElliotLabel();
            point.subElliotIndex = 3;
            point.subElliotLabel = "iii";
            MarketContext context("EURUSD", PERIOD_M15);
            SignalCount signalCount(context);
            ExpertAdvisorMtf3In3M15 expertAdvisor(context, false, false, 161.8, 161.8);
            expertAdvisor.analyze(analysis, GetPointer(signalCount));
            if (expectedEntries[j]) {
                assertFirstEntry(caseName, expertAdvisor);
            } else {
                assertCondition(caseName + " rejected", !expertAdvisor.isEntry);
            }
            delete analysis;
        }
    }
}

/**
 * 0を設定した時間足だけを無効化し、もう片足の設定上限を維持する。
 */
void validateFibonacciDisabledTimeFrame() {
    ENUM_TIMEFRAMES timeFrames[] = { PERIOD_H4, PERIOD_H1 };
    for (int i = 0; i < ArraySize(timeFrames); i++) {
        string caseName = "FE disabled " + EnumToString(timeFrames[i]);
        ElliotAll *analysis = createFibonacciAnalysis(true);
        if (analysis == NULL) {
            assertCondition(caseName + " fixture", false);
            continue;
        }
        setFibonacciFixture(analysis, timeFrames[i], 0, EMPTY_VALUE);
        double h4Limit = 0.0;
        double h1Limit = 100.06;
        if (i == 1) {
            h4Limit = 100.06;
            h1Limit = 0.0;
        }
        MarketContext context("EURUSD", PERIOD_M15);
        SignalCount signalCount(context);
        ExpertAdvisorMtf3In3M15 expertAdvisor(context, false, false, h4Limit, h1Limit);
        expertAdvisor.analyze(analysis, GetPointer(signalCount));
        assertCondition(caseName + " other frame active", !expertAdvisor.isEntry);
        setFibonacciFixture(analysis, timeFrames[1 - i], 3, 100.14);
        expertAdvisor.analyze(analysis, GetPointer(signalCount));
        assertFirstEntry(caseName + " rounded configured limit", expertAdvisor);
        delete analysis;
    }
}

/**
 * 不正な上限を0による無効化と区別し、元1波の場合も拒否する。
 */
void validateInvalidFibonacciLimits() {
    double invalidLimits[] = { -1.0, EMPTY_VALUE, 0.01, 0.0 };
    invalidLimits[3] = MathArcsin(2.0);
    for (int i = 0; i < 2; i++) {
        for (int j = 0; j < ArraySize(invalidLimits); j++) {
            string caseName = "FE invalid limit frame=" + IntegerToString(i)
                + " case=" + IntegerToString(j);
            ElliotAll *analysis = createFibonacciAnalysis(true);
            if (analysis == NULL) {
                assertCondition(caseName + " fixture", false);
                continue;
            }
            setFibonacciFixture(analysis, PERIOD_H4, 1, EMPTY_VALUE);
            setFibonacciFixture(analysis, PERIOD_H1, 1, EMPTY_VALUE);
            double h4Limit = invalidLimits[j];
            double h1Limit = 161.8;
            if (i == 1) {
                h4Limit = 161.8;
                h1Limit = invalidLimits[j];
            }
            MarketContext context("EURUSD", PERIOD_M15);
            SignalCount signalCount(context);
            ExpertAdvisorMtf3In3M15 expertAdvisor(context, false, false, h4Limit, h1Limit);
            expertAdvisor.analyze(analysis, GetPointer(signalCount));
            assertCondition(caseName + " rejected", !expertAdvisor.isEntry);
            delete analysis;
        }
    }
}

/**
 * 補正後のH4・H1 FEだけを使用し、元分析のFEと混在させないことを検証する。
 */
void validateCorrectedFibonacciSelection() {
    ENUM_TIMEFRAMES timeFrames[] = { PERIOD_H4, PERIOD_H1 };
    for (int i = 0; i < 2; i++) {
        for (int j = 0; j < ArraySize(timeFrames); j++) {
            string caseName = "FE corrected " + EnumToString(timeFrames[j])
                + " buy=" + (string)(i == 0);
            ElliotAll *original = createFibonacciAnalysis(i == 0);
            ElliotAll *selected = createFibonacciAnalysis(i == 0);
            if (original == NULL || selected == NULL) {
                assertCondition(caseName + " fixture", false);
                delete original;
                delete selected;
                continue;
            }
            setDirection(original.getElliot(PERIOD_H1), i != 0);
            original.getElliot(PERIOD_H1).getLatestWave().isUptrend = i != 0;
            selected.getElliot(PERIOD_H1).oscillator.isBuy = i != 0;
            setFibonacciFixture(selected, timeFrames[j], 3, 200.0);
            MarketContext context("EURUSD", PERIOD_M15);
            SignalCount signalCount(context);
            M15CorrectionFixtureExpertAdvisor expertAdvisor(context, selected, 161.8, 161.8);
            expertAdvisor.analyze(original, GetPointer(signalCount));
            assertCondition(caseName + " selected over limit", !expertAdvisor.isEntry);
            setFibonacciFixture(selected, timeFrames[j], 3, 140.0);
            setFibonacciFixture(original, timeFrames[j], 3, 200.0);
            expertAdvisor.analyze(original, GetPointer(signalCount));
            assertFirstEntry(caseName + " selected restored", expertAdvisor);
            assertCondition(caseName + " selected analysis",
                expertAdvisor.getJudgmentElliotAll() == selected);
            delete original;
            delete selected;
        }
    }
}

/**
 * FactoryがH4・H1の異なるFE上限をM15戦略へ正しい順番で渡すことを確認する。
 */
void validateFactoryFibonacciSettings() {
    ENUM_TIMEFRAMES timeFrames[] = { PERIOD_H4, PERIOD_H1 };
    for (int i = 0; i < ArraySize(timeFrames); i++) {
        string caseName = "FE factory lower limit " + EnumToString(timeFrames[i]);
        ElliotAll *analysis = createFibonacciAnalysis(true);
        if (analysis == NULL) {
            assertCondition(caseName + " fixture", false);
            continue;
        }
        double h4Limit = 100.0;
        double h1Limit = 200.0;
        if (i == 1) {
            h4Limit = 200.0;
            h1Limit = 100.0;
        }
        MarketContext context("EURUSD", PERIOD_M15);
        SignalCount signalCount(context);
        ExpertAdvisorMTF_3in3 *expertAdvisor = ExpertAdvisorMtf3In3Factory::create(
            context, false,
            Mtf3In3H1Policy::getW1ConfirmationMode(),
            Mtf3In3H1Policy::getDirectionAlignmentMode(),
            Mtf3In3H1Policy::getEma200ConfirmationMode(),
            false, h4Limit, h1Limit
        );
        if (expertAdvisor == NULL) {
            assertCondition(caseName + " strategy", false);
            delete analysis;
            continue;
        }
        expertAdvisor.analyze(analysis, GetPointer(signalCount));
        assertCondition(caseName + " rejected", !expertAdvisor.isEntry);
        setFibonacciFixture(analysis, timeFrames[i], 3, 90.0);
        expertAdvisor.analyze(analysis, GetPointer(signalCount));
        Mtf3In3AlertResult result = expertAdvisor.getAlertResult();
        assertCondition(caseName + " first entry", result.isEntry && result.signalCount == 1);
        delete expertAdvisor;
        delete analysis;
    }
}

/**
 * 実送信と共有ファイル出力を無効にしてM15メール本文の検証用ログを生成する。
 * MAIL_CASE_BEGIN/END間の件名・本文・拒否ログを実行側で確認する。
 */
void emitMailBodyFixtures() {
    ENUM_TIMEFRAMES correctionFrames[] = { PERIOD_D1, PERIOD_H4, PERIOD_H1 };
    for (int i = 0; i < 2; i++) {
        bool isBuy = i == 0;
        ElliotAll *original = createAnalysis(isBuy);
        ElliotAll *selected = createAnalysis(isBuy);
        if (original == NULL || selected == NULL) {
            assertCondition("mail body fixture", false);
            delete original;
            delete selected;
            continue;
        }
        original.isTimer = false;
        original.isMailValidationFileEnabled = false;
        original.tradeTimeInfo.serverTime = D'2026.09.01 00:00';
        original.tradeTimeInfo.jstTime = D'2026.09.01 09:00';
        selected.tradeTimeInfo.serverTime = original.tradeTimeInfo.serverTime;
        selected.tradeTimeInfo.jstTime = original.tradeTimeInfo.jstTime;
        original.mailTitile = "M15_NO_CORRECTION";
        string direction = Constant::getBuySell(isBuy);
        MarketContext context("EURUSD", PERIOD_M15);
        SignalCount originalSignalCount(context);
        M15CorrectionFixtureExpertAdvisor originalExpertAdvisor(context, NULL);
        originalExpertAdvisor.analyze(original, GetPointer(originalSignalCount));
        assertFirstEntry("original mail " + direction, originalExpertAdvisor);
        original.mailTitile = "M15_NO_CORRECTION";
        Print("MAIL_CASE_BEGIN ORIGINAL_", direction);
        originalExpertAdvisor.emitMailWithoutSending();
        Print("MAIL_CASE_END ORIGINAL_", direction);

        for (int j = 0; j < ArraySize(correctionFrames); j++) {
            ENUM_TIMEFRAMES correctionTimeFrame = correctionFrames[j];
            string correctionLabel = TimeUtil::convertTimeFrameToString(correctionTimeFrame);
            Elliot *originalCorrection = original.getElliot(correctionTimeFrame);
            setDirection(originalCorrection, !isBuy);
            string alertText = "M15_MAIL[" + correctionLabel + "補正]";
            if (correctionTimeFrame == PERIOD_H1) {
                selected.getElliot(PERIOD_H1).oscillator.isBuy = !isBuy;
                SignalCount correctedSignalCount(context);
                M15CorrectionFixtureExpertAdvisor correctedExpertAdvisor(context, selected);
                correctedExpertAdvisor.analyze(original, GetPointer(correctedSignalCount));
                assertFirstEntry("H1 corrected mail " + direction, correctedExpertAdvisor);
                Print("MAIL_CASE_BEGIN CORRECTED_", correctionLabel, "_", direction);
                correctedExpertAdvisor.emitMailWithoutSending();
                Print("MAIL_CASE_END CORRECTED_", correctionLabel, "_", direction);
                selected.getElliot(PERIOD_H1).oscillator.isBuy = isBuy;
            } else {
                Print("MAIL_CASE_BEGIN CORRECTED_", correctionLabel, "_", direction);
                Mail::sendMail(original, false, selected, correctionTimeFrame, alertText);
                Print("MAIL_CASE_END CORRECTED_", correctionLabel, "_", direction);
            }
            setDirection(originalCorrection, isBuy);
        }

        setDirection(original.getElliot(PERIOD_H1), !isBuy);
        setDirection(original.getElliot(PERIOD_H4), !isBuy);
        setDirection(selected.getElliot(PERIOD_H4), !isBuy);
        Print("MAIL_CASE_BEGIN REJECT_TWO_OPPOSITE_", direction);
        Mail::sendMail(original, false, selected, PERIOD_H1, "M15_MAIL[H1補正]");
        Print("MAIL_CASE_END REJECT_TWO_OPPOSITE_", direction);
        delete original;
        delete selected;
    }
}

/**
 * 通貨別境界と不正値からの復帰で、初回回数を消費せずENTRYできることを検証する。
 * Factory経由で有効化し、BUY・SELLの絶対距離と保存上限も確認する。
 */
void validateCurrencyDistanceWaitAndRetry() {
    string symbols[] = { "USDJPY", "EURJPY", "EURUSD", "GBPUSD" };
    double limits[] = { 50.0, 50.0, 25.0, 25.0 };
    for (int i = 0; i < ArraySize(symbols); i++) {
        for (int j = 0; j < 2; j++) {
            bool isBuy = j == 0;
            string caseName = "currency distance " + symbols[i] + " buy=" + (string)isBuy;
            ElliotAll *analysis = createAnalysis(isBuy, 1, symbols[i]);
            if (analysis == NULL) {
                assertCondition(caseName + " fixture", false);
                continue;
            }

            MarketContext context(symbols[i], PERIOD_M15);
            SignalCount signalCount(context);
            ExpertAdvisorMTF_3in3 *expertAdvisor = ExpertAdvisorMtf3In3Factory::create(
                context, false,
                Mtf3In3H1Policy::getW1ConfirmationMode(),
                Mtf3In3H1Policy::getDirectionAlignmentMode(),
                Mtf3In3H1Policy::getEma200ConfirmationMode(),
                false, 0.0, 0.0, true, false, false, false, 4, true
            );
            if (expertAdvisor == NULL) {
                assertCondition(caseName + " strategy", false);
                delete analysis;
                continue;
            }

            double sign = 1.0;
            if (!isBuy) {
                sign = -1.0;
            }

            Ema200 *ema200 = GetPointer(analysis.elliotCurrent.oscillator.ema200);
            for (int k = 0; k < 5; k++) {
                ema200.close1 = 1.1;
                ema200.ema200Shift1 = 1.0;
                ema200.closeEma200DiffPips = sign * limits[i];
                if (k == 0) {
                    ema200.closeEma200DiffPips = sign * (limits[i] + 0.000001);
                } else if (k == 1) {
                    ema200.closeEma200DiffPips = EMPTY_VALUE;
                } else if (k == 2) {
                    ema200.close1 = EMPTY_VALUE;
                } else if (k == 3) {
                    ema200.ema200Shift1 = 0.0;
                } else {
                    ema200.closeEma200DiffPips = MathArcsin(2.0);
                }

                expertAdvisor.analyze(analysis, GetPointer(signalCount));
                Mtf3In3AlertResult waiting = expertAdvisor.getAlertResult();
                assertCondition(caseName + " wait " + IntegerToString(k),
                    !waiting.isJudge && !waiting.isEntry && !waiting.isSendMail
                    && !waiting.isAlert && waiting.signalCount == 0);
            }

            ema200.close1 = 1.1;
            ema200.ema200Shift1 = 1.0;
            ema200.closeEma200DiffPips = sign * limits[i];
            expertAdvisor.analyze(analysis, GetPointer(signalCount));
            Mtf3In3AlertResult result = expertAdvisor.getAlertResult();
            assertCondition(caseName + " boundary first ENTRY",
                result.isEntry && result.isAlert && result.signalCount == 1);
            assertCondition(caseName + " saved distance",
                result.closeEma200DiffPips == limits[i]
                && result.maxCloseEma200DiffPips == limits[i] && result.isEma200DistanceWithin);
            expertAdvisor.analyze(analysis, GetPointer(signalCount));
            assertCondition(caseName + " no repeat", !expertAdvisor.isEntry && !expertAdvisor.isAlert);
            delete expertAdvisor;
            delete analysis;
        }
    }
}

/**
 * 方向補正時は採用分析の距離を使い、元分析と混在しないことを検証する。
 */
void validateCorrectedCurrencyDistance() {
    MarketContext context("EURUSD", PERIOD_M15);
    SignalCount signalCount(context);
    ElliotAll *original = createAnalysis(true, 1);
    ElliotAll *selected = createAnalysis(true, 1);
    if (original == NULL || selected == NULL) {
        assertCondition("currency corrected fixture", false);
        delete original;
        delete selected;
        return;
    }

    setDirection(original.getElliot(PERIOD_H1), false);
    original.getElliot(PERIOD_H1).getLatestWave().isUptrend = false;
    selected.getElliot(PERIOD_H1).oscillator.isBuy = false;
    original.elliotCurrent.oscillator.ema200.closeEma200DiffPips = 10.0;
    selected.elliotCurrent.oscillator.ema200.close1 = 1.1;
    selected.elliotCurrent.oscillator.ema200.ema200Shift1 = 1.0;
    selected.elliotCurrent.oscillator.ema200.closeEma200DiffPips = 25.000001;
    M15CorrectionFixtureExpertAdvisor expertAdvisor(
        context, selected, 0.0, 0.0, true, false, true);
    expertAdvisor.analyze(original, GetPointer(signalCount));
    assertCondition("currency corrected selected rejected", !expertAdvisor.isEntry);
    original.elliotCurrent.oscillator.ema200.closeEma200DiffPips = 1000.0;
    selected.elliotCurrent.oscillator.ema200.closeEma200DiffPips = 25.0;
    expertAdvisor.analyze(original, GetPointer(signalCount));
    assertFirstEntry("currency corrected selected restored", expertAdvisor);
    delete original;
    delete selected;
}

/**
 * H1条件にM15確定条件を加えた公開ENTRY経路と送信せずメール生成を検証する。
 */
void OnStart() {
    gFailureCount = 0;
    validateCurrencyDistanceWaitAndRetry();
    validateCorrectedCurrencyDistance();
    validateAcceptedCases();
    validateH1GmmaIgnored();
    validateHigherConditionWhileWaiting();
    validateCorrectionSelection();
    validateH1CorrectionWaitAndRetry();
    validateH1CorrectionWaitAndRetry(true);
    validateSignalIdentity();
    validateFibonacciBoundaryWaitAndRetry();
    validateFibonacciOriginalWaveCases();
    validateFibonacciDisabledTimeFrame();
    validateInvalidFibonacciLimits();
    validateCorrectedFibonacciSelection();
    validateFactoryFibonacciSettings();
    validateNormalPolicyFactory();
    validateUnrestrictedH4Cases();
    validateUnrestrictedH4Unavailable();
    validateNormalPolicyH1Fibonacci();

    ENUM_TIMEFRAMES directionFrames[] = { PERIOD_W1, PERIOD_D1, PERIOD_H4, PERIOD_H1, PERIOD_M15 };
    ENUM_TIMEFRAMES emaFrames[] = { PERIOD_D1, PERIOD_H4, PERIOD_H1, PERIOD_M15 };
    ENUM_TIMEFRAMES entryFrames[] = { PERIOD_H4, PERIOD_H1, PERIOD_M15 };
    ENUM_TIMEFRAMES timingFrames[] = { PERIOD_H1, PERIOD_M15 };
    string waveFaults[] = {
        "WAVE2", "WAVE5_SUB_INDEX", "WAVE5_SUB_LABEL",
        "WAVE5_WITHOUT_WAVE3", "WAVE5_NOT_MOTIVE"
    };
    for (int i = 0; i < 2; i++) {
        bool isBuy = i == 0;
        for (int j = 0; j < ArraySize(directionFrames); j++) {
            validateWaitAndRetry(directionFrames[j], "DIRECTION", isBuy);
        }
        for (int j = 0; j < ArraySize(emaFrames); j++) {
            validateWaitAndRetry(emaFrames[j], "EMA200", isBuy);
        }
        for (int j = 0; j < ArraySize(entryFrames); j++) {
            for (int k = 0; k < ArraySize(waveFaults); k++) {
                validateWaitAndRetry(entryFrames[j], waveFaults[k], isBuy);
            }
        }
        for (int j = 0; j < ArraySize(timingFrames); j++) {
            validateWaitAndRetry(timingFrames[j], "WAVE_DIRECTION", isBuy);
        }
        validateWaitAndRetry(PERIOD_M15, "GMMA_TREND", isBuy);
        validateWaitAndRetry(PERIOD_M15, "GMMA_CROSS", isBuy);
        validateWaitAndRetry(PERIOD_M15, "UNCONFIRMED", isBuy);
        validateWaitAndRetry(PERIOD_M15, "SPREAD", isBuy);
        validateWaitAndRetry(PERIOD_MN1, "MN1_AND_W1_EMA200", isBuy);

        for (int j = 0; j < ArraySize(directionFrames); j++) {
            validateWaitAndRetry(directionFrames[j], "DIRECTION", isBuy, true);
        }

        for (int j = 0; j < ArraySize(emaFrames); j++) {
            validateWaitAndRetry(emaFrames[j], "EMA200", isBuy, true);
        }

        for (int j = 0; j < ArraySize(timingFrames); j++) {
            for (int k = 0; k < ArraySize(waveFaults); k++) {
                validateWaitAndRetry(timingFrames[j], waveFaults[k], isBuy, true);
            }

            validateWaitAndRetry(timingFrames[j], "WAVE_DIRECTION", isBuy, true);
        }

        validateWaitAndRetry(PERIOD_M15, "GMMA_TREND", isBuy, true);
        validateWaitAndRetry(PERIOD_M15, "GMMA_CROSS", isBuy, true);
        validateWaitAndRetry(PERIOD_M15, "UNCONFIRMED", isBuy, true);
    }
    emitMailBodyFixtures();
    if (gFailureCount == 0) {
        Print("ExpertAdvisorMtf3In3M15EntrySmokeTest PASS");
        return;
    }
    PrintFormat("ExpertAdvisorMtf3In3M15EntrySmokeTest FAIL count=%d", gFailureCount);
}

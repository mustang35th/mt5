//+------------------------------------------------------------------+
//|                                  Mtf3In3AlertSnapshotBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_EXPERT_ADVISOR_MTF3_IN3_ALERT_SNAPSHOT_BUILDER_MQH
#define MSTNG_EXPERT_ADVISOR_MTF3_IN3_ALERT_SNAPSHOT_BUILDER_MQH

#include <Mstng\Common\AlertCorrectionTimeFrame.mqh>
#include <Mstng\Common\AlertSaveTiming.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\ExpertAdvisor\Alert\Mtf3In3AlertResult.mqh>
#include <Mstng\ExpertAdvisor\Entry\Mtf3In3H1ElliotStructureDecision.mqh>
#include <Mstng\ExpertAdvisor\Snapshot\ElliotOscillatorSnapshotBuilder.mqh>
#include <Mstng\ExpertAdvisor\Snapshot\ElliotSnapshotValue.mqh>
#include <Mstng\ExpertAdvisor\Snapshot\ElliotTimeFrameSnapshotBuilder.mqh>
#include <Mstng\ExpertAdvisor\Snapshot\Mtf3In3AlertPointSnapshotBuilder.mqh>
#include <Mstng\ExpertAdvisor\Snapshot\Mtf3In3AlertSnapshot.mqh>
#include <Mstng\ExpertAdvisor\Snapshot\Mtf3In3AlertSnapshotHash.mqh>
#include <Mstng\Util\RateUtil.mqh>

/**
 * MTF_3in3アラート時点の分析結果をDB保存用へ変換するクラス。
 */
class Mtf3In3AlertSnapshotBuilder {
public:
    /**
     * 補正のないアラートを生成する既存呼び出し用API。
     *
     * @return 本体・元分析・補正なし情報を生成できた場合true
     */
    static bool build(
        ElliotAll *fromElliotAll,
        Mtf3In3AlertResult &fromResult,
        const string fromRunUid,
        const string fromSource,
        const ulong fromMagicNumber,
        const string fromAlertText,
        Mtf3In3AlertSnapshot &fromSnapshot
    ) {
        return build(
            fromElliotAll, fromResult, fromRunUid, fromSource,
            fromMagicNumber, fromAlertText, fromSnapshot,
            fromElliotAll, PERIOD_CURRENT, fromAlertText
        );
    }

    /**
     * 同じ判定で使用した元分析・採用分析を保存用の値へ固定する。
     *
     * 分析を再実行せず、借用した分析ポインタをSnapshotに保持しない。
     * 元分析のキーと子要素を維持し、補正後の基準点は別の分析基準点として保存する。
     *
     * @param fromElliotAll 元分析
     * @param fromResult 採用分析によるアラート判定結果
     * @param fromRunUid 実行UID
     * @param fromSource 呼び出し元識別子
     * @param fromMagicNumber マジックナンバー
     * @param fromAlertText 既存の元分析表示文言
     * @param fromSnapshot 値として固定する保存先
     * @param fromJudgmentElliotAll 判定に採用した分析
     * @param fromCorrectionTimeFrame M5・M1はH4/H1/M15、H1はD1/H4、M15はD1/H4/H1の補正足。補正なしはPERIOD_CURRENT
     * @param fromJudgmentAlertText 画面と同じ採用分析表示文言
     * @return 整合するスナップショットを生成できた場合true
     */
    static bool build(
        ElliotAll *fromElliotAll,
        Mtf3In3AlertResult &fromResult,
        const string fromRunUid,
        const string fromSource,
        const ulong fromMagicNumber,
        const string fromAlertText,
        Mtf3In3AlertSnapshot &fromSnapshot,
        ElliotAll *fromJudgmentElliotAll,
        const ENUM_TIMEFRAMES fromCorrectionTimeFrame,
        const string fromJudgmentAlertText
    ) {
        fromSnapshot.clear();

        if (!isJudgmentSnapshotValid(
                fromElliotAll, fromJudgmentElliotAll, fromResult,
                fromCorrectionTimeFrame, fromJudgmentAlertText
            ) || !buildOriginal(
                fromElliotAll, fromResult, fromRunUid, fromSource,
                fromMagicNumber, fromAlertText, fromSnapshot
            )) {
            fromSnapshot.clear();
            return false;
        }

        bool isCorrected = fromCorrectionTimeFrame != PERIOD_CURRENT;
        if (isCorrected) {
            ZigZagPoint *correctedReferencePoint =
                fromJudgmentElliotAll.elliotCurrent.getLatestPoint2();
            if (correctedReferencePoint == NULL
                    || !buildTimeFramesAndPoints(
                        fromJudgmentElliotAll, correctedReferencePoint,
                        fromSnapshot.alert.createdAt, fromSnapshot.correctedTimeFrames, fromSnapshot.correctedPoints,
                        alertSaveCorrectedRows
                    ) || !isSignalReferenceValid(
                        correctedReferencePoint, fromSnapshot.correctedPoints
                    )) {
                fromSnapshot.clear();
                return false;
            }
        }

        buildCorrection(
            fromElliotAll, fromJudgmentElliotAll, fromResult,
            fromCorrectionTimeFrame, fromJudgmentAlertText, fromSnapshot
        );
        AlertSaveTiming hashTiming(alertSaveComparisonHash);
        fromSnapshot.correction.comparisonHash = Mtf3In3AlertSnapshotHash::createComparisonHash(fromSnapshot);

        return true;
    }

private:
    /**
     * アラート本体、時間足別分析および最新Waveの全ポイントを生成する。
     *
     * @param fromElliotAll 補正前の全時間足のElliott分析結果
     * @param fromResult MTF_3in3のアラート判定結果
     * @param fromRunUid プログラム実行を識別するUID
     * @param fromSource 呼び出し元識別子
     * @param fromMagicNumber EAのマジックナンバー。インジケーターは0
     * @param fromAlertText アラート表示本文
     * @param fromSnapshot 生成したスナップショットの格納先
     * @return 全項目を生成できた場合true
     */
    static bool buildOriginal(
        ElliotAll *fromElliotAll,
        Mtf3In3AlertResult &fromResult,
        const string fromRunUid,
        const string fromSource,
        const ulong fromMagicNumber,
        const string fromAlertText,
        Mtf3In3AlertSnapshot &fromSnapshot
    ) {
        fromSnapshot.clear();

        if (fromElliotAll == NULL
                || !fromElliotAll.isAnalysisSucceeded
                || fromElliotAll.elliotCurrent == NULL
                || !fromResult.isAlert
                || fromRunUid == ""
                || fromSource == "") {
            return false;
        }

        // 保存時の相場を読み直さず、分析に使用したバー時刻を保持する。
        datetime currentBarTime = fromElliotAll.elliotCurrent.currentOhlcBarTime;

        if (currentBarTime <= 0) {
            return false;
        }

        ZigZagPoint *signalReferencePoint =
            fromElliotAll.elliotCurrent.getLatestPoint2();
        datetime signalReferencePointTime = 0;

        if (signalReferencePoint != NULL) {
            signalReferencePointTime = signalReferencePoint.barTime;
        }

        datetime createdAt = getCreatedAt(fromElliotAll);

        if (!buildAlert(
            fromElliotAll,
            fromResult,
            fromRunUid,
            fromSource,
            fromMagicNumber,
            fromAlertText,
            currentBarTime,
            signalReferencePointTime,
            createdAt,
            fromSnapshot.alert
        )) {
            fromSnapshot.clear();

            return false;
        }

        if (!buildTimeFramesAndPoints(
            fromElliotAll,
            signalReferencePoint,
            createdAt,
            fromSnapshot.timeFrames,
            fromSnapshot.points,
            alertSaveOriginalRows
        ) || !isSignalReferenceValid(
            signalReferencePoint,
            fromSnapshot.points
        )) {
            fromSnapshot.clear();

            return false;
        }

        fromSnapshot.alert.elliotCsvText = measureAnalysisCsv(fromElliotAll, fromSnapshot.timeFrames);
        fromSnapshot.alert.waveSummaryText = buildWaveSummaryText(
            fromSnapshot.timeFrames
        );
        AlertSaveTiming hashTiming(alertSaveSnapshotHash);
        fromSnapshot.alert.snapshotHash = Mtf3In3AlertSnapshotHash::createSnapshotHash(
            fromSnapshot.alert,
            fromSnapshot.timeFrames,
            fromSnapshot.points
        );

        return true;
    }

    /**
     * 元分析と採用分析が同一判定のスナップショットであることを確認する。
     *
     * @return 補正なし、または対象の片足だけを現在足方向へ補正した場合true
     */
    static bool isJudgmentSnapshotValid(
        ElliotAll *fromOriginal,
        ElliotAll *fromJudgment,
        Mtf3In3AlertResult &fromResult,
        const ENUM_TIMEFRAMES fromCorrectionTimeFrame,
        const string fromJudgmentAlertText
    ) {
        if (fromOriginal == NULL || fromJudgment == NULL
                || !fromOriginal.isAnalysisSucceeded || !fromJudgment.isAnalysisSucceeded
                || fromOriginal.elliotCurrent == NULL || fromJudgment.elliotCurrent == NULL
                || !fromResult.isAlert || fromJudgmentAlertText == ""
                || fromOriginal.elliotCurrent.isBuy != fromResult.isBuy
                || fromJudgment.elliotCurrent.isBuy != fromResult.isBuy
                || fromJudgment.elliotCurrent.getLatestPoint() == NULL
                || fromJudgment.elliotCurrent.getLatestPoint().elliotLabel
                    != fromResult.currentElliotLabel) {
            return false;
        }

        if (fromCorrectionTimeFrame == PERIOD_CURRENT) {
            return fromOriginal == fromJudgment;
        }

        ENUM_TIMEFRAMES currentTimeFrame = fromOriginal.marketContext.timeFrame;
        ENUM_TIMEFRAMES second = fromJudgment.secondCorrectionTimeFrame;
        if (second != AlertCorrectionTimeFrame::secondFromText(currentTimeFrame, fromCorrectionTimeFrame, fromJudgmentAlertText)) {
            return false;
        }

        ENUM_TIMEFRAMES upperTimeFrame = PERIOD_H4;
        ENUM_TIMEFRAMES lowerTimeFrame = PERIOD_H1;
        int timeFrameCount = 7;
        if (currentTimeFrame == PERIOD_M1) {
            timeFrameCount = 8;
        } else if (currentTimeFrame == PERIOD_H1 || currentTimeFrame == PERIOD_M15) {
            upperTimeFrame = PERIOD_D1;
            lowerTimeFrame = PERIOD_H4;
            timeFrameCount = 5;
            if (currentTimeFrame == PERIOD_M15) {
                timeFrameCount = 6;
            }
        }

        if ((currentTimeFrame != PERIOD_M1 && currentTimeFrame != PERIOD_M5 && currentTimeFrame != PERIOD_M15
                    && currentTimeFrame != PERIOD_H1)
                || (fromCorrectionTimeFrame != upperTimeFrame && fromCorrectionTimeFrame != lowerTimeFrame
                    && (currentTimeFrame != PERIOD_M15 || fromCorrectionTimeFrame != PERIOD_H1)
                    && (currentTimeFrame != PERIOD_M5
                        || (fromCorrectionTimeFrame != PERIOD_D1 && fromCorrectionTimeFrame != PERIOD_M15))
                    && (currentTimeFrame != PERIOD_M1
                        || (fromCorrectionTimeFrame != PERIOD_D1 && fromCorrectionTimeFrame != PERIOD_M15)))
                || fromOriginal == fromJudgment
                || fromJudgment.marketContext.timeFrame != currentTimeFrame
                || fromOriginal.marketContext.symbolName == ""
                || fromOriginal.marketContext.symbolName != fromJudgment.marketContext.symbolName
                || fromOriginal.tradeTimeInfo.serverTime != fromJudgment.tradeTimeInfo.serverTime
                || fromOriginal.tradeTimeInfo.jstTime != fromJudgment.tradeTimeInfo.jstTime
                || fromOriginal.todayRate.bid != fromJudgment.todayRate.bid
                || fromOriginal.todayRate.ask != fromJudgment.todayRate.ask
                || fromOriginal.getElliot(currentTimeFrame) != fromOriginal.elliotCurrent
                || fromJudgment.getElliot(currentTimeFrame) != fromJudgment.elliotCurrent) {
            return false;
        }

        ENUM_TIMEFRAMES timeFrames[] = {
            PERIOD_MN1, PERIOD_W1, PERIOD_D1, PERIOD_H4,
            PERIOD_H1, PERIOD_M15, PERIOD_M5, PERIOD_M1
        };
        if (fromOriginal.elliotList.Total() != timeFrameCount
                || fromJudgment.elliotList.Total() != timeFrameCount) {
            return false;
        }

        for (int i = 0; i < timeFrameCount; i++) {
            Elliot *original = fromOriginal.getElliot(timeFrames[i]);
            Elliot *judgment = fromJudgment.getElliot(timeFrames[i]);
            if (original == NULL || judgment == NULL || original == judgment
                    || original.marketContext.timeFrame != timeFrames[i]
                    || judgment.marketContext.timeFrame != timeFrames[i]
                    || original.marketContext.symbolName != fromOriginal.marketContext.symbolName
                    || judgment.marketContext.symbolName != fromOriginal.marketContext.symbolName
                    || original.currentOhlcBarTime <= 0
                    || original.currentOhlcBarTime != judgment.currentOhlcBarTime
                    || original.previousOhlcBarTime != judgment.previousOhlcBarTime
                    || original.buySellLabel != getSide(original.isBuy)
                    || judgment.buySellLabel != getSide(judgment.isBuy)
                    || original.getLatestWave() == NULL || original.getLatestPoint() == NULL
                    || judgment.getLatestWave() == NULL || judgment.getLatestPoint() == NULL) {
                return false;
            }

            if (timeFrames[i] == fromCorrectionTimeFrame || timeFrames[i] == second) {
                if (original.isBuy == fromResult.isBuy || judgment.isBuy != fromResult.isBuy) {
                    return false;
                }
            } else if (original.isBuy != judgment.isBuy) {
                return false;
            }

            // M1では補正対象以外のD1・M5・M1も元方向の一致を必須とする。
            if ((timeFrames[i] == upperTimeFrame || timeFrames[i] == lowerTimeFrame
                    || (currentTimeFrame == PERIOD_M15 && timeFrames[i] == PERIOD_H1)
                    || (currentTimeFrame == PERIOD_M5 && timeFrames[i] == PERIOD_M15)
                    || (currentTimeFrame == PERIOD_M1
                        && (timeFrames[i] == PERIOD_D1 || timeFrames[i] == PERIOD_M15
                            || timeFrames[i] == PERIOD_M5 || timeFrames[i] == PERIOD_M1)))
                    && timeFrames[i] != fromCorrectionTimeFrame && timeFrames[i] != second
                    && original.isBuy != fromResult.isBuy) {
                return false;
            }
        }

        return true;
    }

    /**
     * 補正内容と採用SL候補を、分析時の共通レートに基づいて保存する。
     *
     * 約定後にブローカー側で正規化された実SLではない。
     */
    static void buildCorrection(
        ElliotAll *fromOriginal,
        ElliotAll *fromJudgment,
        Mtf3In3AlertResult &fromResult,
        const ENUM_TIMEFRAMES fromCorrectionTimeFrame,
        const string fromJudgmentAlertText,
        Mtf3In3AlertSnapshot &fromSnapshot
    ) {
        ZigZagElliotAlertCorrectionEntity correction;
        ZeroMemory(correction);
        correction.correctionStatus = "NONE";
        correction.selectedAnalysis = "ORIGINAL";
        correction.correctionTimeFrame = (int)fromCorrectionTimeFrame;
        correction.selectedAlertText = normalizeText(fromJudgmentAlertText);
        correction.selectedCurrentElliotLabel = normalizeText(fromResult.currentElliotLabel);
        correction.selectedWaveSummaryText = fromSnapshot.alert.waveSummaryText;
        correction.referencePrice = fromSnapshot.alert.referencePrice;
        correction.selectedStopLoss = fromJudgment.lossCut.lc5;
        correction.isSelectedStopLossAvailable = boolToInteger(
            correction.referencePrice > 0.0 && correction.selectedStopLoss > 0.0
        );
        if (correction.isSelectedStopLossAvailable == 1) {
            correction.selectedRiskPips = RateUtil::getDiffPips(
                correction.referencePrice, correction.selectedStopLoss,
                fromOriginal.marketContext
            );
        }
        correction.originalLc0 = fromOriginal.lossCut.lc0;
        correction.originalLc5 = fromOriginal.lossCut.lc5;
        correction.originalLc10 = fromOriginal.lossCut.lc10;
        correction.originalLc15 = fromOriginal.lossCut.lc15;
        correction.originalLossCutDiffPips = fromOriginal.lossCut.diff;
        correction.originalLossCutDiffJpy = fromOriginal.lossCut.diffJpy;
        correction.originalAnalysisText = analysisText(fromOriginal);
        correction.createdAt = fromSnapshot.alert.createdAt;
        correction.createdAtText = fromSnapshot.alert.createdAtText;
        if (fromCorrectionTimeFrame != PERIOD_CURRENT) {
            correction.correctionStatus = "APPLIED";
            correction.selectedAnalysis = "CORRECTED";
            correction.originalDirection = getSide(fromOriginal.getElliot(fromCorrectionTimeFrame).isBuy);
            correction.correctedDirection = getSide(fromJudgment.getElliot(fromCorrectionTimeFrame).isBuy);
            correction.selectedWaveSummaryText = buildWaveSummaryText(fromSnapshot.correctedTimeFrames);
            correction.correctedLc0 = fromJudgment.lossCut.lc0;
            correction.correctedLc5 = fromJudgment.lossCut.lc5;
            correction.correctedLc10 = fromJudgment.lossCut.lc10;
            correction.correctedLc15 = fromJudgment.lossCut.lc15;
            correction.correctedLossCutDiffPips = fromJudgment.lossCut.diff;
            correction.correctedLossCutDiffJpy = fromJudgment.lossCut.diffJpy;
            correction.correctedReferencePointTime = fromJudgment.elliotCurrent.getLatestPoint2().barTime;
            correction.correctedAnalysisText = analysisText(fromJudgment);
            correction.correctedElliotCsvText = measureAnalysisCsv(fromJudgment, fromSnapshot.correctedTimeFrames);
        }

        fromSnapshot.correction = correction;
    }

    /**
     * アラート本体を生成する。
     *
     * @param fromElliotAll Elliott分析結果
     * @param fromResult アラート判定結果
     * @param fromRunUid 実行UID
     * @param fromSource 呼び出し元識別子
     * @param fromMagicNumber マジックナンバー
     * @param fromAlertText アラート表示本文
     * @param fromCurrentBarTime 現在バー開始時刻
     * @param fromSignalReferencePointTime シグナル基準ポイント時刻
     * @param fromCreatedAt レコード生成時刻
     * @param fromEntity 生成先
     * @return 生成できた場合true
     */
    static bool buildAlert(
        ElliotAll *fromElliotAll,
        Mtf3In3AlertResult &fromResult,
        const string fromRunUid,
        const string fromSource,
        const ulong fromMagicNumber,
        const string fromAlertText,
        const datetime fromCurrentBarTime,
        const datetime fromSignalReferencePointTime,
        const datetime fromCreatedAt,
        ZigZagElliotAlertEntity &fromEntity
    ) {
        ZeroMemory(fromEntity);

        CurrencyStrengthExecutionInfo executionInfo =
            fromElliotAll.currencyStrengthExecutionInfo;
        Mtf3In3H1ElliotStructureDecision structureDecision;
        Mtf3In3H1ElliotStructureResult structureResult;
        structureDecision.evaluate(fromElliotAll, structureResult);

        fillBasicInfo(fromElliotAll, fromResult.isBuy, fromRunUid, fromMagicNumber,
            fromCurrentBarTime, fromSignalReferencePointTime, fromEntity);
        fillEntryResult(fromResult, fromEntity);
        fillDirectionConfirmation(fromResult, structureResult, fromEntity);
        fillCurrencyStrength(fromElliotAll, executionInfo, fromEntity);
        fillRiskInfo(fromElliotAll, fromResult.isBuy, fromEntity);
        fillAlertMessage(fromElliotAll, fromResult, executionInfo, fromAlertText, fromEntity);

        fromEntity.createdAt = fromCreatedAt;
        fromEntity.createdAtText = formatDateTime(fromCreatedAt);

        return true;
    }

    /**
     * 識別子・時刻・銘柄と売買方向を設定する。
     */
    static void fillBasicInfo(
        ElliotAll *fromElliotAll,
        const bool fromIsBuy,
        const string fromRunUid,
        const ulong fromMagicNumber,
        const datetime fromCurrentBarTime,
        const datetime fromSignalReferencePointTime,
        ZigZagElliotAlertEntity &fromEntity
    ) {
        string side = getSide(fromIsBuy);
        string marketSignalKey = createMarketSignalKey(
            fromElliotAll.marketContext,
            fromCurrentBarTime,
            fromSignalReferencePointTime,
            side
        );

        fromEntity.id = 0;
        fromEntity.runId = 0;
        fromEntity.eventUid = fromRunUid + "|" + marketSignalKey;
        fromEntity.marketSignalKey = marketSignalKey;
        fromEntity.snapshotHash = "";
        fromEntity.serverTime = fromElliotAll.tradeTimeInfo.serverTime;
        fromEntity.serverTimeText = formatDateTime(fromEntity.serverTime);
        fromEntity.jstTime = fromElliotAll.tradeTimeInfo.jstTime;
        fromEntity.jstTimeText = formatDateTime(fromEntity.jstTime);
        fromEntity.currentBarTime = fromCurrentBarTime;
        fromEntity.currentBarTimeText = formatDateTime(
            fromCurrentBarTime
        );
        fromEntity.signalReferencePointTime =
            fromSignalReferencePointTime;
        fromEntity.signalReferencePointTimeText = formatDateTime(
            fromSignalReferencePointTime
        );
        fromEntity.symbolName = normalizeText(
            fromElliotAll.marketContext.symbolName
        );
        fromEntity.timeFrame = (int)fromElliotAll.marketContext.timeFrame;
        fromEntity.timeFrameText = normalizeText(
            fromElliotAll.marketContext.timeFrameLabel
        );
        fromEntity.magicNumber = StringFormat("%I64u", fromMagicNumber);
        fromEntity.strategy = "MTF_3in3";
        fromEntity.side = side;
    }

    /**
     * エントリー判定とEMA200乖離の結果を設定する。
     */
    static void fillEntryResult(
        Mtf3In3AlertResult &fromResult,
        ZigZagElliotAlertEntity &fromEntity
    ) {
        fromEntity.isJudge = boolToInteger(fromResult.isJudge);
        fromEntity.signalCount = fromResult.signalCount;
        fromEntity.entryCount = fromResult.entryCount;
        fromEntity.isEntryCountMatch = boolToInteger(
            fromResult.isEntryCountMatch
        );
        fromEntity.isEntryEvaluated = boolToInteger(
            fromResult.isEntryEvaluated
        );
        fromEntity.isAlert = boolToInteger(fromResult.isAlert);
        fromEntity.isEntry = boolToInteger(fromResult.isEntry);
        fromEntity.entryResult = normalizeText(fromResult.entryResult);
        fromEntity.isSendMail = boolToInteger(fromResult.isSendMail);
        fromEntity.currentElliotLabel = normalizeText(
            fromResult.currentElliotLabel
        );
        fromEntity.isEntryWave = boolToInteger(fromResult.isEntryWave);
        fromEntity.closeEma200DiffPips =
            fromResult.closeEma200DiffPips;
        fromEntity.maxCloseEma200DiffPips =
            fromResult.maxCloseEma200DiffPips;
        fromEntity.isEma200DistanceWithin = boolToInteger(
            fromResult.isEma200DistanceWithin
        );
    }

    /**
     * 週足確認・H1方向整合とH1構造の評価結果を設定する。
     */
    static void fillDirectionConfirmation(
        Mtf3In3AlertResult &fromResult,
        Mtf3In3H1ElliotStructureResult &fromStructureResult,
        ZigZagElliotAlertEntity &fromEntity
    ) {
        fromEntity.w1ConfirmationMode = normalizeText(
            fromResult.w1ConfirmationMode
        );
        fromEntity.w1ConfirmationState = normalizeText(
            fromResult.w1ConfirmationState
        );
        fromEntity.isW1ConfirmationAvailable = boolToInteger(
            fromResult.isW1ConfirmationAvailable
        );
        fromEntity.isW1ConfirmationValid = boolToInteger(
            fromResult.isW1ConfirmationValid
        );
        fromEntity.isW1DirectionMatched = boolToInteger(
            fromResult.isW1DirectionMatched
        );
        fromEntity.w1Ema200Direction = normalizeText(
            fromResult.w1Ema200Direction
        );
        fromEntity.isW1Ema200Matched = boolToInteger(
            fromResult.isW1Ema200Matched
        );
        fromEntity.isW1ConfirmationPassed = boolToInteger(
            fromResult.isW1ConfirmationPassed
        );
        fromEntity.h1DirectionAlignmentMode = normalizeText(
            fromResult.h1DirectionAlignmentMode
        );
        fromEntity.h1DirectionAlignmentState = normalizeText(
            fromResult.h1DirectionAlignmentState
        );
        fromEntity.isH1DirectionAlignmentAvailable = boolToInteger(
            fromResult.isH1DirectionAlignmentAvailable
        );
        fromEntity.isH1DirectionAlignmentValid = boolToInteger(
            fromResult.isH1DirectionAlignmentValid
        );
        fromEntity.h1DirectionAlignmentDirection = normalizeText(
            fromResult.h1DirectionAlignmentDirection
        );
        fromEntity.isH1Mn1DirectionMatched = boolToInteger(
            fromResult.isH1Mn1DirectionMatched
        );
        fromEntity.isH1W1DirectionMatched = boolToInteger(
            fromResult.isH1W1DirectionMatched
        );
        fromEntity.isH1DirectionAlignmentPassed = boolToInteger(
            fromResult.isH1DirectionAlignmentPassed
        );

        fromEntity.h1StructureRank = normalizeText(
            fromStructureResult.getRankLabel()
        );
        fromEntity.isH1StructureValid = boolToInteger(
            fromStructureResult.isStructureValid
        );
        fromEntity.isH1StructureLate = boolToInteger(
            fromStructureResult.isLate
        );
        fromEntity.isH1DirectionException = boolToInteger(
            fromStructureResult.isDirectionException
        );
    }

    /**
     * 判定に使用した通貨強弱の取得状態と順位を設定する。
     */
    static void fillCurrencyStrength(
        ElliotAll *fromElliotAll,
        CurrencyStrengthExecutionInfo &fromExecutionInfo,
        ZigZagElliotAlertEntity &fromEntity
    ) {
        CurrencyStrengthPairRankInfo pairRankInfo =
            fromExecutionInfo.pairRankInfo;

        fromEntity.isCurrencyStrengthEnabled = boolToInteger(
            fromElliotAll.isCurrencyStrengthEntryFilterEnabled
        );
        fromEntity.currencyStrengthStatus = (int)fromExecutionInfo.status;
        fromEntity.isCurrencyStrengthAvailable = boolToInteger(
            fromExecutionInfo.isAvailable()
        );
        fromEntity.currencyStrengthCalculationVersion = normalizeText(
            fromExecutionInfo.calculationVersion
        );
        fromEntity.currencyStrengthRunId = pairRankInfo.runId;
        fromEntity.currencyStrengthSourceMode = normalizeText(
            fromExecutionInfo.sourceMode
        );
        fromEntity.currencyStrengthTargetM5BarTime =
            fromExecutionInfo.targetM5BarTime;
        fromEntity.currencyStrengthM5BarTime = pairRankInfo.m5BarTime;
        fromEntity.baseCurrency = normalizeText(pairRankInfo.baseCurrency);
        fromEntity.baseLongMediumRank =
            pairRankInfo.baseLongMediumTermAverageRank;
        fromEntity.baseMediumShortRank =
            pairRankInfo.baseMediumShortTermAverageRank;
        fromEntity.quoteCurrency = normalizeText(
            pairRankInfo.quoteCurrency
        );
        fromEntity.quoteLongMediumRank =
            pairRankInfo.quoteLongMediumTermAverageRank;
        fromEntity.quoteMediumShortRank =
            pairRankInfo.quoteMediumShortTermAverageRank;
        fromEntity.longMediumRankDifference =
            fromExecutionInfo.getLongMediumRankDifference();
        fromEntity.mediumShortRankDifference =
            fromExecutionInfo.getMediumShortRankDifference();
    }

    /**
     * 売買方向別の基準価格と損切りまでの値幅を設定する。
     */
    static void fillRiskInfo(
        ElliotAll *fromElliotAll,
        const bool fromIsBuy,
        ZigZagElliotAlertEntity &fromEntity
    ) {
        double referencePrice = fromElliotAll.todayRate.bid;

        if (fromIsBuy) {
            referencePrice = fromElliotAll.todayRate.ask;
        }

        double stopLoss = fromElliotAll.lossCut.lc5;
        bool isStopLossAvailable = referencePrice > 0.0
            && stopLoss > 0.0;
        double riskPips = 0.0;

        if (isStopLossAvailable) {
            riskPips = RateUtil::getDiffPips(
                referencePrice,
                stopLoss,
                fromElliotAll.marketContext
            );
        }

        fromEntity.spreadPips = fromElliotAll.todayRate.spread;
        fromEntity.referencePrice = referencePrice;
        fromEntity.isStopLossAvailable = boolToInteger(
            isStopLossAvailable
        );
        fromEntity.stopLoss = stopLoss;
        fromEntity.riskPips = riskPips;
    }

    /**
     * 元分析と補正後の分析本文の生成時間を記録する。
     */
    static string analysisText(ElliotAll *fromAnalysis) {
        AlertSaveTiming textTiming(alertSaveAnalysisText);

        return normalizeText(fromAnalysis.getText());
    }

    /**
     * アラートの件名・通貨強弱を含む本文を設定する。
     */
    static void fillAlertMessage(
        ElliotAll *fromElliotAll,
        Mtf3In3AlertResult &fromResult,
        CurrencyStrengthExecutionInfo &fromExecutionInfo,
        const string fromAlertText,
        ZigZagElliotAlertEntity &fromEntity
    ) {
        fromEntity.alertTitle = normalizeText(fromElliotAll.mailTitile);
        fromEntity.alertText = normalizeText(fromAlertText);
        if (fromExecutionInfo.longMediumGapDirectionFilterEnabled) {
            fromEntity.alertText += "\n\n" + fromExecutionInfo.longMediumGapDirection.getTooltip();
            if (fromResult.isEntry && fromElliotAll.marketContext.timeFrame == PERIOD_M1
                    && fromElliotAll.isCurrencyStrengthEntryFilterEnabled
                    && fromExecutionInfo.isM1LongMediumPullbackApplied(fromResult.isBuy)) {
                fromEntity.alertText += "\n" + fromExecutionInfo.longMediumGapDirection.getM1LongMediumPullbackText();
            }
        }

        if (fromExecutionInfo.mediumShortGapDirectionFilterEnabled) {
            fromEntity.alertText += "\n\n" + fromExecutionInfo.mediumShortGapDirection.getTooltip(false);
        }

        fromEntity.waveSummaryText = "";
    }

    /**
     * 元分析・補正後ともに全時間足のCSV組み立て時間を計測する。
     */
    static string measureAnalysisCsv(ElliotAll *fromAnalysis, const ZigZagElliotAlertTimeFrameEntity &fromRows[]) {
        AlertSaveTiming csvTiming(alertSaveBuildCsv);

        return buildAnalysisCsv(fromAnalysis, fromRows);
    }

    /**
     * getCsv(true)と同じ上位足順に生成済みの明細を連結する。
     */
    static string buildAnalysisCsv(ElliotAll *fromAnalysis, const ZigZagElliotAlertTimeFrameEntity &fromRows[]) {
        string csv = fromAnalysis.getCsvPrefix(true);
        int count = ArraySize(fromRows);
        for (int i = 0; i < count; i++) {
            csv += fromRows[i].rawCsvText;
        }

        return normalizeText(csv);
    }

    /**
     * 時間足のCSV生成から明細への格納までを計測する。
     */
    static void fillTimeFrameCsv(Elliot *fromElliot, ZigZagElliotAlertTimeFrameEntity &fromEntity) {
        AlertSaveTiming csvTiming(alertSaveBuildCsv);
        fromEntity.rawCsvText = normalizeText(fromElliot.getCsv(true));
    }

    /**
     * 全時間足と各時間足の最新Waveポイントを生成する。
     *
     * @param fromElliotAll Elliott分析結果
     * @param fromSignalReferencePoint シグナル基準ポイント
     * @param fromCreatedAt レコード生成時刻
     * @param fromTimeFrames 時間足の生成先
     * @param fromPoints ポイントの生成先
     * @param fromPart 元分析と補正後を分けて計測する区間（ポイント・CSV生成を含む）
     * @return 全時間足を生成できた場合true
     */
    static bool buildTimeFramesAndPoints(
        ElliotAll *fromElliotAll,
        ZigZagPoint *fromSignalReferencePoint,
        const datetime fromCreatedAt,
        ZigZagElliotAlertTimeFrameEntity &fromTimeFrames[],
        ZigZagElliotAlertPointEntity &fromPoints[],
        const ENUM_ALERT_SAVE_PART fromPart
    ) {
        AlertSaveTiming rowTiming(fromPart);
        int timeFrameCount = fromElliotAll.elliotList.Total();

        if (timeFrameCount <= 0
                || ArrayResize(
                    fromTimeFrames,
                    timeFrameCount
                ) != timeFrameCount) {
            return false;
        }

        int timeFrameOrder = 0;

        for (int i = timeFrameCount - 1; i >= 0; i--) {
            Elliot *elliot = fromElliotAll.elliotList.At(i);

            if (elliot == NULL) {
                return false;
            }

            Wave *latestWave = elliot.getLatestWave();
            ZigZagPoint *latestPoint = elliot.getLatestPoint();

            if (latestWave == NULL || latestPoint == NULL) {
                return false;
            }

            if (!buildTimeFrame(
                elliot,
                latestWave,
                latestPoint,
                timeFrameOrder,
                fromElliotAll.marketContext.timeFrame,
                fromCreatedAt,
                fromTimeFrames[timeFrameOrder]
            )) {
                return false;
            }

            AlertSaveTiming pointTiming(alertSaveBuildPoints);
            if (!Mtf3In3AlertPointSnapshotBuilder::appendPoints(
                elliot,
                latestWave,
                fromSignalReferencePoint,
                fromElliotAll.marketContext.timeFrame,
                fromCreatedAt,
                fromPoints
            )) {
                return false;
            }

            timeFrameOrder++;
        }

        return true;
    }

    /**
     * 1時間足分のElliott分析を生成する。
     *
     * @param fromElliot 対象時間足のElliott分析
     * @param fromLatestWave 最新Wave
     * @param fromLatestPoint 最新ポイント
     * @param fromTimeFrameOrder 上位足からの表示順
     * @param fromCurrentTimeFrame アラートの現在時間足
     * @param fromCreatedAt レコード生成時刻
     * @param fromEntity 生成先
     * @return 生成できた場合true
     */
    static bool buildTimeFrame(
        Elliot *fromElliot,
        Wave *fromLatestWave,
        ZigZagPoint *fromLatestPoint,
        const int fromTimeFrameOrder,
        const ENUM_TIMEFRAMES fromCurrentTimeFrame,
        const datetime fromCreatedAt,
        ZigZagElliotAlertTimeFrameEntity &fromEntity
    ) {
        ZeroMemory(fromEntity);

        fromEntity.id = 0;
        fromEntity.alertId = 0;
        fromEntity.isCurrentTimeFrame = boolToInteger(
            fromElliot.marketContext.timeFrame == fromCurrentTimeFrame
        );

        ElliotTimeFrameSnapshotBuilder::fillWave(fromElliot, fromLatestWave, fromLatestPoint,
            fromTimeFrameOrder, true, fromEntity);

        ElliotOscillatorSnapshotBuilder::fillPrices(fromElliot, fromEntity);
        ElliotTimeFrameSnapshotBuilder::fillFibonacci(fromElliot, fromEntity);
        ElliotOscillatorSnapshotBuilder::fillOscillator(&(fromElliot.oscillator), true, fromEntity);
        fillTimeFrameCsv(fromElliot, fromEntity);
        fromEntity.createdAt = fromCreatedAt;
        fromEntity.createdAtText = formatDateTime(fromCreatedAt);

        return fromEntity.pointCount > 0;
    }

    /**
     * シグナル基準ポイントの保存件数を確認する。
     *
     * @param fromSignalReferencePoint シグナル基準ポイント
     * @param fromEntities 最新Waveポイント一覧
     * @return 基準ポイントの有無と保存件数が一致する場合true
     */
    static bool isSignalReferenceValid(
        ZigZagPoint *fromSignalReferencePoint,
        ZigZagElliotAlertPointEntity &fromEntities[]
    ) {
        int expectedCount = 0;

        if (fromSignalReferencePoint != NULL) {
            expectedCount = 1;
        }

        int actualCount = 0;

        for (int i = 0; i < ArraySize(fromEntities); i++) {
            if (fromEntities[i].isSignalReference == 1) {
                actualCount++;
            }
        }

        return actualCount == expectedCount;
    }

    /**
     * DB保存時刻を取得する。
     *
     * @param fromElliotAll Elliott分析結果
     * @return 利用可能な実行時刻。取得できない場合0
     */
    static datetime getCreatedAt(ElliotAll *fromElliotAll) {
        datetime createdAt = TimeCurrent();

        if (createdAt <= 0) {
            createdAt = fromElliotAll.tradeTimeInfo.serverTime;
        }

        if (createdAt <= 0) {
            createdAt = TimeLocal();
        }

        return createdAt;
    }

    /**
     * 実行間で共通となる市場シグナルキーを生成する。
     *
     * @param fromMarketContext 市場コンテキスト
     * @param fromCurrentBarTime 現在バー開始時刻
     * @param fromSignalReferencePointTime シグナル基準ポイント時刻
     * @param fromSide 売買方向
     * @return 市場シグナルキー
     */
    static string createMarketSignalKey(
        MarketContext &fromMarketContext,
        const datetime fromCurrentBarTime,
        const datetime fromSignalReferencePointTime,
        const string fromSide
    ) {
        return StringFormat(
            "%s|%s|%d|%I64d|%I64d|MTF_3in3|%s",
            AccountInfoString(ACCOUNT_SERVER),
            fromMarketContext.symbolName,
            (int)fromMarketContext.timeFrame,
            (long)fromCurrentBarTime,
            (long)fromSignalReferencePointTime,
            fromSide
        );
    }

    /**
     * 時間足別の波動概要を上位足から連結する。
     *
     * @param fromEntities 時間足別分析一覧
     * @return 波動概要
     */
    static string buildWaveSummaryText(
        ZigZagElliotAlertTimeFrameEntity &fromEntities[]
    ) {
        string summary = "";
        int total = ArraySize(fromEntities);

        for (int i = 0; i < total; i++) {
            if (summary != "") {
                summary += " | ";
            }

            summary += StringFormat(
                "%s:%s:%s:%s:%s:%s",
                fromEntities[i].timeFrameText,
                fromEntities[i].buySellLabel,
                getWaveTypeText(fromEntities[i].isWaveMotive),
                getWaveDirectionText(fromEntities[i].isWaveUptrend),
                fromEntities[i].latestElliotLabel,
                getConfirmedText(fromEntities[i].isWaveConfirmed)
            );
        }

        return summary;
    }

    /**
     * datetimeをDB確認用文字列へ変換する。
     *
     * @param fromDateTime 変換対象日時
     * @return 日時文字列。未設定の場合は空文字列
     */
    static string formatDateTime(const datetime fromDateTime) {
        return ElliotSnapshotValue::formatDateTime(fromDateTime);
    }

    /**
     * DB保存用文字列のNULLを空文字列へ変換する。
     *
     * @param fromText 対象文字列
     * @return NULLの場合は空文字列、それ以外は元の文字列
     */
    static string normalizeText(const string fromText) {
        return ElliotSnapshotValue::normalizeText(fromText);
    }

    /**
     * bool値をDB保存用整数へ変換する。
     *
     * @param fromValue 変換対象値
     * @return trueの場合1、falseの場合0
     */
    static int boolToInteger(const bool fromValue) {
        return ElliotSnapshotValue::boolToInteger(fromValue);
    }

    /**
     * 売買方向文字列を取得する。
     *
     * @param fromIsBuy BUYの場合true
     * @return BUYまたはSELL
     */
    static string getSide(const bool fromIsBuy) {
        if (fromIsBuy) {
            return "BUY";
        }

        return "SELL";
    }

    /**
     * Wave種別を取得する。
     *
     * @param fromIsMotive 推進波の場合1
     * @return MOTIVEまたはCORRECTIVE
     */
    static string getWaveTypeText(const int fromIsMotive) {
        if (fromIsMotive == 1) {
            return "MOTIVE";
        }

        return "CORRECTIVE";
    }

    /**
     * Wave方向を取得する。
     *
     * @param fromIsUptrend 上昇方向の場合1
     * @return UPまたはDOWN
     */
    static string getWaveDirectionText(const int fromIsUptrend) {
        if (fromIsUptrend == 1) {
            return "UP";
        }

        return "DOWN";
    }

    /**
     * Wave確定状態を取得する。
     *
     * @param fromIsConfirmed 確定済みの場合1
     * @return CONFIRMEDまたはUNCONFIRMED
     */
    static string getConfirmedText(const int fromIsConfirmed) {
        if (fromIsConfirmed == 1) {
            return "CONFIRMED";
        }

        return "UNCONFIRMED";
    }
};

#endif // MSTNG_EXPERT_ADVISOR_MTF3_IN3_ALERT_SNAPSHOT_BUILDER_MQH

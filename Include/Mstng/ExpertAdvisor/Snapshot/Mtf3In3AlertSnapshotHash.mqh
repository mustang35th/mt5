//+------------------------------------------------------------------+
//|                                     Mtf3In3AlertSnapshotHash.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_MTF3_IN3_ALERT_SNAPSHOT_HASH_MQH
#define MSTNG_MTF3_IN3_ALERT_SNAPSHOT_HASH_MQH

#include <Mstng\ExpertAdvisor\Snapshot\Mtf3In3AlertSnapshot.mqh>

/**
 * 保存内容の比較用に、入力順に計算した2つの値を保持する。
 */
class Mtf3In3AlertHashState {
public:
    /**
     * スナップショット単位で計算を開始する。
     */
    Mtf3In3AlertHashState() {
        this.hash1 = 2166136261;
        this.hash2 = 5381;
    }

    /**
     * 行境界に区切りを追加せず、前の行の計算結果を引き継ぐ。
     */
    void update(const string fromText) {
        int length = StringLen(fromText);

        for (int i = 0; i < length; i++) {
            uint character = (uint)StringGetCharacter(fromText, i);
            this.hash1 = (this.hash1 ^ character) * 16777619;
            this.hash2 = ((this.hash2 << 5) + this.hash2) ^ character;
        }
    }

    /**
     * 保存用の16桁の文字列を返す。
     */
    string result() const {
        return StringFormat("%08X%08X", this.hash1, this.hash2);
    }

private:
    /** 乗算前に文字を反映する累積値 */
    uint hash1;

    /** シフト加算後に文字を反映する累積値 */
    uint hash2;
};

/**
 * アラート保存時のスナップショットと補正前後の比較用ハッシュを既存の項目順で生成する。
 */
class Mtf3In3AlertSnapshotHash {
public:
    /**
     * アラート内容の安定ハッシュを生成する。
     *
     * @param fromEntity アラート本体
     * @param fromTimeFrameEntities 時間足別分析一覧
     * @param fromPointEntities 最新Waveポイント一覧
     * @return 16進16桁のハッシュ
     */
    static string createSnapshotHash(
        ZigZagElliotAlertEntity &fromEntity,
        ZigZagElliotAlertTimeFrameEntity &fromTimeFrameEntities[],
        ZigZagElliotAlertPointEntity &fromPointEntities[]
    ) {
        string sourceText = fromEntity.marketSignalKey;
        sourceText += "|" + fromEntity.entryResult;
        sourceText += "|" + IntegerToString(fromEntity.signalCount);
        sourceText += "|" + IntegerToString(fromEntity.entryCount);
        sourceText += "|" + IntegerToString(fromEntity.isEntry);
        sourceText += "|" + StringFormat(
            "%I64d",
            fromEntity.currencyStrengthRunId
        );
        sourceText += "|" + DoubleToString(fromEntity.referencePrice, 8);
        sourceText += "|" + DoubleToString(fromEntity.stopLoss, 8);
        sourceText += "|" + fromEntity.h1StructureRank;
        sourceText += "|" + fromEntity.w1ConfirmationMode;
        sourceText += "|" + fromEntity.w1ConfirmationState;
        sourceText += "|" + IntegerToString(
            fromEntity.isW1ConfirmationAvailable
        );
        sourceText += "|" + IntegerToString(
            fromEntity.isW1ConfirmationValid
        );
        sourceText += "|" + IntegerToString(
            fromEntity.isW1DirectionMatched
        );
        sourceText += "|" + fromEntity.w1Ema200Direction;
        sourceText += "|" + IntegerToString(
            fromEntity.isW1Ema200Matched
        );
        sourceText += "|" + IntegerToString(
            fromEntity.isW1ConfirmationPassed
        );
        sourceText += "|" + fromEntity.h1DirectionAlignmentMode;
        sourceText += "|" + fromEntity.h1DirectionAlignmentState;
        sourceText += "|" + IntegerToString(
            fromEntity.isH1DirectionAlignmentAvailable
        );
        sourceText += "|" + IntegerToString(
            fromEntity.isH1DirectionAlignmentValid
        );
        sourceText += "|" + fromEntity.h1DirectionAlignmentDirection;
        sourceText += "|" + IntegerToString(
            fromEntity.isH1Mn1DirectionMatched
        );
        sourceText += "|" + IntegerToString(
            fromEntity.isH1W1DirectionMatched
        );
        sourceText += "|" + IntegerToString(
            fromEntity.isH1DirectionAlignmentPassed
        );
        sourceText += "|" + fromEntity.waveSummaryText;
        sourceText += "|" + fromEntity.elliotCsvText;
        sourceText += "|" + fromEntity.alertText;

        for (int i = 0; i < ArraySize(fromTimeFrameEntities); i++) {
            sourceText += "|TF:";
            sourceText += IntegerToString(
                fromTimeFrameEntities[i].timeFrame
            );
            sourceText += ":" + IntegerToString(
                fromTimeFrameEntities[i].timeFrameOrder
            );
            sourceText += ":" + fromTimeFrameEntities[i].rawCsvText;
            appendPriceMovementHashValues(fromTimeFrameEntities[i], sourceText);
            appendParentWaveHashValues(fromTimeFrameEntities[i], sourceText);
        }

        for (int i = 0; i < ArraySize(fromPointEntities); i++) {
            sourceText += "|POINT:";
            sourceText += IntegerToString(fromPointEntities[i].timeFrame);
            sourceText += ":" + IntegerToString(
                fromPointEntities[i].pointOrder
            );
            sourceText += ":" + StringFormat(
                "%I64d",
                (long)fromPointEntities[i].barTime
            );
            sourceText += ":" + StringFormat(
                "%I64d",
                (long)fromPointEntities[i].barTimeNext
            );
            sourceText += ":" + DoubleToString(
                fromPointEntities[i].rate,
                8
            );
            sourceText += ":" + DoubleToString(
                fromPointEntities[i].pipsDiff,
                8
            );
            sourceText += ":" + DoubleToString(
                fromPointEntities[i].fibonacciPercent,
                8
            );
            sourceText += ":" + DoubleToString(
                fromPointEntities[i].fibonacciExpansionPercent,
                8
            );
            sourceText += ":" + IntegerToString(
                fromPointEntities[i].elliotIndex
            );
            sourceText += ":" + fromPointEntities[i].elliotLabel;
            sourceText += ":" + IntegerToString(
                fromPointEntities[i].subElliotIndex
            );
            sourceText += ":" + fromPointEntities[i].subElliotLabel;
            sourceText += ":" + IntegerToString(
                fromPointEntities[i].orgElliotIndex
            );
            sourceText += ":" + fromPointEntities[i].orgElliotLabel;
            sourceText += ":" + IntegerToString(
                fromPointEntities[i].isAddedPoint
            );
            sourceText += ":" + IntegerToString(
                fromPointEntities[i].isCorrect
            );
        }

        return hashText(sourceText);
    }

    /**
     * 比較情報と前後の全分析値から安定ハッシュを生成する。
     *
     * DB採番値と保存時刻を除き、値が同じ再試行は同じハッシュにする。
     */
    static string createComparisonHash(Mtf3In3AlertSnapshot &fromSnapshot) {
        // 連結済みの長い文字列を繰り返しコピーせず、従来の順序で行ごとに更新する。
        Mtf3In3AlertHashState state;
        string sourceText = fromSnapshot.alert.snapshotHash;
        appendCorrectionHashValues(fromSnapshot.correction, sourceText);
        state.update(sourceText);

        for (int i = 0; i < ArraySize(fromSnapshot.timeFrames); i++) {
            sourceText = "";
            appendTimeFrameHashValues(fromSnapshot.timeFrames[i], sourceText);
            state.update(sourceText);
        }

        for (int i = 0; i < ArraySize(fromSnapshot.points); i++) {
            sourceText = "";
            appendPointHashValues(fromSnapshot.points[i], sourceText);
            state.update(sourceText);
        }

        sourceText = "";
        appendHashValue("CORRECTED", sourceText);
        state.update(sourceText);

        for (int i = 0; i < ArraySize(fromSnapshot.correctedTimeFrames); i++) {
            sourceText = "";
            appendTimeFrameHashValues(fromSnapshot.correctedTimeFrames[i], sourceText);
            state.update(sourceText);
        }

        for (int i = 0; i < ArraySize(fromSnapshot.correctedPoints); i++) {
            sourceText = "";
            appendPointHashValues(fromSnapshot.correctedPoints[i], sourceText);
            state.update(sourceText);
        }

        return state.result();
    }

private:
    /**
     * 保存内容を再読込時に比較するための安定ハッシュを計算する。
     *
     * @return 16進16桁の内容ハッシュ（暗号学的用途ではない）
     */
    static string hashText(const string fromText) {
        Mtf3In3AlertHashState state;
        state.update(fromText);

        return state.result();
    }

    /**
     * 区切り文字を含む値も区別できるよう、文字数と値を連結する。
     */
    static void appendHashValue(const string fromValue, string &fromText) {
        fromText += "|" + IntegerToString(StringLen(fromValue)) + ":" + fromValue;
    }

    /**
     * 補正情報の値を比較ハッシュの入力へ連結する。
     */
    static void appendCorrectionHashValues(
        ZigZagElliotAlertCorrectionEntity &fromEntity,
        string &fromText
    ) {
        appendHashValue(fromEntity.correctionStatus, fromText);
        appendHashValue(IntegerToString((long)fromEntity.correctionTimeFrame), fromText);
        appendHashValue(fromEntity.originalDirection, fromText);
        appendHashValue(fromEntity.correctedDirection, fromText);
        appendHashValue(fromEntity.selectedAnalysis, fromText);
        appendHashValue(fromEntity.selectedAlertText, fromText);
        appendHashValue(fromEntity.selectedCurrentElliotLabel, fromText);
        appendHashValue(fromEntity.selectedWaveSummaryText, fromText);
        appendHashValue(DoubleToString(fromEntity.referencePrice, 16), fromText);
        appendHashValue(IntegerToString((long)fromEntity.isSelectedStopLossAvailable), fromText);
        appendHashValue(DoubleToString(fromEntity.selectedStopLoss, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.selectedRiskPips, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.originalLc0, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.originalLc5, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.originalLc10, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.originalLc15, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.originalLossCutDiffPips, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.originalLossCutDiffJpy, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.correctedLc0, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.correctedLc5, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.correctedLc10, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.correctedLc15, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.correctedLossCutDiffPips, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.correctedLossCutDiffJpy, 16), fromText);
        appendHashValue(IntegerToString((long)fromEntity.correctedReferencePointTime), fromText);
        appendHashValue(fromEntity.originalAnalysisText, fromText);
        appendHashValue(fromEntity.correctedAnalysisText, fromText);
        appendHashValue(fromEntity.correctedElliotCsvText, fromText);
    }

    /**
     * CSVに含めない値動き8項目を保存スナップショットの比較対象へ追加する。
     *
     * @param fromEntity 時間足別分析。
     * @param fromText ハッシュ入力文字列。
     */
    static void appendPriceMovementHashValues(
        ZigZagElliotAlertTimeFrameEntity &fromEntity,
        string &fromText
    ) {
        appendHashValue(IntegerToString((long)fromEntity.isPriceMovementValid), fromText);
        appendHashValue(IntegerToString((long)fromEntity.priceMovementLevel), fromText);
        appendHashValue(DoubleToString(fromEntity.priceMovementAverageRangePips, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.priceMovementReferenceAtrPips, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.priceMovementActivityRatio, 16), fromText);
        appendHashValue(IntegerToString((long)fromEntity.isPriceMovementSpreadValid), fromText);
        appendHashValue(DoubleToString(fromEntity.priceMovementRangeSpreadRatio, 16), fromText);
        appendHashValue(IntegerToString(fromEntity.priceMovementReferenceBarTime), fromText);
    }

    /**
     * 元分析・補正分析の親区間と取得状態を保存内容の比較に含める。
     */
    static void appendParentWaveHashValues(ZigZagElliotAlertTimeFrameEntity &fromEntity, string &fromText) {
        appendHashValue(fromEntity.parentInfoStatus, fromText);
        appendHashValue(IntegerToString((long)fromEntity.parentWaveIndex), fromText);
        appendHashValue(fromEntity.parentWaveLabel, fromText);
        appendHashValue(IntegerToString((long)fromEntity.parentIsUptrend), fromText);
        appendHashValue(DoubleToString(fromEntity.parentPipsDiff, 16), fromText);
        appendHashValue(fromEntity.parentRatioStatus, fromText);
        appendHashValue(fromEntity.parentRatioType, fromText);
        appendHashValue(DoubleToString(fromEntity.parentRatio, 16), fromText);
        appendHashValue(IntegerToString((long)fromEntity.parentStartTime), fromText);
        appendHashValue(IntegerToString((long)fromEntity.parentEndTime), fromText);
        appendHashValue(DoubleToString(fromEntity.parentStartRate, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.parentEndRate, 16), fromText);
    }

    /**
     * 時間足分析の値を比較ハッシュの入力へ連結する。
     */
    static void appendTimeFrameHashValues(
        ZigZagElliotAlertTimeFrameEntity &fromEntity,
        string &fromText
    ) {
        appendHashValue(IntegerToString((long)fromEntity.timeFrame), fromText);
        appendHashValue(fromEntity.timeFrameText, fromText);
        appendHashValue(IntegerToString((long)fromEntity.timeFrameOrder), fromText);
        appendHashValue(IntegerToString((long)fromEntity.isCurrentTimeFrame), fromText);
        appendHashValue(IntegerToString((long)fromEntity.isBuy), fromText);
        appendHashValue(fromEntity.buySellLabel, fromText);
        appendHashValue(IntegerToString((long)fromEntity.waveCount), fromText);
        appendHashValue(IntegerToString((long)fromEntity.latestWaveIndex), fromText);
        appendHashValue(IntegerToString((long)fromEntity.isWaveConfirmed), fromText);
        appendHashValue(IntegerToString((long)fromEntity.isWaveMotive), fromText);
        appendHashValue(IntegerToString((long)fromEntity.isWaveUptrend), fromText);
        appendHashValue(fromEntity.waveTrendLabel, fromText);
        appendHashValue(fromEntity.previousLastElliotLabel, fromText);
        appendHashValue(IntegerToString((long)fromEntity.pointCount), fromText);
        appendHashValue(IntegerToString((long)fromEntity.latestElliotIndex), fromText);
        appendHashValue(fromEntity.latestElliotLabel, fromText);
        appendHashValue(IntegerToString((long)fromEntity.latestSubElliotIndex), fromText);
        appendHashValue(fromEntity.latestSubElliotLabel, fromText);
        appendHashValue(DoubleToString(fromEntity.previousOpen, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.previousHigh, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.previousLow, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.previousClose, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.currentOpen, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.currentHigh, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.currentLow, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.currentClose, 16), fromText);
        appendHashValue(IntegerToString((long)fromEntity.isFiboExpansionAvailable), fromText);
        appendHashValue(DoubleToString(fromEntity.fe618Price, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.fe1000Price, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.fe1272Price, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.fe1618Price, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.fe2000Price, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.distanceToFe2000Pips, 16), fromText);
        appendHashValue(IntegerToString((long)fromEntity.oscillatorCount), fromText);
        appendHashValue(IntegerToString((long)fromEntity.isOscillatorBuy), fromText);
        appendHashValue(IntegerToString((long)fromEntity.stochasticMainOrder), fromText);
        appendHashValue(fromEntity.stochasticMainOrderText, fromText);
        appendHashValue(fromEntity.stochasticMainDirectionText, fromText);
        appendHashValue(IntegerToString((long)fromEntity.stochasticShortCount), fromText);
        appendHashValue(DoubleToString(fromEntity.stochasticShortMain, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.stochasticShortSignal, 16), fromText);
        appendHashValue(IntegerToString((long)fromEntity.stochasticMiddleCount), fromText);
        appendHashValue(DoubleToString(fromEntity.stochasticMiddleMain, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.stochasticMiddleSignal, 16), fromText);
        appendHashValue(IntegerToString((long)fromEntity.stochasticLongCount), fromText);
        appendHashValue(DoubleToString(fromEntity.stochasticLongMain, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.stochasticLongSignal, 16), fromText);
        appendHashValue(IntegerToString((long)fromEntity.gmmaTrendCount), fromText);
        appendHashValue(IntegerToString((long)fromEntity.gmmaCrossCount), fromText);
        appendHashValue(DoubleToString(fromEntity.ema30, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.ema60, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.ema30Ema60DiffPips, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.atr14Pips, 16), fromText);
        appendPriceMovementHashValues(fromEntity, fromText);
        appendParentWaveHashValues(fromEntity, fromText);
        appendHashValue(DoubleToString(fromEntity.ema200Close1, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.ema200Shift1, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.ema200Compare, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.ema200SlopePips, 16), fromText);
        appendHashValue(DoubleToString(fromEntity.ema200CloseDiffPips, 16), fromText);
        appendHashValue(IntegerToString((long)fromEntity.ema200ClosePosition), fromText);
        appendHashValue(IntegerToString((long)fromEntity.ema200SlopeDirection), fromText);
        appendHashValue(IntegerToString((long)fromEntity.ema200UpCount), fromText);
        appendHashValue(IntegerToString((long)fromEntity.ema200DownCount), fromText);
        appendHashValue(IntegerToString((long)fromEntity.ema200TrendCount), fromText);
        appendHashValue(IntegerToString((long)fromEntity.isEma200Buy), fromText);
        appendHashValue(IntegerToString((long)fromEntity.isEma200Sell), fromText);
        appendHashValue(fromEntity.rawCsvText, fromText);
    }

    /**
     * 最新Waveポイントの値を比較ハッシュの入力へ連結する。
     */
    static void appendPointHashValues(
        ZigZagElliotAlertPointEntity &fromEntity,
        string &fromText
    ) {
        appendHashValue(IntegerToString((long)fromEntity.timeFrame), fromText);
        appendHashValue(IntegerToString((long)fromEntity.pointOrder), fromText);
        appendHashValue(IntegerToString((long)fromEntity.isLatest), fromText);
        appendHashValue(IntegerToString((long)fromEntity.isSignalReference), fromText);
        appendHashValue(DoubleToString(fromEntity.rate, 16), fromText);
        appendHashValue(IntegerToString((long)fromEntity.barIndex), fromText);
        appendHashValue(IntegerToString((long)fromEntity.barTime), fromText);
        appendHashValue(fromEntity.barTimeText, fromText);
        appendHashValue(IntegerToString((long)fromEntity.isBarTimeNextAvailable), fromText);
        appendHashValue(IntegerToString((long)fromEntity.barTimeNext), fromText);
        appendHashValue(fromEntity.barTimeNextText, fromText);
        appendHashValue(IntegerToString((long)fromEntity.waveBarsFromStart), fromText);
        appendHashValue(IntegerToString((long)fromEntity.isPeak), fromText);
        appendHashValue(IntegerToString((long)fromEntity.isAddedPoint), fromText);
        appendHashValue(DoubleToString(fromEntity.pipsDiff, 16), fromText);
        appendHashValue(IntegerToString((long)fromEntity.isFibonacciAvailable), fromText);
        appendHashValue(DoubleToString(fromEntity.fibonacciPercent, 16), fromText);
        appendHashValue(IntegerToString((long)fromEntity.fiboDepthZone), fromText);
        appendHashValue(fromEntity.fiboDepthZoneLabel, fromText);
        appendHashValue(IntegerToString((long)fromEntity.isFibonacciExpansionAvailable), fromText);
        appendHashValue(DoubleToString(fromEntity.fibonacciExpansionPercent, 16), fromText);
        appendHashValue(IntegerToString((long)fromEntity.isElliotAlphabet), fromText);
        appendHashValue(IntegerToString((long)fromEntity.elliotIndex), fromText);
        appendHashValue(fromEntity.elliotLabel, fromText);
        appendHashValue(IntegerToString((long)fromEntity.isSubElliotAvailable), fromText);
        appendHashValue(IntegerToString((long)fromEntity.subElliotIndex), fromText);
        appendHashValue(fromEntity.subElliotLabel, fromText);
        appendHashValue(IntegerToString((long)fromEntity.isOriginalElliotAvailable), fromText);
        appendHashValue(IntegerToString((long)fromEntity.orgElliotIndex), fromText);
        appendHashValue(fromEntity.orgElliotLabel, fromText);
        appendHashValue(IntegerToString((long)fromEntity.isCorrect), fromText);
    }
};

#endif

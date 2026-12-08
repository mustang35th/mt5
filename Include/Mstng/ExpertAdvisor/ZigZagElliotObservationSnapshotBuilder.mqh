//+------------------------------------------------------------------+
//|                       ZigZagElliotObservationSnapshotBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+
#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_EXPERT_ADVISOR_ZIGZAG_ELLIOT_OBSERVATION_BUILDER_MQH
#define MSTNG_EXPERT_ADVISOR_ZIGZAG_ELLIOT_OBSERVATION_BUILDER_MQH

#include <Mstng\Database\Entity\ZigZagElliotAlertRunEntity.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\Elliot\ElliotParentWaveCalculator.mqh>
#include <Mstng\Elliot\ZigZagElliotAnalysisProfile.mqh>
#include <Mstng\Elliot\ZigZagElliotObservationProfile.mqh>
#include <Mstng\ExpertAdvisor\ZigZagElliotObservationSnapshot.mqh>
#include <Mstng\Oscillator\PriceMovementInfo.mqh>
#include <Mstng\Util\RateUtil.mqh>
#include <Mstng\Util\TimeJapanUtil.mqh>

/**
 * 観測基準足時点のElliott分析結果をDB保存用へ変換するクラス。
 *
 * H1の5足またはM5の7足の構造化スカラーだけを生成し、
 * 監査用CSVおよびWaveポイント配列は保持しない。
 */
class ZigZagElliotObservationSnapshotBuilder {
public:
    /**
     * H1観測スナップショットを生成する。
     *
     * @param fromElliotAll H1までのElliott分析結果
     * @param fromRunEntity 保存済み実行情報
     * @param fromAnchorBarTime 観測基準となるH1バー開始時刻
     * @param fromSnapshot 生成したスナップショットの格納先
     * @return 全項目を生成できた場合true
     */
    static bool build(
        ElliotAll *fromElliotAll,
        ZigZagElliotAlertRunEntity &fromRunEntity,
        const datetime fromAnchorBarTime,
        ZigZagElliotObservationSnapshot &fromSnapshot
    ) {
        ZigZagElliotObservationProfile profile;

        return build(
            fromElliotAll,
            fromRunEntity,
            fromAnchorBarTime,
            fromSnapshot,
            profile
        );
    }

    /**
     * 品質を要求しないH1 Profileの観測を既存経路で生成する。
     *
     * @param fromElliotAll Elliott分析結果。
     * @param fromRunEntity 保存済み実行情報。
     * @param fromAnchorBarTime 観測基準バー開始時刻。
     * @param fromSnapshot 生成先。
     * @param fromProfile 起動時に固定した観測Profile。
     * @return H1観測を生成できた場合true。M5は専用overloadを使用する。
     */
    static bool build(
        ElliotAll *fromElliotAll,
        ZigZagElliotAlertRunEntity &fromRunEntity,
        const datetime fromAnchorBarTime,
        ZigZagElliotObservationSnapshot &fromSnapshot,
        const ZigZagElliotObservationProfile &fromProfile
    ) {
        fromSnapshot.clear();

        if (!fromProfile.isValid()
                || fromProfile.requiresCaptureMetrics()
                || fromElliotAll == NULL
                || !isSpreadValid(fromElliotAll)) {
            return false;
        }

        return buildSnapshot(
            fromElliotAll,
            fromRunEntity,
            fromAnchorBarTime,
            fromSnapshot,
            fromProfile,
            fromElliotAll.todayRate.spread
        );
    }

    /**
     * 採用済みの同一気配と取得品質からM5観測を生成する。
     *
     * 呼び出し側は解析開始時の気配を渡し、解析前後のバー境界を確認する。
     * 気配を再取得せず、Spreadとその時刻を同じ引数から固定する。
     *
     * @param fromElliotAll M5までのElliott分析結果。
     * @param fromRunEntity 保存済み実行情報。
     * @param fromAnchorBarTime 観測基準M5バー開始時刻。
     * @param fromSnapshot 生成先。
     * @param fromProfile 起動時に固定したM5観測Profile。
     * @param fromQuoteTick 解析開始時に採用した気配。時刻不明はNULL扱い。
     * @param fromCaptureMetrics 呼び出し側で計測した取得品質。
     * @return M5観測と品質を生成できた場合true。
     */
    static bool build(
        ElliotAll *fromElliotAll,
        ZigZagElliotAlertRunEntity &fromRunEntity,
        const datetime fromAnchorBarTime,
        ZigZagElliotObservationSnapshot &fromSnapshot,
        const ZigZagElliotObservationProfile &fromProfile,
        const MqlTick &fromQuoteTick,
        const ZigZagElliotObservationCaptureMetricsEntity &fromCaptureMetrics
    ) {
        ZigZagElliotObservationCaptureMetricsEntity captureMetrics;
        captureMetrics = fromCaptureMetrics;
        fromSnapshot.clear();

        if (!fromProfile.isValid()
                || !fromProfile.isM5()
                || fromElliotAll == NULL
                || !isQuoteTickValid(fromQuoteTick)
                || !isPipSizeValid(fromElliotAll)) {
            return false;
        }

        captureMetrics.observationId = 0;
        captureMetrics.hasQuoteTickTimeMsc = fromQuoteTick.time_msc > 0;
        captureMetrics.quoteTickTimeMsc = 0;
        if (captureMetrics.hasQuoteTickTimeMsc) {
            captureMetrics.quoteTickTimeMsc = fromQuoteTick.time_msc;
        }

        if (!captureMetrics.isValid()) {
            return false;
        }

        double spreadPips = RateUtil::priceToPips(
            fromQuoteTick.ask - fromQuoteTick.bid,
            fromElliotAll.marketContext
        );
        if (!buildSnapshot(
            fromElliotAll,
            fromRunEntity,
            fromAnchorBarTime,
            fromSnapshot,
            fromProfile,
            spreadPips
        )) {
            return false;
        }

        fromSnapshot.hasCaptureMetrics = true;
        fromSnapshot.captureMetrics = captureMetrics;

        return true;
    }

private:
    /**
     * Profileに従って分析スカラーを生成する共通処理。
     *
     * @param fromElliotAll Elliott分析結果。
     * @param fromRunEntity 保存済み実行情報。
     * @param fromAnchorBarTime 基準バー開始時刻。
     * @param fromSnapshot 生成先。
     * @param fromProfile 固定の観測Profile。
     * @param fromSpreadPips 採用済み気配のSpread。
     * @return 全項目を生成できた場合true。
     */
    static bool buildSnapshot(
        ElliotAll *fromElliotAll,
        ZigZagElliotAlertRunEntity &fromRunEntity,
        const datetime fromAnchorBarTime,
        ZigZagElliotObservationSnapshot &fromSnapshot,
        const ZigZagElliotObservationProfile &fromProfile,
        const double fromSpreadPips
    ) {
        fromSnapshot.clear();

        if (!isInputValid(
            fromElliotAll,
            fromRunEntity,
            fromAnchorBarTime,
            fromProfile,
            fromSpreadPips
        )) {
            return false;
        }

        datetime createdAt = getCreatedAt(fromElliotAll);

        if (createdAt <= 0
                || !buildTimeFrames(
                    fromElliotAll,
                    createdAt,
                    fromSnapshot.timeFrames,
                    fromProfile
                )) {
            fromSnapshot.clear();

            return false;
        }

        buildObservation(
            fromElliotAll,
            fromRunEntity,
            fromAnchorBarTime,
            createdAt,
            fromSnapshot.timeFrames,
            fromSnapshot.observation,
            fromProfile,
            fromSpreadPips
        );
        fromSnapshot.observation.snapshotHash = createSnapshotHash(
            fromSnapshot.observation,
            fromSnapshot.timeFrames,
            fromProfile
        );

        if (fromSnapshot.observation.snapshotHash == "") {
            fromSnapshot.clear();

            return false;
        }

        return true;
    }

    /**
     * Builder入力が指定Profileの観測に利用できるか判定する。
     *
     * @param fromElliotAll Elliott分析結果
     * @param fromRunEntity 保存済み実行情報
     * @param fromAnchorBarTime 基準バー開始時刻
     * @param fromProfile 固定の観測Profile
     * @param fromSpreadPips 採用済みSpread
     * @return 利用できる場合true
     */
    static bool isInputValid(
        ElliotAll *fromElliotAll,
        ZigZagElliotAlertRunEntity &fromRunEntity,
        const datetime fromAnchorBarTime,
        const ZigZagElliotObservationProfile &fromProfile,
        const double fromSpreadPips
    ) {
        if (fromElliotAll == NULL
                || !fromElliotAll.isAnalysisSucceeded
                || fromElliotAll.elliotCurrent == NULL
                || fromAnchorBarTime <= 0
                || fromRunEntity.id <= 0
                || normalizeText(fromRunEntity.analysisInputHash) == ""
                || normalizeText(fromRunEntity.sourceMode) == ""
                || !fromProfile.isValid()
                || !MathIsValidNumber(fromSpreadPips)
                || fromSpreadPips == EMPTY_VALUE
                || fromSpreadPips < 0.0
                || !isPipSizeValid(fromElliotAll)) {
            return false;
        }

        if (fromElliotAll.marketContext.timeFrame
                != fromProfile.getAnchorTimeFrame()
                || fromElliotAll.elliotCurrent.marketContext.timeFrame
                    != fromProfile.getAnchorTimeFrame()
                || fromElliotAll.elliotList.Total()
                    != fromProfile.getObservationTimeFrameCount()) {
            return false;
        }

        if (fromProfile.isM5()
                && (fromRunEntity.strategy != fromProfile.getStrategy()
                    || fromRunEntity.strategyVersion
                        != fromProfile.getStrategyVersion()
                    || fromRunEntity.schemaVersion != fromProfile.getSchemaVersion()
                    || fromRunEntity.analysisVersion
                        != fromProfile.getAnalysisVersion()
                    || fromRunEntity.analysisInputText
                        != fromProfile.createCanonicalText()
                    || fromRunEntity.analysisInputHash != fromProfile.createHash()
                    || (fromRunEntity.sourceMode != "LIVE"
                        && fromRunEntity.sourceMode != "TESTER"))) {
            return false;
        }

        return true;
    }

    /**
     * 採用済み気配のBid・Askが有効か確認する。
     *
     * @param fromQuoteTick 解析開始時の同一気配。
     * @return 価格が有効な場合true。時刻不明は価格不正とは扱わない。
     */
    static bool isQuoteTickValid(const MqlTick &fromQuoteTick) {
        return MathIsValidNumber(fromQuoteTick.bid)
            && MathIsValidNumber(fromQuoteTick.ask)
            && fromQuoteTick.bid != EMPTY_VALUE
            && fromQuoteTick.ask != EMPTY_VALUE
            && fromQuoteTick.bid > 0.0
            && fromQuoteTick.ask >= fromQuoteTick.bid;
    }

    /**
     * 分析開始時に取得したスプレッドが保存可能か確認する。
     *
     * @param fromElliotAll H1までのElliott分析結果
     * @return Bid・Ask・スプレッドが有効な場合true
     */
    static bool isSpreadValid(ElliotAll *fromElliotAll) {
        double bid = fromElliotAll.todayRate.bid;
        double ask = fromElliotAll.todayRate.ask;
        double spreadPips = fromElliotAll.todayRate.spread;

        return MathIsValidNumber(bid)
            && MathIsValidNumber(ask)
            && MathIsValidNumber(spreadPips)
            && bid != EMPTY_VALUE
            && ask != EMPTY_VALUE
            && spreadPips != EMPTY_VALUE
            && bid > 0.0
            && ask > 0.0
            && ask >= bid
            && spreadPips >= 0.0;
    }

    /**
     * 1pip相当の価格幅が保存可能か確認する。
     *
     * @param fromElliotAll H1までのElliott分析結果
     * @return pip sizeが有効な場合true
     */
    static bool isPipSizeValid(ElliotAll *fromElliotAll) {
        double pipSize = calculatePipSize(fromElliotAll);

        return MathIsValidNumber(pipSize)
            && pipSize != EMPTY_VALUE
            && pipSize > 0.0;
    }

    /**
     * 市場コンテキストから1pip相当の価格幅を取得する。
     *
     * @param fromElliotAll H1までのElliott分析結果
     * @return 1pip相当の価格幅
     */
    static double calculatePipSize(ElliotAll *fromElliotAll) {
        double point = RateUtil::getPoint(fromElliotAll.marketContext);
        double pipInPoints = RateUtil::getPipInPoints(
            fromElliotAll.marketContext
        );

        return point * pipInPoints;
    }

    /**
     * 観測親Entityを生成する。
     *
     * @param fromElliotAll H1までのElliott分析結果
     * @param fromRunEntity 保存済み実行情報
     * @param fromAnchorBarTime H1バー開始時刻
     * @param fromCreatedAt レコード生成時刻
     * @param fromTimeFrameEntities 時間足別分析一覧
     * @param fromEntity 生成先
     * @param fromProfile 固定の観測Profile
     * @param fromSpreadPips 採用済みSpread
     */
    static void buildObservation(
        ElliotAll *fromElliotAll,
        ZigZagElliotAlertRunEntity &fromRunEntity,
        const datetime fromAnchorBarTime,
        const datetime fromCreatedAt,
        ZigZagElliotObservationTimeFrameEntity &fromTimeFrameEntities[],
        ZigZagElliotObservationEntity &fromEntity,
        const ZigZagElliotObservationProfile &fromProfile,
        const double fromSpreadPips
    ) {
        ZeroMemory(fromEntity);
        fromEntity.id = 0;
        fromEntity.runId = fromRunEntity.id;
        fromEntity.sourceMode = normalizeText(fromRunEntity.sourceMode);
        fromEntity.sourceServer = normalizeText(fromRunEntity.sourceServer);
        fromEntity.symbolName = normalizeText(
            fromElliotAll.marketContext.symbolName
        );
        fromEntity.anchorTimeFrame = (int)
            fromProfile.getAnchorTimeFrame();
        fromEntity.anchorTimeFrameText = normalizeText(
            fromElliotAll.marketContext.timeFrameLabel
        );
        fromEntity.anchorBarTime = fromAnchorBarTime;
        fromEntity.anchorBarTimeText = formatDateTime(fromAnchorBarTime);
        fromEntity.anchorJstTime = TimeJapanUtil::getJapanTime(
            fromAnchorBarTime
        );
        fromEntity.anchorJstTimeText = formatDateTime(
            fromEntity.anchorJstTime
        );
        fromEntity.capturePhase = fromProfile.getCapturePhase();
        fromEntity.spreadPips = fromSpreadPips;
        fromEntity.pipSize = calculatePipSize(fromElliotAll);
        fromEntity.analysisVersion = normalizeText(
            fromRunEntity.analysisVersion
        );
        fromEntity.analysisInputHash = normalizeText(
            fromRunEntity.analysisInputHash
        );
        fromEntity.snapshotHash = "";
        fromEntity.timeFrameCount = ArraySize(fromTimeFrameEntities);
        fromEntity.createdAt = fromCreatedAt;
        fromEntity.createdAtText = formatDateTime(fromCreatedAt);
    }

    /**
     * 副次波を含む同時間足の親区間を、観測時点の分析結果から保存する。
     * 副次波なしと取得不可を区別し、後続分析では補完しない。
     */
    static void fillParentWave(Wave *fromWave, ZigZagPoint *fromPoint,
            ZigZagElliotObservationTimeFrameEntity &fromEntity) {
        fromEntity.parentInfoStatus = "NOT_APPLICABLE";
        fromEntity.parentRatioStatus = "NOT_APPLICABLE";
        if (StringLen(fromPoint.subElliotLabel) == 0) {
            return;
        }

        fromEntity.parentInfoStatus = "UNAVAILABLE";
        fromEntity.parentRatioStatus = "UNAVAILABLE";
        ElliotParentWaveData parent;
        ElliotParentWaveCalculator::fill(fromWave, parent);
        if (!parent.hasParentWave) {
            return;
        }

        fromEntity.parentInfoStatus = "AVAILABLE";
        fromEntity.parentWaveIndex = parent.parentWaveIndex;
        fromEntity.parentWaveLabel = parent.parentWaveLabel;
        fromEntity.parentIsUptrend = parent.parentIsUptrend;
        fromEntity.parentPipsDiff = parent.parentPipsDiff;
        fromEntity.parentRatio = parent.parentRatio;
        fromEntity.parentStartTime = parent.parentStartTime;
        fromEntity.parentEndTime = parent.parentEndTime;
        fromEntity.parentStartRate = parent.parentStartRate;
        fromEntity.parentEndRate = parent.parentEndRate;
        if (parent.parentWaveIndex == 1) {
            fromEntity.parentRatioStatus = "NOT_APPLICABLE";
            return;
        }

        fromEntity.parentRatioType = "FE";
        if (parent.parentWaveIndex % 2 == 0) {
            fromEntity.parentRatioType = "F";
        }
        if (parent.hasParentRatio) {
            fromEntity.parentRatioStatus = "AVAILABLE";
        }
    }

    /**
     * Profileの固定順序で時間足別Entityを生成する。
     *
     * ElliotAllの一覧は現在足から上位足の順であるため、逆順に走査して
     * 保存時の表示順を固定する。
     *
     * @param fromElliotAll H1までのElliott分析結果
     * @param fromCreatedAt レコード生成時刻
     * @param fromEntities 生成先配列
     * @param fromProfile 固定の観測Profile
     * @return 指定時間足をすべて生成できた場合true
     */
    static bool buildTimeFrames(
        ElliotAll *fromElliotAll,
        const datetime fromCreatedAt,
        ZigZagElliotObservationTimeFrameEntity &fromEntities[],
        const ZigZagElliotObservationProfile &fromProfile
    ) {
        int total = fromElliotAll.elliotList.Total();

        if (total
                != fromProfile.getObservationTimeFrameCount()
                || ArrayResize(fromEntities, total) != total) {
            return false;
        }

        for (int i = 0; i < total; i++) {
            int sourceIndex = total - 1 - i;
            Elliot *elliot = fromElliotAll.elliotList.At(sourceIndex);

            if (elliot == NULL
                    || elliot.marketContext.timeFrame
                        != fromProfile.getObservationTimeFrame(i)) {
                return false;
            }

            Wave *latestWave = elliot.getLatestWave();
            ZigZagPoint *latestPoint = elliot.getLatestPoint();

            if (latestWave == NULL
                    || latestPoint == NULL
                    || latestWave.zigZagPointList.Total() <= 0
                    || latestPoint.barTime <= 0) {
                return false;
            }

            if (!buildTimeFrame(
                elliot,
                latestWave,
                latestPoint,
                i,
                fromCreatedAt,
                fromEntities[i],
                fromProfile
            )) {
                return false;
            }
        }

        return true;
    }

    /**
     * 1時間足分の構造化Elliott分析Entityを生成する。
     *
     * @param fromElliot 対象時間足のElliott分析
     * @param fromLatestWave 最新Wave
     * @param fromLatestPoint 最新ポイント
     * @param fromTimeFrameOrder 上位足からの表示順
     * @param fromCreatedAt レコード生成時刻
     * @param fromEntity 生成先
     * @param fromProfile 固定の観測Profile
     * @return 生成できた場合true
     */
    static bool buildTimeFrame(
        Elliot *fromElliot,
        Wave *fromLatestWave,
        ZigZagPoint *fromLatestPoint,
        const int fromTimeFrameOrder,
        const datetime fromCreatedAt,
        ZigZagElliotObservationTimeFrameEntity &fromEntity,
        const ZigZagElliotObservationProfile &fromProfile
    ) {
        ZeroMemory(fromEntity);

        FiboExpansionPriceInfo *fiboInfo =
            &(fromElliot.fiboExpansionPriceInfo);
        Oscillator *oscillator = &(fromElliot.oscillator);
        Ema200 *ema200 = &(fromElliot.oscillator.ema200);

        fromEntity.id = 0;
        fromEntity.observationId = 0;
        fromEntity.timeFrame = (int)fromElliot.marketContext.timeFrame;
        fromEntity.timeFrameText = normalizeText(
            fromElliot.marketContext.timeFrameLabel
        );
        fromEntity.timeFrameOrder = fromTimeFrameOrder;
        fromEntity.isAnchorTimeFrame = boolToInteger(
            fromElliot.marketContext.timeFrame
                == fromProfile.getAnchorTimeFrame()
        );
        fromEntity.isBuy = boolToInteger(fromElliot.isBuy);
        fromEntity.buySellLabel = normalizeText(fromElliot.buySellLabel);
        fromEntity.waveCount = fromElliot.waveList.Total();
        fromEntity.latestWaveIndex = fromLatestWave.index;
        fromEntity.isWaveConfirmed = boolToInteger(
            fromLatestWave.isConfirmed
        );
        fromEntity.isWaveMotive = boolToInteger(fromLatestWave.isMotive);
        fromEntity.isWaveUptrend = boolToInteger(fromLatestWave.isUptrend);
        fromEntity.waveTrendLabel = normalizeText(fromLatestWave.trendLabel);
        fromEntity.previousLastElliotLabel = normalizeText(
            fromLatestWave.previousLastElliotLabel
        );
        if (fromProfile.isM5()) {
            fromEntity.previousMotiveSubElliotIndex = fromLatestWave.getPreviousMotiveSubElliotIndex();
            fillParentWave(fromLatestWave, fromLatestPoint, fromEntity);
        }
        fromEntity.pointCount = fromLatestWave.zigZagPointList.Total();
        fromEntity.latestElliotIndex = fromLatestPoint.elliotIndex;
        fromEntity.latestElliotLabel = normalizeText(
            fromLatestPoint.elliotLabel
        );
        fromEntity.latestSubElliotIndex = fromLatestPoint.subElliotIndex;
        fromEntity.latestSubElliotLabel = normalizeText(
            fromLatestPoint.subElliotLabel
        );
        fromEntity.latestPointTime = fromLatestPoint.barTime;
        fromEntity.latestPointTimeText = formatDateTime(
            fromLatestPoint.barTime
        );
        fromEntity.latestPointJstTime = TimeJapanUtil::getJapanTime(
            fromLatestPoint.barTime
        );
        fromEntity.latestPointJstTimeText = formatDateTime(
            fromEntity.latestPointJstTime
        );
        fromEntity.latestPointRate = fromLatestPoint.rate;
        fromEntity.latestPointIsAdded = boolToInteger(
            fromLatestPoint.isAddedPoint
        );
        fromEntity.latestPointBarIndex = fromLatestPoint.barIndex;
        fromEntity.latestPointTimeNext = fromLatestPoint.barTimeNext;
        fromEntity.latestPointWaveBarsFromStart =
            fromLatestPoint.waveBarsFromStart;
        fromEntity.latestPointIsPeak = boolToInteger(fromLatestPoint.isPeak);
        fromEntity.latestPointPipsDiff = fromLatestPoint.pipsDiff;
        fromEntity.latestPointFibonacciPercent =
            fromLatestPoint.fibonacciPercent;
        fromEntity.latestPointFiboDepthZone =
            (int)fromLatestPoint.fiboDepthZone;
        fromEntity.latestPointFiboDepthZoneLabel = normalizeText(
            fromLatestPoint.fiboDepthZoneLabel
        );
        fromEntity.latestPointFibonacciExpansionPercent =
            fromLatestPoint.fibonacciExpansionPercent;
        fromEntity.latestPointIsElliotAlphabet = boolToInteger(
            fromLatestPoint.isElliotAlphabet
        );
        fromEntity.latestPointOrgElliotIndex =
            fromLatestPoint.orgElliotIndex;
        fromEntity.latestPointOrgElliotLabel = normalizeText(
            fromLatestPoint.orgElliotLabel
        );
        fromEntity.latestPointIsCorrect = boolToInteger(
            fromLatestPoint.isCorrect
        );
        fromEntity.previousOpen = fromElliot.previousOhlcInfo.open;
        fromEntity.previousHigh = fromElliot.previousOhlcInfo.high;
        fromEntity.previousLow = fromElliot.previousOhlcInfo.low;
        fromEntity.previousClose = fromElliot.previousOhlcInfo.close;
        fromEntity.currentOpen = fromElliot.currentOhlcInfo.open;
        fromEntity.currentHigh = fromElliot.currentOhlcInfo.high;
        fromEntity.currentLow = fromElliot.currentOhlcInfo.low;
        fromEntity.currentClose = fromElliot.currentOhlcInfo.close;
        fromEntity.isFiboExpansionAvailable = boolToInteger(
            fiboInfo.FE618Price > 0.0 && fiboInfo.FE2000Price > 0.0
        );
        fromEntity.fe618Price = fiboInfo.FE618Price;
        fromEntity.fe1000Price = fiboInfo.FE1000Price;
        fromEntity.fe1272Price = fiboInfo.FE1272Price;
        fromEntity.fe1618Price = fiboInfo.FE1618Price;
        fromEntity.fe2000Price = fiboInfo.FE2000Price;
        fromEntity.distanceToFe2000Pips = fiboInfo.DistanceToFE2000Pips;
        fromEntity.oscillatorCount = oscillator.oscillatorCount;
        fromEntity.isOscillatorBuy = boolToInteger(oscillator.isBuy);
        fromEntity.stochasticMainOrder = (int)oscillator.stochasticMainOrder;
        fromEntity.stochasticMainOrderText = normalizeText(
            oscillator.getStochasticMainOrderText()
        );
        fromEntity.stochasticMainDirectionText = normalizeText(
            oscillator.getStochasticMainOrderDirectionText()
        );
        fromEntity.stochasticShortCount = oscillator.stochasticShort.count;
        fromEntity.stochasticShortMain = oscillator.stochasticShort.main0;
        fromEntity.stochasticShortSignal = oscillator.stochasticShort.signal0;
        fromEntity.stochasticMiddleCount = oscillator.stochasticMiddle.count;
        fromEntity.stochasticMiddleMain = oscillator.stochasticMiddle.main0;
        fromEntity.stochasticMiddleSignal =
            oscillator.stochasticMiddle.signal0;
        fromEntity.stochasticLongCount = oscillator.stochasticLong.count;
        fromEntity.stochasticLongMain = oscillator.stochasticLong.main0;
        fromEntity.stochasticLongSignal = oscillator.stochasticLong.signal0;
        fromEntity.gmmaTrendCount = oscillator.gmmaTrendCount;
        fromEntity.gmmaCrossCount = oscillator.gmmaCrossCount;
        fromEntity.ema30 = oscillator.ema30;
        fromEntity.ema60 = oscillator.ema60;
        fromEntity.ema30Ema60DiffPips = oscillator.ema30Ema60DiffPips;
        fromEntity.atr14Pips = oscillator.atr14;

        if (fromProfile.isM5()) {
            // 表示・メールと同じ確定済み結果を保存し、ここでは再計算しない。
            PriceMovementInfo priceMovement = oscillator.priceMovement;
            if (isPriceMovementSnapshotValid(priceMovement)) {
                fromEntity.isPriceMovementValid = 1;
                fromEntity.priceMovementLevel = (int)priceMovement.level;
                fromEntity.priceMovementAverageRangePips = priceMovement.averageRangePips;
                fromEntity.priceMovementReferenceAtrPips = priceMovement.referenceAtrPips;
                fromEntity.priceMovementActivityRatio = priceMovement.activityRatio;
                fromEntity.priceMovementReferenceBarTime = (long)priceMovement.referenceBarTime;
                if (priceMovement.isSpreadValid
                        && MathIsValidNumber(priceMovement.rangeSpreadRatio)
                        && priceMovement.rangeSpreadRatio != EMPTY_VALUE
                        && priceMovement.rangeSpreadRatio >= 0.0) {
                    fromEntity.isPriceMovementSpreadValid = 1;
                    fromEntity.priceMovementRangeSpreadRatio = priceMovement.rangeSpreadRatio;
                }
            }
        }

        fromEntity.ema200Close1 = ema200.close1;
        fromEntity.ema200Shift1 = ema200.ema200Shift1;
        fromEntity.ema200Compare = ema200.ema200Compare;
        fromEntity.ema200SlopePips = ema200.slopePips;
        fromEntity.ema200CloseDiffPips = ema200.closeEma200DiffPips;
        fromEntity.ema200ClosePosition = (int)ema200.closePosition;
        fromEntity.ema200SlopeDirection = (int)ema200.slopeDirection;
        fromEntity.ema200UpCount = ema200.upCount;
        fromEntity.ema200DownCount = ema200.downCount;
        fromEntity.ema200TrendCount = ema200.trendCount;
        fromEntity.isEma200Buy = boolToInteger(ema200.isBuy);
        fromEntity.isEma200Sell = boolToInteger(ema200.isSell);
        fromEntity.createdAt = fromCreatedAt;
        fromEntity.createdAtText = formatDateTime(fromCreatedAt);

        return fromEntity.pointCount > 0;
    }

    /**
     * 任意項目の値動きを保存可能か確認する。不正値は他の分析の保存を妨げない。
     *
     * @param fromInfo 分析時に確定した値動き。
     * @return 値幅・ATR・活動度・対象足時刻が有効な場合true。
     */
    static bool isPriceMovementSnapshotValid(PriceMovementInfo &fromInfo) {
        return fromInfo.isValid
            && fromInfo.level >= PRICE_MOVEMENT_CALM
            && fromInfo.level <= PRICE_MOVEMENT_ACTIVE
            && MathIsValidNumber(fromInfo.averageRangePips)
            && fromInfo.averageRangePips != EMPTY_VALUE
            && fromInfo.averageRangePips >= 0.0
            && MathIsValidNumber(fromInfo.referenceAtrPips)
            && fromInfo.referenceAtrPips != EMPTY_VALUE
            && fromInfo.referenceAtrPips > 0.0
            && MathIsValidNumber(fromInfo.activityRatio)
            && fromInfo.activityRatio != EMPTY_VALUE
            && fromInfo.activityRatio >= 0.0
            && fromInfo.referenceBarTime > 0;
    }

    /**
     * 構造化スカラーだけから安定した観測ハッシュを生成する。
     *
     * IDと作成時刻は保存再試行で変化し得るためハッシュ対象外とする。
     *
     * @param fromEntity 観測親Entity
     * @param fromTimeFrameEntities 時間足別分析一覧
     * @param fromProfile 固定の観測Profile
     * @return 16進16桁のハッシュ
     */
    static string createSnapshotHash(
        ZigZagElliotObservationEntity &fromEntity,
        ZigZagElliotObservationTimeFrameEntity &fromTimeFrameEntities[],
        const ZigZagElliotObservationProfile &fromProfile
    ) {
        string sourceText = fromProfile.getSnapshotHashVersion();
        appendText(sourceText, fromEntity.sourceMode);
        appendText(sourceText, fromEntity.sourceServer);
        appendText(sourceText, fromEntity.symbolName);
        appendInteger(sourceText, fromEntity.anchorTimeFrame);
        appendDateTime(sourceText, fromEntity.anchorBarTime);
        appendText(sourceText, fromEntity.capturePhase);
        appendDouble(sourceText, fromEntity.spreadPips);
        appendDouble(sourceText, fromEntity.pipSize);
        appendText(sourceText, fromEntity.analysisVersion);
        appendText(sourceText, fromEntity.analysisInputHash);
        appendInteger(sourceText, ArraySize(fromTimeFrameEntities));

        for (int i = 0; i < ArraySize(fromTimeFrameEntities); i++) {
            appendTimeFrameHashValues(
                sourceText,
                fromTimeFrameEntities[i]
            );
            if (fromProfile.isM5()) {
                appendInteger(sourceText, fromTimeFrameEntities[i].previousMotiveSubElliotIndex);
                appendPriceMovementHashValues(sourceText, fromTimeFrameEntities[i]);
                appendParentWaveHashValues(sourceText, fromTimeFrameEntities[i]);
            }
        }

        return createTextHash(sourceText);
    }

    /**
     * 文字列から安定した16進16桁のハッシュを生成する。
     *
     * @param fromSourceText ハッシュ対象文字列
     * @return 16進16桁のハッシュ
     */
    static string createTextHash(const string fromSourceText) {
        uint hash1 = 2166136261;
        uint hash2 = 5381;
        int length = StringLen(fromSourceText);

        for (int i = 0; i < length; i++) {
            uint character = (uint)StringGetCharacter(fromSourceText, i);
            hash1 = (hash1 ^ character) * 16777619;
            hash2 = ((hash2 << 5) + hash2) ^ character;
        }

        return StringFormat("%08X%08X", hash1, hash2);
    }

    /**
     * M5親波の保存値と取得状態をハッシュに含める。
     */
    static void appendParentWaveHashValues(string &fromSourceText,
            ZigZagElliotObservationTimeFrameEntity &fromEntity) {
        appendText(fromSourceText, fromEntity.parentInfoStatus);
        appendInteger(fromSourceText, fromEntity.parentWaveIndex);
        appendText(fromSourceText, fromEntity.parentWaveLabel);
        appendInteger(fromSourceText, fromEntity.parentIsUptrend);
        fromSourceText += "|D" + DoubleToString(fromEntity.parentPipsDiff, 16);
        appendText(fromSourceText, fromEntity.parentRatioStatus);
        appendText(fromSourceText, fromEntity.parentRatioType);
        fromSourceText += "|D" + DoubleToString(fromEntity.parentRatio, 16);
        appendDateTime(fromSourceText, fromEntity.parentStartTime);
        appendDateTime(fromSourceText, fromEntity.parentEndTime);
        fromSourceText += "|D" + DoubleToString(fromEntity.parentStartRate, 16);
        fromSourceText += "|D" + DoubleToString(fromEntity.parentEndRate, 16);
    }

    /**
     * M5だけの値動きを保存値の精度でハッシュ元へ追加する。
     *
     * @param fromSourceText ハッシュ元文字列。
     * @param fromEntity 時間足別観測。
     */
    static void appendPriceMovementHashValues(
        string &fromSourceText,
        ZigZagElliotObservationTimeFrameEntity &fromEntity
    ) {
        appendInteger(fromSourceText, fromEntity.isPriceMovementValid);
        appendInteger(fromSourceText, fromEntity.priceMovementLevel);
        fromSourceText += "|D" + DoubleToString(fromEntity.priceMovementAverageRangePips, 16);
        fromSourceText += "|D" + DoubleToString(fromEntity.priceMovementReferenceAtrPips, 16);
        fromSourceText += "|D" + DoubleToString(fromEntity.priceMovementActivityRatio, 16);
        appendInteger(fromSourceText, fromEntity.isPriceMovementSpreadValid);
        fromSourceText += "|D" + DoubleToString(fromEntity.priceMovementRangeSpreadRatio, 16);
        appendDateTime(fromSourceText, (datetime)fromEntity.priceMovementReferenceBarTime);
    }

    /**
     * 1時間足分の全構造化スカラーをハッシュ元へ追加する。
     *
     * @param fromSourceText ハッシュ元文字列
     * @param fromEntity 時間足別分析Entity
     */
    static void appendTimeFrameHashValues(
        string &fromSourceText,
        ZigZagElliotObservationTimeFrameEntity &fromEntity
    ) {
        appendInteger(fromSourceText, fromEntity.timeFrame);
        appendText(fromSourceText, fromEntity.timeFrameText);
        appendInteger(fromSourceText, fromEntity.timeFrameOrder);
        appendInteger(fromSourceText, fromEntity.isAnchorTimeFrame);
        appendInteger(fromSourceText, fromEntity.isBuy);
        appendText(fromSourceText, fromEntity.buySellLabel);
        appendInteger(fromSourceText, fromEntity.waveCount);
        appendInteger(fromSourceText, fromEntity.latestWaveIndex);
        appendInteger(fromSourceText, fromEntity.isWaveConfirmed);
        appendInteger(fromSourceText, fromEntity.isWaveMotive);
        appendInteger(fromSourceText, fromEntity.isWaveUptrend);
        appendText(fromSourceText, fromEntity.waveTrendLabel);
        appendText(fromSourceText, fromEntity.previousLastElliotLabel);
        appendInteger(fromSourceText, fromEntity.pointCount);
        appendInteger(fromSourceText, fromEntity.latestElliotIndex);
        appendText(fromSourceText, fromEntity.latestElliotLabel);
        appendInteger(fromSourceText, fromEntity.latestSubElliotIndex);
        appendText(fromSourceText, fromEntity.latestSubElliotLabel);
        appendDateTime(fromSourceText, fromEntity.latestPointTime);
        appendDouble(fromSourceText, fromEntity.latestPointRate);
        appendInteger(fromSourceText, fromEntity.latestPointIsAdded);
        appendInteger(fromSourceText, fromEntity.latestPointBarIndex);
        appendDateTime(fromSourceText, fromEntity.latestPointTimeNext);
        appendInteger(
            fromSourceText,
            fromEntity.latestPointWaveBarsFromStart
        );
        appendInteger(fromSourceText, fromEntity.latestPointIsPeak);
        appendDouble(fromSourceText, fromEntity.latestPointPipsDiff);
        appendDouble(
            fromSourceText,
            fromEntity.latestPointFibonacciPercent
        );
        appendInteger(fromSourceText, fromEntity.latestPointFiboDepthZone);
        appendText(
            fromSourceText,
            fromEntity.latestPointFiboDepthZoneLabel
        );
        appendDouble(
            fromSourceText,
            fromEntity.latestPointFibonacciExpansionPercent
        );
        appendInteger(
            fromSourceText,
            fromEntity.latestPointIsElliotAlphabet
        );
        appendInteger(fromSourceText, fromEntity.latestPointOrgElliotIndex);
        appendText(fromSourceText, fromEntity.latestPointOrgElliotLabel);
        appendInteger(fromSourceText, fromEntity.latestPointIsCorrect);
        appendDouble(fromSourceText, fromEntity.previousOpen);
        appendDouble(fromSourceText, fromEntity.previousHigh);
        appendDouble(fromSourceText, fromEntity.previousLow);
        appendDouble(fromSourceText, fromEntity.previousClose);
        appendDouble(fromSourceText, fromEntity.currentOpen);
        appendDouble(fromSourceText, fromEntity.currentHigh);
        appendDouble(fromSourceText, fromEntity.currentLow);
        appendDouble(fromSourceText, fromEntity.currentClose);
        appendInteger(fromSourceText, fromEntity.isFiboExpansionAvailable);
        appendDouble(fromSourceText, fromEntity.fe618Price);
        appendDouble(fromSourceText, fromEntity.fe1000Price);
        appendDouble(fromSourceText, fromEntity.fe1272Price);
        appendDouble(fromSourceText, fromEntity.fe1618Price);
        appendDouble(fromSourceText, fromEntity.fe2000Price);
        appendDouble(fromSourceText, fromEntity.distanceToFe2000Pips);
        appendInteger(fromSourceText, fromEntity.oscillatorCount);
        appendInteger(fromSourceText, fromEntity.isOscillatorBuy);
        appendInteger(fromSourceText, fromEntity.stochasticMainOrder);
        appendText(fromSourceText, fromEntity.stochasticMainOrderText);
        appendText(fromSourceText, fromEntity.stochasticMainDirectionText);
        appendInteger(fromSourceText, fromEntity.stochasticShortCount);
        appendDouble(fromSourceText, fromEntity.stochasticShortMain);
        appendDouble(fromSourceText, fromEntity.stochasticShortSignal);
        appendInteger(fromSourceText, fromEntity.stochasticMiddleCount);
        appendDouble(fromSourceText, fromEntity.stochasticMiddleMain);
        appendDouble(fromSourceText, fromEntity.stochasticMiddleSignal);
        appendInteger(fromSourceText, fromEntity.stochasticLongCount);
        appendDouble(fromSourceText, fromEntity.stochasticLongMain);
        appendDouble(fromSourceText, fromEntity.stochasticLongSignal);
        appendInteger(fromSourceText, fromEntity.gmmaTrendCount);
        appendInteger(fromSourceText, fromEntity.gmmaCrossCount);
        appendDouble(fromSourceText, fromEntity.ema30);
        appendDouble(fromSourceText, fromEntity.ema60);
        appendDouble(fromSourceText, fromEntity.ema30Ema60DiffPips);
        appendDouble(fromSourceText, fromEntity.atr14Pips);
        appendDouble(fromSourceText, fromEntity.ema200Close1);
        appendDouble(fromSourceText, fromEntity.ema200Shift1);
        appendDouble(fromSourceText, fromEntity.ema200Compare);
        appendDouble(fromSourceText, fromEntity.ema200SlopePips);
        appendDouble(fromSourceText, fromEntity.ema200CloseDiffPips);
        appendInteger(fromSourceText, fromEntity.ema200ClosePosition);
        appendInteger(fromSourceText, fromEntity.ema200SlopeDirection);
        appendInteger(fromSourceText, fromEntity.ema200UpCount);
        appendInteger(fromSourceText, fromEntity.ema200DownCount);
        appendInteger(fromSourceText, fromEntity.ema200TrendCount);
        appendInteger(fromSourceText, fromEntity.isEma200Buy);
        appendInteger(fromSourceText, fromEntity.isEma200Sell);
    }

    /**
     * 文字列を長さ付きでハッシュ元へ追加する。
     *
     * @param fromSourceText ハッシュ元文字列
     * @param fromValue 追加する値
     */
    static void appendText(string &fromSourceText, const string fromValue) {
        string value = normalizeText(fromValue);
        fromSourceText += "|S" + IntegerToString(StringLen(value));
        fromSourceText += ":" + value;
    }

    /**
     * 整数値をハッシュ元へ追加する。
     *
     * @param fromSourceText ハッシュ元文字列
     * @param fromValue 追加する値
     */
    static void appendInteger(
        string &fromSourceText,
        const int fromValue
    ) {
        fromSourceText += "|I" + IntegerToString(fromValue);
    }

    /**
     * 日時値をハッシュ元へ追加する。
     *
     * @param fromSourceText ハッシュ元文字列
     * @param fromValue 追加する値
     */
    static void appendDateTime(
        string &fromSourceText,
        const datetime fromValue
    ) {
        fromSourceText += "|T" + StringFormat("%I64d", (long)fromValue);
    }

    /**
     * 小数値を固定精度でハッシュ元へ追加する。
     *
     * @param fromSourceText ハッシュ元文字列
     * @param fromValue 追加する値
     */
    static void appendDouble(
        string &fromSourceText,
        const double fromValue
    ) {
        fromSourceText += "|D" + DoubleToString(fromValue, 8);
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
     * datetimeをDB確認用文字列へ変換する。
     *
     * @param fromDateTime 変換対象日時
     * @return 日時文字列。未設定の場合は空文字列
     */
    static string formatDateTime(const datetime fromDateTime) {
        if (fromDateTime <= 0) {
            return "";
        }

        return TimeToString(fromDateTime, TIME_DATE | TIME_SECONDS);
    }

    /**
     * DB保存用文字列のNULLを空文字列へ変換する。
     *
     * @param fromText 対象文字列
     * @return NULLの場合は空文字列、それ以外は元の文字列
     */
    static string normalizeText(const string fromText) {
        if (fromText == NULL) {
            return "";
        }

        return fromText;
    }

    /**
     * bool値をDB保存用整数へ変換する。
     *
     * @param fromValue 変換対象値
     * @return trueの場合1、falseの場合0
     */
    static int boolToInteger(const bool fromValue) {
        if (fromValue) {
            return 1;
        }

        return 0;
    }
};

#endif // MSTNG_EXPERT_ADVISOR_ZIGZAG_ELLIOT_OBSERVATION_BUILDER_MQH

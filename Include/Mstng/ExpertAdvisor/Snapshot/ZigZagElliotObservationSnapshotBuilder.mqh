//+------------------------------------------------------------------+
//|                       ZigZagElliotObservationSnapshotBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_EXPERT_ADVISOR_ZIGZAG_ELLIOT_OBSERVATION_BUILDER_MQH
#define MSTNG_EXPERT_ADVISOR_ZIGZAG_ELLIOT_OBSERVATION_BUILDER_MQH

#include <Mstng\Database\Entity\Alert\ZigZagElliotAlertRunEntity.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\Elliot\Profile\ZigZagElliotAnalysisProfile.mqh>
#include <Mstng\Elliot\Profile\ZigZagElliotObservationProfile.mqh>
#include <Mstng\ExpertAdvisor\Snapshot\ElliotSnapshotValue.mqh>
#include <Mstng\ExpertAdvisor\Snapshot\ElliotTimeFrameHashFields.mqh>
#include <Mstng\ExpertAdvisor\Snapshot\ElliotTimeFrameSnapshotBuilder.mqh>
#include <Mstng\ExpertAdvisor\Snapshot\ZigZagElliotObservationSnapshot.mqh>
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

        datetime createdAt = ElliotSnapshotValue::getCreatedAt(fromElliotAll.tradeTimeInfo.serverTime);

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
                || ElliotSnapshotValue::normalizeText(fromRunEntity.analysisInputHash) == ""
                || ElliotSnapshotValue::normalizeText(fromRunEntity.sourceMode) == ""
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
        fromEntity.sourceMode = ElliotSnapshotValue::normalizeText(fromRunEntity.sourceMode);
        fromEntity.sourceServer = ElliotSnapshotValue::normalizeText(fromRunEntity.sourceServer);
        fromEntity.symbolName = ElliotSnapshotValue::normalizeText(
            fromElliotAll.marketContext.symbolName
        );
        fromEntity.anchorTimeFrame = (int)
            fromProfile.getAnchorTimeFrame();
        fromEntity.anchorTimeFrameText = ElliotSnapshotValue::normalizeText(
            fromElliotAll.marketContext.timeFrameLabel
        );
        fromEntity.anchorBarTime = fromAnchorBarTime;
        fromEntity.anchorBarTimeText = ElliotSnapshotValue::formatDateTime(fromAnchorBarTime);
        fromEntity.anchorJstTime = TimeJapanUtil::getJapanTime(
            fromAnchorBarTime
        );
        fromEntity.anchorJstTimeText = ElliotSnapshotValue::formatDateTime(
            fromEntity.anchorJstTime
        );
        fromEntity.capturePhase = fromProfile.getCapturePhase();
        fromEntity.spreadPips = fromSpreadPips;
        fromEntity.pipSize = calculatePipSize(fromElliotAll);
        fromEntity.analysisVersion = ElliotSnapshotValue::normalizeText(
            fromRunEntity.analysisVersion
        );
        fromEntity.analysisInputHash = ElliotSnapshotValue::normalizeText(
            fromRunEntity.analysisInputHash
        );
        fromEntity.snapshotHash = "";
        fromEntity.timeFrameCount = ArraySize(fromTimeFrameEntities);
        fromEntity.createdAt = fromCreatedAt;
        fromEntity.createdAtText = ElliotSnapshotValue::formatDateTime(fromCreatedAt);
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

        fromEntity.id = 0;
        fromEntity.observationId = 0;
        fromEntity.isAnchorTimeFrame = ElliotSnapshotValue::boolToInteger(
            fromElliot.marketContext.timeFrame
                == fromProfile.getAnchorTimeFrame()
        );

        ElliotTimeFrameSnapshotBuilder::fillWave(fromElliot, fromLatestWave, fromLatestPoint,
            fromTimeFrameOrder, fromProfile.isM5(), fromEntity, fromProfile.isM5());
        if (fromProfile.isM5()) {
            fromEntity.previousMotiveSubElliotIndex = fromLatestWave.getPreviousMotiveSubElliotIndex();
        }

        fromEntity.latestPointTime = fromLatestPoint.barTime;
        fromEntity.latestPointTimeText = ElliotSnapshotValue::formatDateTime(
            fromLatestPoint.barTime
        );
        fromEntity.latestPointJstTime = TimeJapanUtil::getJapanTime(
            fromLatestPoint.barTime
        );
        fromEntity.latestPointJstTimeText = ElliotSnapshotValue::formatDateTime(
            fromEntity.latestPointJstTime
        );
        fromEntity.latestPointRate = fromLatestPoint.rate;
        fromEntity.latestPointIsAdded = ElliotSnapshotValue::boolToInteger(
            fromLatestPoint.isAddedPoint
        );
        fromEntity.latestPointBarIndex = fromLatestPoint.barIndex;
        fromEntity.latestPointTimeNext = fromLatestPoint.barTimeNext;
        fromEntity.latestPointWaveBarsFromStart =
            fromLatestPoint.waveBarsFromStart;
        fromEntity.latestPointIsPeak = ElliotSnapshotValue::boolToInteger(fromLatestPoint.isPeak);
        fromEntity.latestPointPipsDiff = fromLatestPoint.pipsDiff;
        fromEntity.latestPointFibonacciPercent =
            fromLatestPoint.fibonacciPercent;
        fromEntity.latestPointFiboDepthZone =
            (int)fromLatestPoint.fiboDepthZone;
        fromEntity.latestPointFiboDepthZoneLabel = ElliotSnapshotValue::normalizeText(
            fromLatestPoint.fiboDepthZoneLabel
        );
        fromEntity.latestPointFibonacciExpansionPercent =
            fromLatestPoint.fibonacciExpansionPercent;
        fromEntity.latestPointIsElliotAlphabet = ElliotSnapshotValue::boolToInteger(
            fromLatestPoint.isElliotAlphabet
        );
        fromEntity.latestPointOrgElliotIndex =
            fromLatestPoint.orgElliotIndex;
        fromEntity.latestPointOrgElliotLabel = ElliotSnapshotValue::normalizeText(
            fromLatestPoint.orgElliotLabel
        );
        fromEntity.latestPointIsCorrect = ElliotSnapshotValue::boolToInteger(
            fromLatestPoint.isCorrect
        );

        ElliotTimeFrameSnapshotBuilder::fillIndicators(fromElliot, fromProfile.isM5(), fromEntity);

        return ElliotTimeFrameSnapshotBuilder::finishTimeFrame(fromCreatedAt, fromEntity);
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
        ElliotTimeFrameHashFields fields(true);
        string sourceText = fromProfile.getSnapshotHashVersion();
        fields.appendText(sourceText, fromEntity.sourceMode);
        fields.appendText(sourceText, fromEntity.sourceServer);
        fields.appendText(sourceText, fromEntity.symbolName);
        fields.appendInteger(sourceText, fromEntity.anchorTimeFrame);
        fields.appendDateTime(sourceText, fromEntity.anchorBarTime);
        fields.appendText(sourceText, fromEntity.capturePhase);
        fields.appendDouble(sourceText, fromEntity.spreadPips);
        fields.appendDouble(sourceText, fromEntity.pipSize);
        fields.appendText(sourceText, fromEntity.analysisVersion);
        fields.appendText(sourceText, fromEntity.analysisInputHash);
        fields.appendInteger(sourceText, ArraySize(fromTimeFrameEntities));

        for (int i = 0; i < ArraySize(fromTimeFrameEntities); i++) {
            appendTimeFrameHashValues(
                fields,
                sourceText,
                fromTimeFrameEntities[i]
            );
            if (fromProfile.isM5()) {
                fields.appendInteger(sourceText, fromTimeFrameEntities[i].previousMotiveSubElliotIndex);
                fields.appendPriceMovementHashValues(sourceText, fromTimeFrameEntities[i]);
                fields.appendParentWaveHashValues(sourceText, fromTimeFrameEntities[i]);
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
     * 1時間足分の全構造化スカラーをハッシュ元へ追加する。
     *
     * @param fromFields 観測用の連結処理
     * @param fromSourceText ハッシュ元文字列
     * @param fromEntity 時間足別分析Entity
     */
    static void appendTimeFrameHashValues(
        ElliotTimeFrameHashFields &fromFields,
        string &fromSourceText,
        ZigZagElliotObservationTimeFrameEntity &fromEntity
    ) {
        fromFields.appendWave(fromSourceText, fromEntity, fromEntity.isAnchorTimeFrame);
        fromFields.appendDateTime(fromSourceText, fromEntity.latestPointTime);
        fromFields.appendDouble(fromSourceText, fromEntity.latestPointRate);
        fromFields.appendInteger(fromSourceText, fromEntity.latestPointIsAdded);
        fromFields.appendInteger(fromSourceText, fromEntity.latestPointBarIndex);
        fromFields.appendDateTime(fromSourceText, fromEntity.latestPointTimeNext);
        fromFields.appendInteger(
            fromSourceText,
            fromEntity.latestPointWaveBarsFromStart
        );
        fromFields.appendInteger(fromSourceText, fromEntity.latestPointIsPeak);
        fromFields.appendDouble(fromSourceText, fromEntity.latestPointPipsDiff);
        fromFields.appendDouble(
            fromSourceText,
            fromEntity.latestPointFibonacciPercent
        );
        fromFields.appendInteger(fromSourceText, fromEntity.latestPointFiboDepthZone);
        fromFields.appendText(
            fromSourceText,
            fromEntity.latestPointFiboDepthZoneLabel
        );
        fromFields.appendDouble(
            fromSourceText,
            fromEntity.latestPointFibonacciExpansionPercent
        );
        fromFields.appendInteger(
            fromSourceText,
            fromEntity.latestPointIsElliotAlphabet
        );
        fromFields.appendInteger(fromSourceText, fromEntity.latestPointOrgElliotIndex);
        fromFields.appendText(fromSourceText, fromEntity.latestPointOrgElliotLabel);
        fromFields.appendInteger(fromSourceText, fromEntity.latestPointIsCorrect);
        fromFields.appendIndicators(fromSourceText, fromEntity);
        fromFields.appendEma200(fromSourceText, fromEntity);
    }
};

#endif // MSTNG_EXPERT_ADVISOR_ZIGZAG_ELLIOT_OBSERVATION_BUILDER_MQH

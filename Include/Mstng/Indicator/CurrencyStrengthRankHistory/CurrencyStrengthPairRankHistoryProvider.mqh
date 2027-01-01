//+------------------------------------------------------------------+
//|                      CurrencyStrengthPairRankHistoryProvider.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_PAIR_RANK_HISTORY_PROVIDER_MQH
#define MSTNG_CURRENCY_STRENGTH_PAIR_RANK_HISTORY_PROVIDER_MQH

#include <Mstng\Database\Service\CurrencyStrengthYearlyRankQueryService.mqh>
#include <Mstng\Indicator\CurrencyStrengthRankHistory\CurrencyStrengthPairRankContext.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthHistoryCache.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthHistoryRefreshPolicy.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthHistoryTime.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthPairRankPoint.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankAndSignal.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 通貨ペアの順位を年別DBから差分取得し、時系列キャッシュを管理する。
 */
class CurrencyStrengthPairRankHistoryProvider {
public:
    /** 年別の順位照会サービス。 */
    CurrencyStrengthYearlyRankQueryService *rankQueryService;

    /** 時刻昇順のM5順位履歴。 */
    CurrencyStrengthPairRankPoint rankPoints[];

    /** 期限切れの先頭部分を除いた、有効な順位履歴の開始位置。 */
    int rankPointStartIndex;

    /** キャッシュへ最後に適用した表示開始M5時刻。DB取得失敗時は更新しない。 */
    datetime rankPointDisplayStartM5BarTime;

    /** 参照する計算バージョン。 */
    string calculationVersion;

    /** 直近の検索対象時刻。 */
    datetime lastQueryTargetM5BarTime;

    /** 直近の照会時刻（ミリ秒）。 */
    ulong lastQueryTickCount;

    /** 履歴取得済みの場合true。 */
    bool rankPointCacheReady;

    /** 同じ接続で差分照会を省略できる直近成功時のDB更新番号。 */
    long rankDataVersion;

    /** DB検索を一度以上実行した場合true。 */
    bool rankQueryAttempted;

    /** 直近DB検索を開始したSERVER時刻。 */
    datetime lastRankQueryAttemptAt;

    /** 正常なDB読込が最後に完了したSERVER時刻。0件成功も含む。 */
    datetime lastRankQuerySuccessAt;

    /** 直近DB検索範囲の開始M5時刻。 */
    datetime lastRankQueryStartM5BarTime;

    /** 直近DB検索範囲の終了M5時刻。 */
    datetime lastRankQueryEndM5BarTime;

    /** 直近のDB検索結果。未取得との区別はrankQueryAttemptedを使用する。 */
    ENUM_CURRENCY_STRENGTH_PAIR_RANK_QUERY_STATUS lastRankQueryStatus;

    /** 直近のDB検索後に表示キャッシュへの反映が失敗した場合true。 */
    bool rankCacheUpdateFailed;

    /** 取得状態のSOURCE表示への反映または描画再試行が必要な場合true。 */
    bool rankSourceStatusDirty;

    /**
     * 初回取得前と初期化失敗時の状態を設定する。
     */
    CurrencyStrengthPairRankHistoryProvider() {
        this.rankQueryService = NULL;
        this.rankPointStartIndex = 0;
        this.rankPointDisplayStartM5BarTime = 0;
        this.calculationVersion = "";
        this.lastQueryTargetM5BarTime = 0;
        this.lastQueryTickCount = 0;
        this.rankPointCacheReady = false;
        this.rankDataVersion = 0;
        this.queryServer = "";
        this.queryLogin = 0;
        this.rankQueryAttempted = false;
        this.lastRankQueryAttemptAt = 0;
        this.lastRankQuerySuccessAt = 0;
        this.lastRankQueryStartM5BarTime = 0;
        this.lastRankQueryEndM5BarTime = 0;
        this.lastRankQueryStatus = CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR;
        this.rankCacheUpdateFailed = false;
        this.rankSourceStatusDirty = true;
    }

    /**
     * コントローラーが所有するインスタンスを参照する。
     */
    void bind(
        CurrencyStrengthPairRankContext *fromContext
    ) {
        this.context = fromContext;
    }

    /**
     * プロファイルに対応する年別DB照会を準備する。
     */
    bool initializeDatabase() {
        this.rankQueryService = new CurrencyStrengthYearlyRankQueryService(
            context.fileName,
            context.splitByYear,
            context.useCommonFolder
        );

        return this.rankQueryService != NULL;
    }

    /**
     * 初期化に失敗した場合も照会サービスを解放する。
     */
    void releaseDatabase() {
        if (this.rankQueryService != NULL) {
            this.rankQueryService.close();
            delete this.rankQueryService;
            this.rankQueryService = NULL;
        }
        this.rankDataVersion = 0;
    }

    /**
     * DB取得状態の表示記録を初期化する。検索間隔や順位キャッシュは変更しない。
     */
    void resetRankQueryDisplayStatus() {
        this.rankQueryAttempted = false;
        this.lastRankQueryAttemptAt = 0;
        this.lastRankQuerySuccessAt = 0;
        this.lastRankQueryStartM5BarTime = 0;
        this.lastRankQueryEndM5BarTime = 0;
        this.lastRankQueryStatus = CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR;
        this.rankCacheUpdateFailed = false;
        this.rankSourceStatusDirty = true;
    }

    /**
     * DB順位履歴を再取得する時刻か判定する。
     *
     * @param fromTargetM5BarTime 現在の検索上限M5時刻。
     * @param fromTester ストラテジーテスターの場合true。
     * @return 再取得する場合true。
     */
    bool shouldRefreshRankPoints(
        const datetime fromTargetM5BarTime,
        const bool fromTester
    ) {
        return this.lastQueryTargetM5BarTime <= 0 || CurrencyStrengthHistoryRefreshPolicy::due(
            this.lastQueryTargetM5BarTime, fromTargetM5BarTime, fromTester, this.lastQueryTickCount,
            (ulong)refreshSeconds * 1000);
    }

    /**
     * 指定期間のDB順位履歴をキャッシュへ反映する。
     *
     * 初回・表示開始の後退・手動再読込時は全期間、それ以外はキャッシュ末尾M5から取得する。
     *
     * @param fromDisplayStartM5BarTime 表示開始M5時刻。
     * @param fromTargetM5BarTime 表示終端M5時刻。
     * @param fromChangedStartM5BarTime 変更確認範囲の開始M5時刻。
     * @param fromBufferChanged 初回取得、選択期間の順位変更または履歴構成の変更があった場合true。
     * @param fromSourceChanged 取得元または履歴構成の変更があった場合true。
     * @param fromRibbonChanged 帯の判定結果または履歴構成の変更があった場合true。
     * @param fromForceFullRange 手動再読込として全表示期間を取得し、DB不在時も旧履歴を保持する場合true。
     * @return DB検索に成功した場合true。
     */
    bool refreshRankPoints(
        const datetime fromDisplayStartM5BarTime,
        const datetime fromTargetM5BarTime,
        datetime &fromChangedStartM5BarTime,
        bool &fromBufferChanged,
        bool &fromSourceChanged,
        bool &fromRibbonChanged,
        const bool fromForceFullRange = false
    ) {
        fromBufferChanged = false;
        fromSourceChanged = false;
        fromRibbonChanged = false;

        if (!fromForceFullRange) {
            this.lastQueryTargetM5BarTime = fromTargetM5BarTime;
            this.lastQueryTickCount = GetTickCount64();
        }

        datetime queryStartM5BarTime = fromDisplayStartM5BarTime;
        int cachedPointCount = getRankPointCount();
        datetime lastCachedM5BarTime = 0;

        if (cachedPointCount > 0) {
            lastCachedM5BarTime =
                this.rankPoints[this.rankPointStartIndex + cachedPointCount - 1].m5BarTime;
        }

        if (!fromForceFullRange && this.rankPointCacheReady && cachedPointCount > 0
                && fromDisplayStartM5BarTime >= this.rankPointDisplayStartM5BarTime) {
            queryStartM5BarTime = CurrencyStrengthHistoryRefreshPolicy::recheckStart(
                fromDisplayStartM5BarTime, fromTargetM5BarTime, lastCachedM5BarTime, 0);
        }

        // 取得中の書き込みを次回検出するため検索前の番号だけを記録する。
        string sourceServer = AccountInfoString(ACCOUNT_SERVER);
        long sourceLogin = AccountInfoInteger(ACCOUNT_LOGIN);
        bool sameConnection = false;
        long version = 0;
        if (!fromForceFullRange && !Util::isStrategyTester()) {
            version = this.rankQueryService.getObservationDataVersion(
                queryStartM5BarTime, fromTargetM5BarTime, sameConnection);
        }

        if (this.rankPointCacheReady && this.rankPointDisplayStartM5BarTime == fromDisplayStartM5BarTime
                && this.queryServer == sourceServer && this.queryLogin == sourceLogin
                && CurrencyStrengthHistoryRefreshPolicy::unchanged(
                sameConnection, version, this.rankDataVersion, queryStartM5BarTime, fromTargetM5BarTime,
                this.lastRankQueryStartM5BarTime, this.lastRankQueryEndM5BarTime)) {
            fromChangedStartM5BarTime = fromTargetM5BarTime;

            return true;
        }

        // 接続・検索・配列更新のいずれかが失敗した場合も再照会する。
        this.rankDataVersion = 0;
        CurrencyStrengthPairRankPoint queriedPoints[];
        // 検索範囲の両端のM5足と従来の余裕1件を含め、DAOの予約容量を抑える。
        int maximumPointCount = (int)CurrencyStrengthHistoryTime::pointLimit(queryStartM5BarTime, fromTargetM5BarTime);

        ENUM_CURRENCY_STRENGTH_PAIR_RANK_QUERY_STATUS queryStatus =
            CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR;

        this.rankQueryAttempted = true;
        this.lastRankQueryAttemptAt = TimeCurrent();
        this.lastRankQueryStartM5BarTime = queryStartM5BarTime;
        this.lastRankQueryEndM5BarTime = fromTargetM5BarTime;
        this.rankCacheUpdateFailed = false;
        this.rankSourceStatusDirty = true;

        if (context.usesLiveThenTesterDatabaseProfile()) {
            queryStatus = this.rankQueryService.findPairRankPointsInRangePreferLive(
                queryStartM5BarTime,
                fromTargetM5BarTime,
                this.calculationVersion,
                sourceServer,
                sourceLogin,
                context.baseCurrency,
                context.quoteCurrency,
                maximumPointCount,
                queriedPoints
            );
        } else {
            queryStatus = this.rankQueryService.findPairRankPointsInRange(
                queryStartM5BarTime,
                fromTargetM5BarTime,
                this.calculationVersion,
                context.sourceMode,
                sourceServer,
                sourceLogin,
                context.baseCurrency,
                context.quoteCurrency,
                maximumPointCount,
                queriedPoints
            );
        }

        this.lastRankQueryStatus = queryStatus;
        if (queryStatus == CURRENCY_STRENGTH_PAIR_RANK_QUERY_FOUND
                || queryStatus == CURRENCY_STRENGTH_PAIR_RANK_QUERY_RECORD_NOT_FOUND) {
            this.lastRankQuerySuccessAt = TimeCurrent();
        }

        if (queryStatus == CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR
                || (fromForceFullRange
                    && queryStatus == CURRENCY_STRENGTH_PAIR_RANK_QUERY_DATABASE_NOT_FOUND)) {
            context.logger.error(
                __FUNCTION__,
                StringFormat(
                    "rank history query failed. from=%s to=%s",
                    TimeToString(queryStartM5BarTime, TIME_DATE | TIME_MINUTES),
                    TimeToString(fromTargetM5BarTime, TIME_DATE | TIME_MINUTES)
                )
            );

            return false;
        }

        bool initialLoad = !this.rankPointCacheReady;
        bool rangeBufferChanged = false;
        bool rangeSourceChanged = false;
        bool rangeRibbonChanged = false;
        bool rangeTooltipChanged = false;
        bool rangeChanged = isCacheRangeChanged(
            queryStartM5BarTime,
            queriedPoints,
            rangeBufferChanged,
            rangeSourceChanged,
            rangeRibbonChanged,
            rangeTooltipChanged
        );

        if (rangeChanged && !replaceCacheRange(queryStartM5BarTime, queriedPoints)) {
            this.rankCacheUpdateFailed = true;
            context.logger.error(__FUNCTION__, "rank point cache update failed");

            return false;
        }

        if (rangeRibbonChanged && context.rankAndRibbonDraw != NULL) {
            datetime changedEndM5BarTime = fromTargetM5BarTime;

            if (lastCachedM5BarTime > changedEndM5BarTime) {
                changedEndM5BarTime = lastCachedM5BarTime;
            }

            // 取得上限の後退で削除された旧末尾も、帯の変更範囲に含める。
            context.rankAndRibbonDraw.invalidateDataRange(queryStartM5BarTime, changedEndM5BarTime);
        }

        int pointCountBeforePrune = getRankPointCount();
        pruneRankPoints(fromDisplayStartM5BarTime);
        this.rankPointCacheReady = true;
        if (queryStatus == CURRENCY_STRENGTH_PAIR_RANK_QUERY_FOUND
                || queryStatus == CURRENCY_STRENGTH_PAIR_RANK_QUERY_RECORD_NOT_FOUND) {
            this.queryServer = sourceServer;
            this.queryLogin = sourceLogin;
            this.rankDataVersion = version;
        }

        bool structureChanged = initialLoad || pointCountBeforePrune != getRankPointCount();
        if ((rangeTooltipChanged || structureChanged) && context.rankAndRibbonDraw != NULL) {
            context.rankAndRibbonDraw.invalidateHoverData();
            context.rankRibbonTooltipDirty = true;
        }

        fromBufferChanged = structureChanged || rangeBufferChanged;
        fromSourceChanged = structureChanged || rangeSourceChanged;
        fromRibbonChanged = structureChanged || rangeRibbonChanged;
        fromChangedStartM5BarTime = fromTargetM5BarTime;

        if (initialLoad) {
            context.logger.info(
                __FUNCTION__,
                StringFormat(
                    "rank history loaded. sourceMode=%s points=%d from=%s to=%s",
                    context.sourceMode,
                    getRankPointCount(),
                    TimeToString(
                        fromDisplayStartM5BarTime,
                        TIME_DATE | TIME_MINUTES
                    ),
                    TimeToString(
                        fromTargetM5BarTime,
                        TIME_DATE | TIME_MINUTES
                    )
                )
            );
        }

        if (rangeBufferChanged) {
            fromChangedStartM5BarTime = queryStartM5BarTime;
        }

        if (fromForceFullRange) {
            this.lastQueryTargetM5BarTime = fromTargetM5BarTime;
            this.lastQueryTickCount = GetTickCount64();
        }

        return true;
    }

    /**
     * 期限切れの先頭部分を除いた、有効な順位履歴件数を取得する。
     *
     * @return 有効な順位履歴件数。
     */
    int getRankPointCount() {
        return ArraySize(this.rankPoints) - this.rankPointStartIndex;
    }

    /**
     * M5時刻が完全一致する順位履歴点を二分検索する。
     * 新しい足から古い足へ処理する場合、前回位置の1件前または時刻差から求めた位置を確認する。
     * 対象時刻が完全一致する場合だけ再利用し、欠損などで一致しなければ二分検索へ戻る。
     *
     * @param fromM5BarTime 検索対象M5時刻。
     * @param fromPreviousPointIndex 同じ更新処理内の前回検索位置。単発検索や初回は-1。
     * @return 一致した配列位置。存在しない場合は-1。
     */
    int findRankPointIndex(
        const datetime fromM5BarTime,
        const int fromPreviousPointIndex = -1
    ) {
        int leftIndex = this.rankPointStartIndex;
        int rightIndex = ArraySize(this.rankPoints) - 1;

        if (fromPreviousPointIndex > leftIndex && fromPreviousPointIndex <= rightIndex) {
            if (this.rankPoints[fromPreviousPointIndex - 1].m5BarTime == fromM5BarTime) {
                return fromPreviousPointIndex - 1;
            }

            long timeDifference = (long)this.rankPoints[fromPreviousPointIndex].m5BarTime
                - (long)fromM5BarTime;
            if (context.m5Seconds > 0 && timeDifference > context.m5Seconds
                    && timeDifference % context.m5Seconds == 0) {
                long pointOffset = timeDifference / context.m5Seconds;
                if (pointOffset <= fromPreviousPointIndex - leftIndex) {
                    int candidateIndex = fromPreviousPointIndex - (int)pointOffset;
                    if (this.rankPoints[candidateIndex].m5BarTime == fromM5BarTime) {
                        return candidateIndex;
                    }
                }
            }
        }

        while (leftIndex <= rightIndex) {
            int middleIndex = leftIndex + ((rightIndex - leftIndex) / 2);
            datetime pointM5BarTime = this.rankPoints[middleIndex].m5BarTime;

            if (pointM5BarTime == fromM5BarTime) {
                return middleIndex;
            }

            if (pointM5BarTime < fromM5BarTime) {
                leftIndex = middleIndex + 1;
            } else {
                rightIndex = middleIndex - 1;
            }
        }

        return -1;
    }

private:
    /** 更新番号を取得した検索の口座。 */
    long queryLogin;

    /** 更新番号を取得した検索の取引サーバー。 */
    string queryServer;

    /** 設定と共有状態。 */
    CurrencyStrengthPairRankContext *context;

    /**
     * 再取得範囲の内容が現在のキャッシュと異なるか判定する。
     *
     * @param fromRangeStartM5BarTime 再取得範囲の開始M5時刻。
     * @param fromPoints 再取得した順位履歴。
     * @param fromBufferChanged 件数・M5時刻・選択期間の順位が異なる場合true。
     * @param fromSourceChanged 件数・M5時刻・取得元が異なる場合true。
     * @param fromRibbonChanged 件数・M5時刻・順位の有効性・帯の状態が異なる場合true。
     * @param fromTooltipChanged 件数・M5時刻・両期間の順位・取得元が異なる場合true。
     * @return 管理情報を含めて異なる場合true。
     */
    bool isCacheRangeChanged(
        const datetime fromRangeStartM5BarTime,
        CurrencyStrengthPairRankPoint &fromPoints[],
        bool &fromBufferChanged,
        bool &fromSourceChanged,
        bool &fromRibbonChanged,
        bool &fromTooltipChanged
    ) {
        fromBufferChanged = false;
        fromSourceChanged = false;
        fromRibbonChanged = false;
        fromTooltipChanged = false;
        int keepCount = getCacheKeepCount(fromRangeStartM5BarTime);
        int cachedTailCount = getRankPointCount() - keepCount;
        int queriedPointCount = ArraySize(fromPoints);
        int replaceStartIndex = this.rankPointStartIndex + keepCount;

        if (cachedTailCount != queriedPointCount) {
            fromBufferChanged = true;
            fromSourceChanged = true;
            fromRibbonChanged = true;
            fromTooltipChanged = true;

            return true;
        }

        bool cacheChanged = false;
        bool longMediumOnly = CurrencyStrengthRankAndSignal::isLongMediumOnlyChartPeriod(_Period);

        for (int i = 0; i < queriedPointCount; i++) {
            if (this.rankPoints[replaceStartIndex + i].m5BarTime != fromPoints[i].m5BarTime) {
                fromBufferChanged = true;
                fromSourceChanged = true;
                fromRibbonChanged = true;
                fromTooltipChanged = true;

                return true;
            }

            if (!isSameRankPointDisplay(this.rankPoints[replaceStartIndex + i], fromPoints[i])) {
                cacheChanged = true;
                fromTooltipChanged = true;

                if (!fromBufferChanged && !isSameRankPointBuffer(
                    this.rankPoints[replaceStartIndex + i], fromPoints[i]
                )) {
                    fromBufferChanged = true;
                }

                if (this.rankPoints[replaceStartIndex + i].sourceMode != fromPoints[i].sourceMode) {
                    fromSourceChanged = true;
                }

                if (!fromRibbonChanged && !isSameRankPointRibbon(
                    this.rankPoints[replaceStartIndex + i], fromPoints[i], longMediumOnly, _Period
                )) {
                    fromRibbonChanged = true;
                }

                if (fromBufferChanged && fromSourceChanged && fromRibbonChanged) {
                    return true;
                }

                // 後続行にある選択期間・取得元・帯の変更も確認する。
                continue;
            }

            // 管理情報だけの変更でも後続の表示内容の比較は続ける。
            if (this.rankPoints[replaceStartIndex + i].runId != fromPoints[i].runId
                    || this.rankPoints[replaceStartIndex + i].updatedAt != fromPoints[i].updatedAt) {
                cacheChanged = true;
            }
        }

        return cacheChanged;
    }

    /**
     * 2つの順位履歴点が同じか判定する。
     *
     * @param fromLeft 比較対象1。
     * @param fromRight 比較対象2。
     * @return 同じ場合true。
     */
    bool isSameRankPoint(
        const CurrencyStrengthPairRankPoint &fromLeft,
        const CurrencyStrengthPairRankPoint &fromRight
    ) {
        return fromLeft.runId == fromRight.runId
            && fromLeft.updatedAt == fromRight.updatedAt
            && isSameRankPointDisplay(fromLeft, fromRight);
    }

    /**
     * 2つの順位履歴点の表示に使う内容が同じか判定する。
     *
     * @param fromLeft 比較対象1。
     * @param fromRight 比較対象2。
     * @return M5時刻・順位・取得元が同じ場合true。
     */
    bool isSameRankPointDisplay(
        const CurrencyStrengthPairRankPoint &fromLeft,
        const CurrencyStrengthPairRankPoint &fromRight
    ) {
        return fromLeft.m5BarTime == fromRight.m5BarTime
            && fromLeft.sourceMode == fromRight.sourceMode
            && fromLeft.baseLongMediumTermAverageRank
                == fromRight.baseLongMediumTermAverageRank
            && fromLeft.baseMediumShortTermAverageRank
                == fromRight.baseMediumShortTermAverageRank
            && fromLeft.quoteLongMediumTermAverageRank
                == fromRight.quoteLongMediumTermAverageRank
            && fromLeft.quoteMediumShortTermAverageRank
                == fromRight.quoteMediumShortTermAverageRank;
    }

    /**
     * 2つの順位履歴点の選択期間の順位が同じか判定する。
     *
     * @param fromLeft 比較対象1。
     * @param fromRight 比較対象2。
     * @return 選択期間の基軸通貨・決済通貨の順位が同じ場合true。
     */
    bool isSameRankPointBuffer(
        const CurrencyStrengthPairRankPoint &fromLeft,
        const CurrencyStrengthPairRankPoint &fromRight
    ) {
        if (context.periodMode == CURRENCY_STRENGTH_RANK_PERIOD_MEDIUM_SHORT) {
            return fromLeft.baseMediumShortTermAverageRank
                    == fromRight.baseMediumShortTermAverageRank
                && fromLeft.quoteMediumShortTermAverageRank
                    == fromRight.quoteMediumShortTermAverageRank;
        }

        return fromLeft.baseLongMediumTermAverageRank
                == fromRight.baseLongMediumTermAverageRank
            && fromLeft.quoteLongMediumTermAverageRank
                == fromRight.quoteLongMediumTermAverageRank;
    }

    /**
     * 2つの順位履歴点が、帯の描画に同じ結果を与えるか判定する。
     * 無効順位と有効な待機状態を区別し、開始位置の白色判定を維持する。
     *
     * @param fromLeft 比較対象1。
     * @param fromRight 比較対象2。
     * @param fromLongMediumOnly 長中期のみで帯を判定する場合true。
     * @param fromChartPeriod 帯を表示するチャート時間足。
     * @return M5時刻・順位の有効性・帯の状態が同じ場合true。
     */
    bool isSameRankPointRibbon(
        const CurrencyStrengthPairRankPoint &fromLeft,
        const CurrencyStrengthPairRankPoint &fromRight,
        const bool fromLongMediumOnly,
        const ENUM_TIMEFRAMES fromChartPeriod
    ) {
        if (fromLeft.m5BarTime != fromRight.m5BarTime) {
            return false;
        }

        bool leftKnown = CurrencyStrengthRankAndSignal::hasValidRibbonRanks(
            fromLeft, fromLongMediumOnly
        );
        bool rightKnown = CurrencyStrengthRankAndSignal::hasValidRibbonRanks(
            fromRight, fromLongMediumOnly
        );

        if (leftKnown != rightKnown) {
            return false;
        }

        if (!leftKnown) {
            return true;
        }

        return CurrencyStrengthRankAndSignal::getRibbonState(
            fromLeft, rankSignalHighlightDifference, fromLongMediumOnly, fromChartPeriod
        ) == CurrencyStrengthRankAndSignal::getRibbonState(
            fromRight, rankSignalHighlightDifference, fromLongMediumOnly, fromChartPeriod
        );
    }

    /**
     * 時刻の昇順を利用し、再取得範囲より前にある有効なキャッシュ件数を二分探索する。
     *
     * @param fromRangeStartM5BarTime 再取得範囲の開始M5時刻。
     * @return 保持するキャッシュ件数。
     */
    int getCacheKeepCount(const datetime fromRangeStartM5BarTime) {
        return CurrencyStrengthHistoryCache::lowerBound(this.rankPoints, this.rankPointStartIndex, fromRangeStartM5BarTime) - this.rankPointStartIndex;
    }

    /**
     * 指定範囲以降のキャッシュへ、変更・追加された履歴点だけを反映する。
     * 保持部分はコピーせず、必要な配列サイズを確保してから検索結果を反映する。
     * メモリ確保時は予備容量を追加し、少量ずつの履歴追加による再確保を減らす。
     *
     * @param fromRangeStartM5BarTime 置換範囲の開始M5時刻。
     * @param fromPoints 置換する順位履歴。
     * @return キャッシュ更新に成功した場合true。
     */
    bool replaceCacheRange(
        const datetime fromRangeStartM5BarTime,
        CurrencyStrengthPairRankPoint &fromPoints[]
    ) {
        int cachedArraySize = ArraySize(this.rankPoints);
        int keepCount = getCacheKeepCount(fromRangeStartM5BarTime);
        int queriedPointCount = ArraySize(fromPoints);
        int replaceStartIndex = this.rankPointStartIndex + keepCount;
        int nextArraySize = replaceStartIndex + queriedPointCount;

        if (nextArraySize != cachedArraySize
                && ArrayResize(this.rankPoints, nextArraySize, rankPointReserveCount)
                    != nextArraySize) {
            return false;
        }

        for (int i = 0; i < queriedPointCount; i++) {
            int pointIndex = replaceStartIndex + i;

            if (pointIndex < cachedArraySize
                    && isSameRankPoint(this.rankPoints[pointIndex], fromPoints[i])) {
                continue;
            }

            this.rankPoints[pointIndex] = fromPoints[i];
        }

        return true;
    }

    /**
     * 表示期間より古い順位履歴点を参照対象から外し、先頭の前詰めをまとめて行う。
     *
     * @param fromDisplayStartM5BarTime 表示開始M5時刻。
     */
    void pruneRankPoints(const datetime fromDisplayStartM5BarTime) {
        this.rankPointDisplayStartM5BarTime = fromDisplayStartM5BarTime;
        int expiredPointCount = getCacheKeepCount(fromDisplayStartM5BarTime);

        if (expiredPointCount > 0 && context.rankAndRibbonDraw != NULL) {
            context.rankAndRibbonDraw.invalidateDataRange(
                this.rankPoints[this.rankPointStartIndex].m5BarTime,
                this.rankPoints[this.rankPointStartIndex + expiredPointCount - 1].m5BarTime
            );
        }

        this.rankPointStartIndex += expiredPointCount;
        CurrencyStrengthHistoryCache::compact(this.rankPoints, this.rankPointStartIndex);
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_PAIR_RANK_HISTORY_PROVIDER_MQH

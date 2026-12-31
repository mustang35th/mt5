//+------------------------------------------------------------------+
//|                       CurrencyStrengthAllRankHistoryProvider.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_ALL_RANK_HISTORY_PROVIDER_MQH
#define MSTNG_CURRENCY_STRENGTH_ALL_RANK_HISTORY_PROVIDER_MQH

#include <Mstng\Database\Service\CurrencyStrengthYearlyRankQueryService.mqh>
#include <Mstng\Indicator\CurrencyStrengthAllRankHistory\CurrencyStrengthAllRankContext.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthAllRankPoint.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankHistoryNavigation.mqh>

/**
 * 全通貨のM5順位を差分取得し、表示期間のキャッシュと再検索条件を管理する。
 */
class CurrencyStrengthAllRankHistoryProvider {
public:
    /**
     * 初期化前の終了に備えて未使用にする。
     */
    CurrencyStrengthAllRankHistoryProvider() {
        rankQueryService = NULL;
    }

    /**
     * DB照会の条件とキャッシュを初期化する。
     */
    bool initialize(CurrencyStrengthAllRankContext *fromContext, const string fromFileName,
            const bool fromSplit, const bool fromCommon) {
        context = fromContext;
        bool useTesterProfile = usesTesterDatabaseProfile(context.tester);
        calculationVersion =
            CurrencyStrengthCalculationProfile::getCalculationVersion(
                useTesterProfile,
                context.weightMode
            );

        if (usesLiveThenTesterDatabaseProfile()) {
            sourceMode = "LIVE>TESTER";
        } else {
            sourceMode = CurrencyStrengthCalculationProfile::getSourceMode(
                useTesterProfile
            );
        }

        rankQueryService = new CurrencyStrengthYearlyRankQueryService(fromFileName, fromSplit, fromCommon);
        ArrayFree(rankPoints);
        rankPointStartIndex = 0;
        lastQueryTargetM5BarTime = 0;
        lastQueryTickCount = 0;
        rankPointCacheReady = false;
        dataVersion = 0;
        successfulStart = 0;
        successfulTarget = 0;
        queryProblem = "";
        waiting = false;

        return rankQueryService != NULL;
    }

    /**
     * DBを閉じ、次回の検索で接続を開き直す。
     */
    void disconnect() {
        dataVersion = 0;
        if (rankQueryService != NULL) {
            rankQueryService.close();
        }
    }

    /**
     * DBと履歴を解放する。
     */
    void shutdown() {
        disconnect();
        if (rankQueryService != NULL) {
            delete rankQueryService;
            rankQueryService = NULL;
        }

        ArrayFree(rankPoints);
        rankPointStartIndex = 0;
        rankPointCacheReady = false;
    }

    /**
     * 取得元の表示名を返す。
     */
    string sourceTitle() const { return sourceMode; }

    /**
     * 前回値を保持している理由を返す。
     */
    string problem() const { return queryProblem; }

    /**
     * 前後移動用のM5時刻を返す。
     */
    datetime adjacent(const datetime fromTime, const int fromDirection) {
        int index = CurrencyStrengthRankHistoryNavigation::findAdjacentIndex(
            rankPoints, rankPointStartIndex, fromTime, fromDirection);
        if (index < 0) {
            return 0;
        }

        return rankPoints[index].m5BarTime;
    }

    /**
     * 一致する順位を複写し、次の連続検索で使う位置を返す。
     */
    int readPoint(const datetime fromTime, CurrencyStrengthAllRankPoint &fromPoint,
            const int fromPrevious = -1) {
        int index = findRankPointIndex(fromTime, fromPrevious);
        if (index >= 0) {
            fromPoint = rankPoints[index];
        }

        return index;
    }

    /**
     * 期限切れの先頭部分を除いた、有効な順位履歴件数を取得する。
     *
     * @return 有効な順位履歴件数。
     */
    int getRankPointCount() {
        return ArraySize(rankPoints) - rankPointStartIndex;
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
        if (lastQueryTargetM5BarTime <= 0) {
            return true;
        }

        if (fromTester) {
            return fromTargetM5BarTime != lastQueryTargetM5BarTime;
        }

        if (fromTargetM5BarTime != lastQueryTargetM5BarTime) {
            return true;
        }

        ulong currentTickCount = GetTickCount64();
        ulong refreshMilliseconds = (ulong)context.intervalSeconds * 1000;
        if (waiting && refreshMilliseconds > 5000) {
            refreshMilliseconds = 5000;
        }

        return currentTickCount - lastQueryTickCount >= refreshMilliseconds;
    }

    /**
     * 取得結果と末尾の遅延を記録する。エラー回復時は同じ順位でも状態欄を更新する。
     */
    bool refreshRankPoints(const datetime fromStart, const datetime fromTarget,
            datetime &fromChangedStart, bool &fromChanged, const bool fromForce) {
        context.timing.report(context.logger, context.getRankPeriodLabel(), false);
        ulong started = GetMicrosecondCount();
        bool loaded = loadRankPoints(fromStart, fromTarget, fromChangedStart, fromChanged, fromForce);
        context.timing.history.record(started);
        if (!loaded) {
            context.timing.failures++;
            waiting = false;

            return false;
        }

        queryProblem = "";

        int last = ArraySize(rankPoints) - 1;
        waiting = last < rankPointStartIndex || rankPoints[last].m5BarTime != fromTarget
            || !rankPoints[last].isValid();
        if (waiting) {
            context.timing.missing++;
        }

        return true;
    }

private:
    /** インスタンス共通の設定と計測先。 */
    CurrencyStrengthAllRankContext *context;

    /** 年別DBを切り替える照会サービス。 */
    CurrencyStrengthYearlyRankQueryService *rankQueryService;

    /** M5時刻の昇順で保持する履歴。 */
    CurrencyStrengthAllRankPoint rankPoints[];

    /** 期限切れを除いた先頭位置。 */
    int rankPointStartIndex;

    /** DB側の計算仕様の識別子。 */
    string calculationVersion;

    /** 取得元の表示名と単一取得時の検索条件。 */
    string sourceMode;

    /** 直近の検索要求の終端。 */
    datetime lastQueryTargetM5BarTime;

    /** 直近の検索要求の時刻（ミリ秒）。 */
    ulong lastQueryTickCount;

    /** 初回取得に成功した場合true。 */
    bool rankPointCacheReady;

    /** 成功したDB検索の直前に取得した更新番号。 */
    long dataVersion;

    /** 前回成功した検索区間の始端。 */
    datetime successfulStart;

    /** 前回成功した検索区間の終端。 */
    datetime successfulTarget;

    /** DB取得またはキャッシュ更新の失敗理由。 */
    string queryProblem;

    /** 末尾の順位が未確定の場合true。 */
    bool waiting;

    /**
     * テスター用DBプロファイルを参照するか判定する。
     *
     * @param fromRuntimeTester ストラテジーテスターで実行中の場合true。
     * @return テスター用DBを参照する場合true。
     */
    bool usesTesterDatabaseProfile(const bool fromRuntimeTester) {
        if (context.profile
                == CURRENCY_STRENGTH_RANK_DATABASE_PROFILE_TESTER) {
            return true;
        }

        if (context.profile == CURRENCY_STRENGTH_RANK_DATABASE_PROFILE_LIVE) {
            return false;
        }

        return fromRuntimeTester;
    }

    /**
     * LIVE優先・TESTER補完プロファイルか判定する。
     *
     * @return LIVE優先・TESTER補完の場合true。
     */
    bool usesLiveThenTesterDatabaseProfile() {
        return context.profile
            == CURRENCY_STRENGTH_RANK_DATABASE_PROFILE_LIVE_THEN_TESTER;
    }

    /**
     * 現在足を含む直近3本を再確認し、収集が遅れているときは前回末尾から補う。
     */
    datetime getRecheckStart(const datetime fromStart, const datetime fromTarget, const datetime fromLast) {
        if (fromLast < fromStart || fromLast > fromTarget) {
            return fromStart;
        }

        datetime recent = fromTarget - 2 * PeriodSeconds(PERIOD_M5);
        if (recent < fromStart) {
            return fromStart;
        }

        if (fromLast < recent) {
            return fromLast;
        }

        return recent;
    }

    /**
     * 同一接続で正常取得済みの同一区間だけ、更新番号による省略を許す。
     */
    bool canSkipQuery(const bool fromSameConnection, const long fromVersion,
            const datetime fromStart, const datetime fromTarget) {
        return rankPointCacheReady && queryProblem == "" && fromSameConnection
            && fromVersion > 0 && fromVersion == dataVersion
            && fromStart == successfulStart && fromTarget == successfulTarget;
    }

    /**
     * 指定期間の全通貨順位履歴をキャッシュへ反映する。
     *
     * @param fromDisplayStartM5BarTime 表示開始M5時刻。
     * @param fromTargetM5BarTime 表示終端M5時刻。
     * @param fromChangedStartM5BarTime 変更確認範囲の開始M5時刻。
     * @param fromDataChanged 初回取得、表示に使う履歴の変更または期限切れ削除があった場合true。
     * @return DB検索に成功した場合true。
     */
    bool loadRankPoints(
        const datetime fromDisplayStartM5BarTime,
        const datetime fromTargetM5BarTime,
        datetime &fromChangedStartM5BarTime,
        bool &fromDataChanged,
        const bool fromForce
    ) {
        fromDataChanged = false;
        bool fullLoad = fromForce || fromTargetM5BarTime < successfulTarget;
        lastQueryTargetM5BarTime = fromTargetM5BarTime;
        lastQueryTickCount = GetTickCount64();

        datetime queryStartM5BarTime = fromDisplayStartM5BarTime;
        int cachedPointCount = getRankPointCount();

        if (!fullLoad && rankPointCacheReady && cachedPointCount > 0) {
            datetime lastTime = rankPoints[ArraySize(rankPoints) - 1].m5BarTime;
            queryStartM5BarTime = getRecheckStart(fromDisplayStartM5BarTime, fromTargetM5BarTime, lastTime);
        }

        // 読込中にコミットがあった場合に次回必ず取得するため、検索前の番号を使う。
        bool sameConnection = false;
        long version = 0;
        if (!fullLoad && !context.tester) {
            version = rankQueryService.getObservationDataVersion(
                queryStartM5BarTime, fromTargetM5BarTime, sameConnection
            );
        }

        if (canSkipQuery(sameConnection, version, queryStartM5BarTime, fromTargetM5BarTime)) {
            context.timing.unchanged++;

            return true;
        }

        CurrencyStrengthAllRankPoint queriedPoints[];
        // 検索範囲の両端のM5足と従来の余裕1件を含め、DAOの予約容量を抑える。
        long queryRangeSeconds = (long)fromTargetM5BarTime - (long)queryStartM5BarTime;
        int maximumPointCount = (int)(queryRangeSeconds / PeriodSeconds(PERIOD_M5)) + 2;

        ENUM_CURRENCY_STRENGTH_PAIR_RANK_QUERY_STATUS queryStatus =
            CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR;

        if (usesLiveThenTesterDatabaseProfile()) {
            queryStatus = rankQueryService.findAllRankPointsInRangePreferLive(
                queryStartM5BarTime,
                fromTargetM5BarTime,
                calculationVersion,
                AccountInfoString(ACCOUNT_SERVER),
                AccountInfoInteger(ACCOUNT_LOGIN),
                maximumPointCount,
                queriedPoints
            );
        } else {
            queryStatus = rankQueryService.findAllRankPointsInRange(
                queryStartM5BarTime,
                fromTargetM5BarTime,
                calculationVersion,
                sourceMode,
                AccountInfoString(ACCOUNT_SERVER),
                AccountInfoInteger(ACCOUNT_LOGIN),
                maximumPointCount,
                queriedPoints
            );
        }

        if (queryStatus == CURRENCY_STRENGTH_PAIR_RANK_QUERY_DATABASE_NOT_FOUND) {
            queryProblem = "DBなし";

            return false;
        }

        if (queryStatus == CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR) {
            queryProblem = "取得失敗";
            context.logger.error(
                __FUNCTION__,
                StringFormat(
                    "all-rank history query failed. from=%s to=%s",
                    TimeToString(queryStartM5BarTime, TIME_DATE | TIME_MINUTES),
                    TimeToString(fromTargetM5BarTime, TIME_DATE | TIME_MINUTES)
                )
            );

            return false;
        }

        bool initialLoad = !rankPointCacheReady;
        bool displayRangeChanged = false;
        bool rangeChanged = isCacheRangeChanged(
            queryStartM5BarTime,
            queriedPoints,
            displayRangeChanged
        );

        if (rangeChanged && !replaceCacheRange(queryStartM5BarTime, queriedPoints)) {
            queryProblem = "更新失敗";
            context.logger.error(__FUNCTION__, "all-rank point cache update failed");

            return false;
        }

        int pointCountBeforePrune = getRankPointCount();
        pruneRankPoints(fromDisplayStartM5BarTime);
        rankPointCacheReady = true;
        dataVersion = version;
        successfulStart = queryStartM5BarTime;
        successfulTarget = fromTargetM5BarTime;
        fromDataChanged = initialLoad || displayRangeChanged
            || pointCountBeforePrune != getRankPointCount();
        fromChangedStartM5BarTime = fromTargetM5BarTime;

        if (initialLoad) {
            context.logger.info(
                __FUNCTION__,
                StringFormat(
                    "all-rank history loaded. sourceMode=%s points=%d "
                    + "from=%s to=%s",
                    sourceMode,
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

        if (displayRangeChanged) {
            fromChangedStartM5BarTime = queryStartM5BarTime;
        }

        return true;
    }

    /**
     * 再取得範囲の内容が現在のキャッシュと異なるか判定する。
     *
     * @param fromRangeStartM5BarTime 再取得範囲の開始M5時刻。
     * @param fromPoints 再取得した全通貨順位点。
     * @param fromDisplayChanged 件数・M5時刻・順位・取得元・有効性が異なる場合true。
     * @return 管理情報を含めて異なる場合true。
     */
    bool isCacheRangeChanged(
        const datetime fromRangeStartM5BarTime,
        CurrencyStrengthAllRankPoint &fromPoints[],
        bool &fromDisplayChanged
    ) {
        fromDisplayChanged = false;
        int keepCount = getCacheKeepCount(fromRangeStartM5BarTime);
        int cachedTailCount = getRankPointCount() - keepCount;
        int queriedPointCount = ArraySize(fromPoints);
        int replaceStartIndex = rankPointStartIndex + keepCount;

        if (cachedTailCount != queriedPointCount) {
            fromDisplayChanged = true;

            return true;
        }

        bool cacheChanged = false;

        for (int i = 0; i < queriedPointCount; i++) {
            if (rankPoints[replaceStartIndex + i].isSame(fromPoints[i])) {
                continue;
            }

            cacheChanged = true;

            if (!isSameRankPointDisplay(rankPoints[replaceStartIndex + i], fromPoints[i])) {
                fromDisplayChanged = true;

                return true;
            }

            // 管理情報だけの変更でも、後続行の表示に使う内容の比較は続ける。
        }

        return cacheChanged;
    }

    /**
     * 2つの全通貨順位点の表示に使う内容が同じか判定する。
     *
     * @param fromLeft 比較対象1。
     * @param fromRight 比較対象2。
     * @return M5時刻・全順位・取得元・履歴の有効性が同じ場合true。
     */
    bool isSameRankPointDisplay(
        const CurrencyStrengthAllRankPoint &fromLeft,
        const CurrencyStrengthAllRankPoint &fromRight
    ) {
        return fromLeft.m5BarTime == fromRight.m5BarTime
            && fromLeft.sourceMode == fromRight.sourceMode
            && fromLeft.usdLongMediumTermAverageRank == fromRight.usdLongMediumTermAverageRank
            && fromLeft.usdMediumShortTermAverageRank == fromRight.usdMediumShortTermAverageRank
            && fromLeft.jpyLongMediumTermAverageRank == fromRight.jpyLongMediumTermAverageRank
            && fromLeft.jpyMediumShortTermAverageRank == fromRight.jpyMediumShortTermAverageRank
            && fromLeft.eurLongMediumTermAverageRank == fromRight.eurLongMediumTermAverageRank
            && fromLeft.eurMediumShortTermAverageRank == fromRight.eurMediumShortTermAverageRank
            && fromLeft.gbpLongMediumTermAverageRank == fromRight.gbpLongMediumTermAverageRank
            && fromLeft.gbpMediumShortTermAverageRank == fromRight.gbpMediumShortTermAverageRank
            && fromLeft.audLongMediumTermAverageRank == fromRight.audLongMediumTermAverageRank
            && fromLeft.audMediumShortTermAverageRank == fromRight.audMediumShortTermAverageRank
            && fromLeft.nzdLongMediumTermAverageRank == fromRight.nzdLongMediumTermAverageRank
            && fromLeft.nzdMediumShortTermAverageRank == fromRight.nzdMediumShortTermAverageRank
            && fromLeft.cadLongMediumTermAverageRank == fromRight.cadLongMediumTermAverageRank
            && fromLeft.cadMediumShortTermAverageRank == fromRight.cadMediumShortTermAverageRank
            && fromLeft.chfLongMediumTermAverageRank == fromRight.chfLongMediumTermAverageRank
            && fromLeft.chfMediumShortTermAverageRank == fromRight.chfMediumShortTermAverageRank
            && fromLeft.isValid() == fromRight.isValid();
    }

    /**
     * 時刻の昇順を利用し、再取得範囲より前にある有効なキャッシュ件数を二分探索する。
     *
     * @param fromRangeStartM5BarTime 再取得範囲の開始M5時刻。
     * @return 保持するキャッシュ件数。
     */
    int getCacheKeepCount(const datetime fromRangeStartM5BarTime) {
        int leftIndex = rankPointStartIndex;
        int rightIndex = ArraySize(rankPoints);

        while (leftIndex < rightIndex) {
            int middleIndex = leftIndex + (rightIndex - leftIndex) / 2;

            if (rankPoints[middleIndex].m5BarTime < fromRangeStartM5BarTime) {
                leftIndex = middleIndex + 1;
            } else {
                rightIndex = middleIndex;
            }
        }

        return leftIndex - rankPointStartIndex;
    }

    /**
     * 指定範囲以降のキャッシュへ、変更・追加された履歴点だけを反映する。
     * 保持部分はコピーせず、必要な配列サイズを確保してから検索結果を反映する。
     * メモリ確保時は予備容量を追加し、少量ずつの履歴追加による再確保を減らす。
     *
     * @param fromRangeStartM5BarTime 置換範囲の開始M5時刻。
     * @param fromPoints 置換する全通貨順位点。
     * @return キャッシュ更新に成功した場合true。
     */
    bool replaceCacheRange(
        const datetime fromRangeStartM5BarTime,
        CurrencyStrengthAllRankPoint &fromPoints[]
    ) {
        const int rankPointReserveCount = 288;
        int cachedArraySize = ArraySize(rankPoints);
        int keepCount = getCacheKeepCount(fromRangeStartM5BarTime);
        int queriedPointCount = ArraySize(fromPoints);
        int replaceStartIndex = rankPointStartIndex + keepCount;
        int nextArraySize = replaceStartIndex + queriedPointCount;

        if (nextArraySize != cachedArraySize
                && ArrayResize(rankPoints, nextArraySize, rankPointReserveCount)
                    != nextArraySize) {
            return false;
        }

        for (int i = 0; i < queriedPointCount; i++) {
            int pointIndex = replaceStartIndex + i;

            if (pointIndex < cachedArraySize && rankPoints[pointIndex].isSame(fromPoints[i])) {
                continue;
            }

            rankPoints[pointIndex] = fromPoints[i];
        }

        return true;
    }

    /**
     * 表示期間より古い全通貨順位点を参照対象から外し、先頭の前詰めをまとめて行う。
     *
     * @param fromDisplayStartM5BarTime 表示開始M5時刻。
     */
    void pruneRankPoints(const datetime fromDisplayStartM5BarTime) {
        const int rankPointCompactThreshold = 288;
        rankPointStartIndex += getCacheKeepCount(fromDisplayStartM5BarTime);

        if (rankPointStartIndex <= 0) {
            return;
        }

        int nextPointCount = getRankPointCount();

        if (nextPointCount <= 0) {
            ArrayFree(rankPoints);
            rankPointStartIndex = 0;

            return;
        }

        if (rankPointStartIndex < rankPointCompactThreshold
                && rankPointStartIndex < nextPointCount) {
            return;
        }

        for (int i = 0; i < nextPointCount; i++) {
            rankPoints[i] = rankPoints[rankPointStartIndex + i];
        }

        if (ArrayResize(rankPoints, nextPointCount) != nextPointCount) {
            // 縮小失敗時は配列サイズが変わらないため、有効履歴を後ろから元の位置へ戻す。
            for (int i = nextPointCount - 1; i >= 0; i--) {
                rankPoints[rankPointStartIndex + i] = rankPoints[i];
            }

            return;
        }

        rankPointStartIndex = 0;
    }

    /**
     * M5時刻が完全一致する全通貨順位点を二分検索する。
     * 新しい足から古い足へ処理する場合、前回位置の1件前が完全一致すれば再利用する。
     *
     * @param fromM5BarTime 検索対象M5時刻。
     * @param fromPreviousPointIndex 同じ更新処理内の前回検索位置。単発検索や初回は-1。
     * @return 一致した配列位置。存在しない場合は-1。
     */
    int findRankPointIndex(
        const datetime fromM5BarTime,
        const int fromPreviousPointIndex = -1
    ) {
        int leftIndex = rankPointStartIndex;
        int rightIndex = ArraySize(rankPoints) - 1;

        if (fromPreviousPointIndex > leftIndex && fromPreviousPointIndex <= rightIndex
                && rankPoints[fromPreviousPointIndex - 1].m5BarTime == fromM5BarTime) {
            return fromPreviousPointIndex - 1;
        }

        while (leftIndex <= rightIndex) {
            int middleIndex = leftIndex + ((rightIndex - leftIndex) / 2);
            datetime pointM5BarTime = rankPoints[middleIndex].m5BarTime;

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
};

#endif // MSTNG_CURRENCY_STRENGTH_ALL_RANK_HISTORY_PROVIDER_MQH

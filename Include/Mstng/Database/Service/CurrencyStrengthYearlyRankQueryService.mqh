//+------------------------------------------------------------------+
//|                       CurrencyStrengthYearlyRankQueryService.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_CURRENCY_STRENGTH_YEARLY_RANK_QUERY_SERVICE_MQH
#define MSTNG_CURRENCY_STRENGTH_YEARLY_RANK_QUERY_SERVICE_MQH

#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Database\CurrencyStrengthDatabaseFileResolver.mqh>
#include <Mstng\Database\Dao\Strength\CurrencyStrengthResultDao.mqh>
#include <Mstng\Database\SqliteDatabase.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Strength\CurrencyStrengthCalculationProfile.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthAllRankPoint.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthPairRankInfo.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthPairRankPoint.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankInfo.mqh>

/**
 * M5バー時刻の年に応じて通貨強弱順位の参照元DBを切り替えるサービス。
 *
 * データベースは読み取り専用で開き、テーブル作成や移行は行わない。
 * 対象年に該当レコードがない場合は前年DBも検索する。
 */
class CurrencyStrengthYearlyRankQueryService {
public:
    /**
     * 参照元設定を指定して初期化する。
     *
     * @param fromBaseFileName 年を付与する前のファイル名。
     * @param fromSplitByYear 年単位で分割する場合true。
     * @param fromUseCommonFolder 共有フォルダを使用する場合true。
     */
    CurrencyStrengthYearlyRankQueryService(
        const string fromBaseFileName,
        const bool fromSplitByYear,
        const bool fromUseCommonFolder
    ) {
        this.baseFileName = fromBaseFileName;
        this.splitByYear = fromSplitByYear;
        this.useCommonFolder = fromUseCommonFolder;
        this.activeYear = 0;
        this.activeFileName = "";
        this.database = NULL;
        this.retainedDatabase = NULL;
        this.retainedFileName = "";
        this.logger.setLevel(LOG_INFO);
    }

    /**
     * デストラクタ。
     */
    ~CurrencyStrengthYearlyRankQueryService() {
        this.close();
    }

    /**
     * 指定時刻以前の最新完全集計から通貨ペアの順位を取得する。
     *
     * @param fromTargetM5BarTime 検索上限となるM5バー時刻。
     * @param fromCalculationVersion 集計ルール識別子。
     * @param fromSourceMode 集計実行モード。
     * @param fromSourceServer 集計元の取引サーバー名。
     * @param fromSourceLogin 集計元の口座ログイン番号。
     * @param fromBaseCurrency 基軸通貨。
     * @param fromQuoteCurrency 決済通貨。
     * @param fromInfo 取得結果の格納先。
     * @return 通貨ペア順位検索の結果状態。
     */
    ENUM_CURRENCY_STRENGTH_PAIR_RANK_QUERY_STATUS findLatestPairRanksAtOrBefore(
        const datetime fromTargetM5BarTime,
        const string fromCalculationVersion,
        const string fromSourceMode,
        const string fromSourceServer,
        const long fromSourceLogin,
        const string fromBaseCurrency,
        const string fromQuoteCurrency,
        CurrencyStrengthPairRankInfo &fromInfo
    ) {
        fromInfo.reset();
        int targetYear = CurrencyStrengthDatabaseFileResolver::getYear(
            fromTargetM5BarTime
        );
        bool databaseExists = false;

        if (!this.openFor(fromTargetM5BarTime, databaseExists, true)) {
            return CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR;
        }

        ENUM_CURRENCY_STRENGTH_PAIR_RANK_QUERY_STATUS currentYearStatus =
            CURRENCY_STRENGTH_PAIR_RANK_QUERY_DATABASE_NOT_FOUND;

        if (databaseExists) {
            currentYearStatus = this.findLatestPairRanksInActiveDatabase(
                fromTargetM5BarTime,
                fromCalculationVersion,
                fromSourceMode,
                fromSourceServer,
                fromSourceLogin,
                fromBaseCurrency,
                fromQuoteCurrency,
                fromInfo
            );
        }

        if (currentYearStatus == CURRENCY_STRENGTH_PAIR_RANK_QUERY_FOUND
                || currentYearStatus == CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR
                || !this.splitByYear
                || targetYear <= 1970) {
            return currentYearStatus;
        }

        bool previousDatabaseExists = false;

        if (!this.openForYear(targetYear - 1, previousDatabaseExists, true)) {
            return CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR;
        }

        ENUM_CURRENCY_STRENGTH_PAIR_RANK_QUERY_STATUS previousYearStatus =
            CURRENCY_STRENGTH_PAIR_RANK_QUERY_DATABASE_NOT_FOUND;

        if (previousDatabaseExists) {
            previousYearStatus = this.findLatestPairRanksInActiveDatabase(
                fromTargetM5BarTime,
                fromCalculationVersion,
                fromSourceMode,
                fromSourceServer,
                fromSourceLogin,
                fromBaseCurrency,
                fromQuoteCurrency,
                fromInfo
            );
        }

        if (previousYearStatus == CURRENCY_STRENGTH_PAIR_RANK_QUERY_FOUND
                || previousYearStatus == CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR) {
            return previousYearStatus;
        }

        if (currentYearStatus == CURRENCY_STRENGTH_PAIR_RANK_QUERY_RECORD_NOT_FOUND
                || previousYearStatus
                    == CURRENCY_STRENGTH_PAIR_RANK_QUERY_RECORD_NOT_FOUND) {
            return CURRENCY_STRENGTH_PAIR_RANK_QUERY_RECORD_NOT_FOUND;
        }

        return CURRENCY_STRENGTH_PAIR_RANK_QUERY_DATABASE_NOT_FOUND;
    }

    /**
     * 指定時刻以前の最新順位をLIVE優先で取得する。
     *
     * LIVEとTESTERのうちM5バー時刻が新しい結果を採用し、
     * 同じM5バー時刻に両方ある場合はLIVEを採用する。
     *
     * @param fromTargetM5BarTime 検索上限となるM5バー時刻。
     * @param fromCalculationVersion 集計ルール識別子。
     * @param fromSourceServer 集計元の取引サーバー名。
     * @param fromSourceLogin 集計元の口座ログイン番号。
     * @param fromBaseCurrency 基軸通貨。
     * @param fromQuoteCurrency 決済通貨。
     * @param fromInfo 取得結果の格納先。
     * @return 通貨ペア順位検索の結果状態。
     */
    ENUM_CURRENCY_STRENGTH_PAIR_RANK_QUERY_STATUS findLatestPairRanksAtOrBeforePreferLive(
        const datetime fromTargetM5BarTime,
        const string fromCalculationVersion,
        const string fromSourceServer,
        const long fromSourceLogin,
        const string fromBaseCurrency,
        const string fromQuoteCurrency,
        CurrencyStrengthPairRankInfo &fromInfo
    ) {
        fromInfo.reset();

        CurrencyStrengthPairRankInfo liveInfo;
        ENUM_CURRENCY_STRENGTH_PAIR_RANK_QUERY_STATUS liveStatus =
            this.findLatestPairRanksAtOrBefore(
                fromTargetM5BarTime,
                fromCalculationVersion,
                CurrencyStrengthCalculationProfile::getSourceMode(false),
                fromSourceServer,
                fromSourceLogin,
                fromBaseCurrency,
                fromQuoteCurrency,
                liveInfo
            );

        if (liveStatus == CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR) {
            return liveStatus;
        }

        CurrencyStrengthPairRankInfo testerInfo;
        ENUM_CURRENCY_STRENGTH_PAIR_RANK_QUERY_STATUS testerStatus =
            this.findLatestPairRanksAtOrBefore(
                fromTargetM5BarTime,
                fromCalculationVersion,
                CurrencyStrengthCalculationProfile::getSourceMode(true),
                fromSourceServer,
                fromSourceLogin,
                fromBaseCurrency,
                fromQuoteCurrency,
                testerInfo
            );

        if (testerStatus == CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR) {
            return testerStatus;
        }

        if (liveStatus == CURRENCY_STRENGTH_PAIR_RANK_QUERY_FOUND
                && testerStatus == CURRENCY_STRENGTH_PAIR_RANK_QUERY_FOUND) {
            if (testerInfo.m5BarTime > liveInfo.m5BarTime) {
                fromInfo = testerInfo;
            } else {
                fromInfo = liveInfo;
            }

            return CURRENCY_STRENGTH_PAIR_RANK_QUERY_FOUND;
        }

        if (liveStatus == CURRENCY_STRENGTH_PAIR_RANK_QUERY_FOUND) {
            fromInfo = liveInfo;

            return liveStatus;
        }

        if (testerStatus == CURRENCY_STRENGTH_PAIR_RANK_QUERY_FOUND) {
            fromInfo = testerInfo;

            return testerStatus;
        }

        return this.combineNotFoundStatuses(liveStatus, testerStatus);
    }

    /**
     * 現在開いているDBから指定した集計IDの全通貨順位を取得する。
     *
     * @param fromRunId 取得対象の集計ID。
     * @param fromRanks 取得結果の格納先。
     * @return 通貨順位検索の結果状態。
     */
    ENUM_CURRENCY_STRENGTH_PAIR_RANK_QUERY_STATUS findRanksByRunId(
        const long fromRunId,
        CurrencyStrengthRankInfo &fromRanks[]
    ) {
        ArrayResize(fromRanks, 0);

        if (this.database == NULL || !this.database.isOpen()) {
            return CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR;
        }

        CurrencyStrengthResultDao resultDao(this.database.getHandle());
        bool isFound = false;

        if (!resultDao.findRanksByRunId(
            fromRunId,
            fromRanks,
            isFound
        )) {
            return CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR;
        }

        if (!isFound) {
            return CURRENCY_STRENGTH_PAIR_RANK_QUERY_RECORD_NOT_FOUND;
        }

        return CURRENCY_STRENGTH_PAIR_RANK_QUERY_FOUND;
    }

    /**
     * 指定期間の完全集計から全8通貨の順位を時刻昇順で取得する。
     *
     * 同一年の検索は結果配列へ直接取得し、年別作業配列からのコピーを省く。
     * 年別分割を使用している場合は、開始年から終了年までのDBを
     * 読み取り専用で順番に参照する。存在しない年のDBはスキップする。
     *
     * @param fromStartM5BarTime 検索開始となるM5バー時刻。
     * @param fromEndM5BarTime 検索終了となるM5バー時刻。
     * @param fromCalculationVersion 集計ルール識別子。
     * @param fromSourceMode 集計実行モード。
     * @param fromSourceServer 集計元の取引サーバー名。
     * @param fromSourceLogin 集計元の口座ログイン番号。
     * @param fromMaximumPointCount 取得を許可する最大件数。
     * @param fromPoints 取得結果の格納先。
     * @return 順位検索の結果状態。
     */
    ENUM_CURRENCY_STRENGTH_PAIR_RANK_QUERY_STATUS findAllRankPointsInRange(
        const datetime fromStartM5BarTime,
        const datetime fromEndM5BarTime,
        const string fromCalculationVersion,
        const string fromSourceMode,
        const string fromSourceServer,
        const long fromSourceLogin,
        const int fromMaximumPointCount,
        CurrencyStrengthAllRankPoint &fromPoints[]
    ) {
        ArrayResize(fromPoints, 0);

        if (fromStartM5BarTime <= 0
                || fromEndM5BarTime < fromStartM5BarTime
                || fromCalculationVersion == ""
                || fromSourceMode == ""
                || fromMaximumPointCount <= 0) {
            this.logger.error(__FUNCTION__, "search condition is invalid.");

            return CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR;
        }

        int startYear = CurrencyStrengthDatabaseFileResolver::getYear(
            fromStartM5BarTime
        );
        int endYear = CurrencyStrengthDatabaseFileResolver::getYear(
            fromEndM5BarTime
        );

        if (startYear <= 0 || endYear < startYear) {
            this.logger.error(__FUNCTION__, "search year is invalid.");

            return CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR;
        }

        bool databaseExists = false;

        if (!this.splitByYear || startYear == endYear) {
            if (!this.openFor(fromEndM5BarTime, databaseExists)) {
                return CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR;
            }

            if (!databaseExists) {
                return CURRENCY_STRENGTH_PAIR_RANK_QUERY_DATABASE_NOT_FOUND;
            }

            if (!this.findAllRankPointsInActiveDatabase(
                fromStartM5BarTime,
                fromEndM5BarTime,
                fromCalculationVersion,
                fromSourceMode,
                fromSourceServer,
                fromSourceLogin,
                fromMaximumPointCount,
                fromPoints
            )) {
                ArrayResize(fromPoints, 0);

                return CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR;
            }

            if (ArraySize(fromPoints) > fromMaximumPointCount) {
                this.logPointLimitExceeded(
                    fromStartM5BarTime,
                    fromEndM5BarTime,
                    fromMaximumPointCount
                );
                ArrayResize(fromPoints, 0);

                return CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR;
            }

            if (ArraySize(fromPoints) == 0) {
                return CURRENCY_STRENGTH_PAIR_RANK_QUERY_RECORD_NOT_FOUND;
            }

            return CURRENCY_STRENGTH_PAIR_RANK_QUERY_FOUND;
        }

        bool anyDatabaseExists = false;

        for (int year = startYear; year <= endYear; year++) {
            databaseExists = false;

            if (!this.openForYear(year, databaseExists)) {
                ArrayResize(fromPoints, 0);

                return CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR;
            }

            if (!databaseExists) {
                continue;
            }

            anyDatabaseExists = true;
            int currentPointCount = ArraySize(fromPoints);
            int remainingPointCount = (
                fromMaximumPointCount - currentPointCount
            );
            CurrencyStrengthAllRankPoint yearPoints[];

            if (!this.findAllRankPointsInActiveDatabase(
                fromStartM5BarTime,
                fromEndM5BarTime,
                fromCalculationVersion,
                fromSourceMode,
                fromSourceServer,
                fromSourceLogin,
                remainingPointCount,
                yearPoints
            )) {
                ArrayResize(fromPoints, 0);

                return CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR;
            }

            if (ArraySize(yearPoints) > remainingPointCount) {
                this.logPointLimitExceeded(
                    fromStartM5BarTime,
                    fromEndM5BarTime,
                    fromMaximumPointCount
                );
                ArrayResize(fromPoints, 0);

                return CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR;
            }

            if (!this.appendAllRankPoints(fromPoints, yearPoints)) {
                ArrayResize(fromPoints, 0);

                return CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR;
            }
        }

        if (ArraySize(fromPoints) > 0) {
            return CURRENCY_STRENGTH_PAIR_RANK_QUERY_FOUND;
        }

        if (anyDatabaseExists) {
            return CURRENCY_STRENGTH_PAIR_RANK_QUERY_RECORD_NOT_FOUND;
        }

        return CURRENCY_STRENGTH_PAIR_RANK_QUERY_DATABASE_NOT_FOUND;
    }

    /**
     * 指定期間の全8通貨順位をLIVE優先で時刻昇順に取得する。
     *
     * 同じM5バー時刻にLIVEとTESTERの両方がある場合はLIVEの
     * スナップショット全体を採用し、LIVEがない時刻だけTESTERで補完する。
     *
     * @param fromStartM5BarTime 検索開始となるM5バー時刻。
     * @param fromEndM5BarTime 検索終了となるM5バー時刻。
     * @param fromCalculationVersion 集計ルール識別子。
     * @param fromSourceServer 集計元の取引サーバー名。
     * @param fromSourceLogin 集計元の口座ログイン番号。
     * @param fromMaximumPointCount 取得を許可する最大件数。
     * @param fromPoints 取得結果の格納先。
     * @return 順位検索の結果状態。
     */
    ENUM_CURRENCY_STRENGTH_PAIR_RANK_QUERY_STATUS findAllRankPointsInRangePreferLive(
        const datetime fromStartM5BarTime,
        const datetime fromEndM5BarTime,
        const string fromCalculationVersion,
        const string fromSourceServer,
        const long fromSourceLogin,
        const int fromMaximumPointCount,
        CurrencyStrengthAllRankPoint &fromPoints[]
    ) {
        ArrayResize(fromPoints, 0);

        CurrencyStrengthAllRankPoint livePoints[];
        ENUM_CURRENCY_STRENGTH_PAIR_RANK_QUERY_STATUS liveStatus =
            this.findAllRankPointsInRange(
                fromStartM5BarTime,
                fromEndM5BarTime,
                fromCalculationVersion,
                CurrencyStrengthCalculationProfile::getSourceMode(false),
                fromSourceServer,
                fromSourceLogin,
                fromMaximumPointCount,
                livePoints
            );

        if (liveStatus == CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR) {
            return liveStatus;
        }

        CurrencyStrengthAllRankPoint testerPoints[];
        ENUM_CURRENCY_STRENGTH_PAIR_RANK_QUERY_STATUS testerStatus =
            this.findAllRankPointsInRange(
                fromStartM5BarTime,
                fromEndM5BarTime,
                fromCalculationVersion,
                CurrencyStrengthCalculationProfile::getSourceMode(true),
                fromSourceServer,
                fromSourceLogin,
                fromMaximumPointCount,
                testerPoints
            );

        if (testerStatus == CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR) {
            return testerStatus;
        }

        if (!this.mergeAllRankPointsPreferLive(
            livePoints,
            testerPoints,
            fromStartM5BarTime,
            fromEndM5BarTime,
            fromMaximumPointCount,
            fromPoints
        )) {
            ArrayResize(fromPoints, 0);

            return CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR;
        }

        if (ArraySize(fromPoints) > 0) {
            return CURRENCY_STRENGTH_PAIR_RANK_QUERY_FOUND;
        }

        return this.combineNotFoundStatuses(liveStatus, testerStatus);
    }

    /**
     * 指定期間の完全集計から通貨ペアの順位を時刻昇順で取得する。
     *
     * 同一年の検索は結果配列へ直接取得し、年別作業配列からのコピーを省く。
     * 年別分割を使用している場合は、開始年から終了年までのDBを
     * 読み取り専用で順番に参照する。存在しない年のDBはスキップする。
     *
     * @param fromStartM5BarTime 検索開始となるM5バー時刻。
     * @param fromEndM5BarTime 検索終了となるM5バー時刻。
     * @param fromCalculationVersion 集計ルール識別子。
     * @param fromSourceMode 集計実行モード。
     * @param fromSourceServer 集計元の取引サーバー名。
     * @param fromSourceLogin 集計元の口座ログイン番号。
     * @param fromBaseCurrency 基軸通貨。
     * @param fromQuoteCurrency 決済通貨。
     * @param fromMaximumPointCount 取得を許可する最大件数。
     * @param fromPoints 取得結果の格納先。
     * @return 通貨ペア順位検索の結果状態。
     */
    ENUM_CURRENCY_STRENGTH_PAIR_RANK_QUERY_STATUS findPairRankPointsInRange(
        const datetime fromStartM5BarTime,
        const datetime fromEndM5BarTime,
        const string fromCalculationVersion,
        const string fromSourceMode,
        const string fromSourceServer,
        const long fromSourceLogin,
        const string fromBaseCurrency,
        const string fromQuoteCurrency,
        const int fromMaximumPointCount,
        CurrencyStrengthPairRankPoint &fromPoints[]
    ) {
        ArrayResize(fromPoints, 0);

        if (fromStartM5BarTime <= 0
                || fromEndM5BarTime < fromStartM5BarTime
                || fromCalculationVersion == ""
                || fromSourceMode == ""
                || fromBaseCurrency == ""
                || fromQuoteCurrency == ""
                || fromMaximumPointCount <= 0) {
            this.logger.error(__FUNCTION__, "search condition is invalid.");

            return CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR;
        }

        int startYear = CurrencyStrengthDatabaseFileResolver::getYear(
            fromStartM5BarTime
        );
        int endYear = CurrencyStrengthDatabaseFileResolver::getYear(
            fromEndM5BarTime
        );

        if (startYear <= 0 || endYear < startYear) {
            this.logger.error(__FUNCTION__, "search year is invalid.");

            return CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR;
        }

        bool databaseExists = false;

        if (!this.splitByYear || startYear == endYear) {
            if (!this.openFor(fromEndM5BarTime, databaseExists)) {
                return CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR;
            }

            if (!databaseExists) {
                return CURRENCY_STRENGTH_PAIR_RANK_QUERY_DATABASE_NOT_FOUND;
            }

            if (!this.findPairRankPointsInActiveDatabase(
                fromStartM5BarTime,
                fromEndM5BarTime,
                fromCalculationVersion,
                fromSourceMode,
                fromSourceServer,
                fromSourceLogin,
                fromBaseCurrency,
                fromQuoteCurrency,
                fromMaximumPointCount,
                fromPoints
            )) {
                ArrayResize(fromPoints, 0);

                return CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR;
            }

            if (ArraySize(fromPoints) > fromMaximumPointCount) {
                this.logPointLimitExceeded(
                    fromStartM5BarTime,
                    fromEndM5BarTime,
                    fromMaximumPointCount
                );
                ArrayResize(fromPoints, 0);

                return CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR;
            }

            if (ArraySize(fromPoints) == 0) {
                return CURRENCY_STRENGTH_PAIR_RANK_QUERY_RECORD_NOT_FOUND;
            }

            return CURRENCY_STRENGTH_PAIR_RANK_QUERY_FOUND;
        }

        bool anyDatabaseExists = false;

        for (int year = startYear; year <= endYear; year++) {
            databaseExists = false;

            if (!this.openForYear(year, databaseExists)) {
                ArrayResize(fromPoints, 0);

                return CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR;
            }

            if (!databaseExists) {
                continue;
            }

            anyDatabaseExists = true;
            int currentPointCount = ArraySize(fromPoints);
            int remainingPointCount = (
                fromMaximumPointCount - currentPointCount
            );
            CurrencyStrengthPairRankPoint yearPoints[];

            if (!this.findPairRankPointsInActiveDatabase(
                fromStartM5BarTime,
                fromEndM5BarTime,
                fromCalculationVersion,
                fromSourceMode,
                fromSourceServer,
                fromSourceLogin,
                fromBaseCurrency,
                fromQuoteCurrency,
                remainingPointCount,
                yearPoints
            )) {
                ArrayResize(fromPoints, 0);

                return CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR;
            }

            if (ArraySize(yearPoints) > remainingPointCount) {
                this.logPointLimitExceeded(
                    fromStartM5BarTime,
                    fromEndM5BarTime,
                    fromMaximumPointCount
                );
                ArrayResize(fromPoints, 0);

                return CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR;
            }

            if (!this.appendPoints(fromPoints, yearPoints)) {
                ArrayResize(fromPoints, 0);

                return CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR;
            }
        }

        if (ArraySize(fromPoints) > 0) {
            return CURRENCY_STRENGTH_PAIR_RANK_QUERY_FOUND;
        }

        if (anyDatabaseExists) {
            return CURRENCY_STRENGTH_PAIR_RANK_QUERY_RECORD_NOT_FOUND;
        }

        return CURRENCY_STRENGTH_PAIR_RANK_QUERY_DATABASE_NOT_FOUND;
    }

    /**
     * 指定期間の順位をLIVE優先で時刻昇順に取得する。
     *
     * 同じM5バー時刻にLIVEとTESTERの両方がある場合はLIVEを採用し、
     * LIVEがないM5バー時刻はTESTERで補完する。
     *
     * @param fromStartM5BarTime 検索開始となるM5バー時刻。
     * @param fromEndM5BarTime 検索終了となるM5バー時刻。
     * @param fromCalculationVersion 集計ルール識別子。
     * @param fromSourceServer 集計元の取引サーバー名。
     * @param fromSourceLogin 集計元の口座ログイン番号。
     * @param fromBaseCurrency 基軸通貨。
     * @param fromQuoteCurrency 決済通貨。
     * @param fromMaximumPointCount 取得を許可する最大件数。
     * @param fromPoints 取得結果の格納先。
     * @return 通貨ペア順位検索の結果状態。
     */
    ENUM_CURRENCY_STRENGTH_PAIR_RANK_QUERY_STATUS findPairRankPointsInRangePreferLive(
        const datetime fromStartM5BarTime,
        const datetime fromEndM5BarTime,
        const string fromCalculationVersion,
        const string fromSourceServer,
        const long fromSourceLogin,
        const string fromBaseCurrency,
        const string fromQuoteCurrency,
        const int fromMaximumPointCount,
        CurrencyStrengthPairRankPoint &fromPoints[]
    ) {
        ArrayResize(fromPoints, 0);

        CurrencyStrengthPairRankPoint livePoints[];
        ENUM_CURRENCY_STRENGTH_PAIR_RANK_QUERY_STATUS liveStatus =
            this.findPairRankPointsInRange(
                fromStartM5BarTime,
                fromEndM5BarTime,
                fromCalculationVersion,
                CurrencyStrengthCalculationProfile::getSourceMode(false),
                fromSourceServer,
                fromSourceLogin,
                fromBaseCurrency,
                fromQuoteCurrency,
                fromMaximumPointCount,
                livePoints
            );

        if (liveStatus == CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR) {
            return liveStatus;
        }

        CurrencyStrengthPairRankPoint testerPoints[];
        ENUM_CURRENCY_STRENGTH_PAIR_RANK_QUERY_STATUS testerStatus =
            this.findPairRankPointsInRange(
                fromStartM5BarTime,
                fromEndM5BarTime,
                fromCalculationVersion,
                CurrencyStrengthCalculationProfile::getSourceMode(true),
                fromSourceServer,
                fromSourceLogin,
                fromBaseCurrency,
                fromQuoteCurrency,
                fromMaximumPointCount,
                testerPoints
            );

        if (testerStatus == CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR) {
            return testerStatus;
        }

        if (!this.mergePairRankPointsPreferLive(
            livePoints,
            testerPoints,
            fromStartM5BarTime,
            fromEndM5BarTime,
            fromMaximumPointCount,
            fromPoints
        )) {
            ArrayResize(fromPoints, 0);

            return CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR;
        }

        if (ArraySize(fromPoints) > 0) {
            return CURRENCY_STRENGTH_PAIR_RANK_QUERY_FOUND;
        }

        return this.combineNotFoundStatuses(liveStatus, testerStatus);
    }

    /**
     * 保存観測の順位照会前に同じ年の読取接続で更新番号を取得する。
     * @param fromSameConnection 前回の接続を引き続き使う場合true。
     * @return 年跨ぎや取得失敗で比較できない場合は0。
     */
    long getObservationDataVersion(const datetime fromStartM5Time, const datetime fromTargetM5Time,
            bool &fromSameConnection) {
        fromSameConnection = false;
        int year = CurrencyStrengthDatabaseFileResolver::getYear(fromTargetM5Time);
        if (year <= 0 || fromTargetM5Time < fromStartM5Time
                || CurrencyStrengthDatabaseFileResolver::getYear(fromStartM5Time) != year) {
            return 0;
        }

        fromSameConnection = this.database != NULL && this.database.isOpen() && this.activeYear == year;
        if (!fromSameConnection) {
            bool exists = false;
            if (!this.openForYear(year, exists) || !exists) {
                return 0;
            }
        }

        int request = DatabasePrepare(this.database.getHandle(), "PRAGMA data_version");
        if (request == INVALID_HANDLE) {
            return 0;
        }

        long version = 0;
        if (!DatabaseRead(request) || !DatabaseColumnLong(request, 0, version)) {
            version = 0;
        }

        DatabaseFinalize(request);

        return version;
    }

    /**
     * データベース関連リソースを解放する。
     */
    void close() {
        this.releaseRankSource();
        if (this.database != NULL) {
            delete this.database;
            this.database = NULL;
        }

        this.activeYear = 0;
        this.activeFileName = "";
    }

    /**
     * 現在選択している年を取得する。
     *
     * @return 西暦年。未選択の場合は0。
     */
    int getActiveYear() const {
        return this.activeYear;
    }

    /**
     * 現在選択しているファイル名を取得する。
     *
     * @return ファイル名。未選択の場合は空文字列。
     */
    string getActiveFileName() const {
        return this.activeFileName;
    }

    /**
     * ペア検索で採用した年別DBを選び直す。別年の同じRun IDは使用しない。
     */
    bool selectRankSource(const int fromYear, const string fromFileName) {
        if (fromYear < 1970 || fromFileName == "") {
            return false;
        }

        bool exists = false;

        return this.openForYear(fromYear, exists, true) && exists && this.activeFileName == fromFileName;
    }

    /**
     * LIVE候補を取得した年の接続を、続くTESTERとの比較中だけ保持する。
     */
    void retainRankSource() {
        this.releaseRankSource();
        if (this.splitByYear && this.database != NULL) {
            this.retainedFileName = this.activeFileName;
        }
    }

    /**
     * 順位の取得後や比較失敗時に、選択されなかった接続を閉じる。
     */
    void releaseRankSource() {
        this.retainedFileName = "";
        if (this.retainedDatabase != NULL) {
            delete this.retainedDatabase;
            this.retainedDatabase = NULL;
        }
    }

private:
    /** 年を付与する前のファイル名。 */
    string baseFileName;

    /** 年単位のファイル分割有無。 */
    bool splitByYear;

    /** 共有フォルダ使用有無。 */
    bool useCommonFolder;

    /** 現在選択している年。 */
    int activeYear;

    /** 現在選択しているファイル名。 */
    string activeFileName;

    /** 現在選択している読み取り専用データベース。 */
    SqliteDatabase *database;

    /** LIVE候補の順位照会まで同じ接続を使う年別ファイル名。 */
    string retainedFileName;

    /** 比較中に別の年へ切り替えた場合だけ退避する接続。 */
    SqliteDatabase *retainedDatabase;

    /** ロガー。 */
    Logger logger;

    /**
     * LIVEとTESTERの未取得状態を1つの検索結果へまとめる。
     *
     * @param fromLiveStatus LIVE検索結果。
     * @param fromTesterStatus TESTER検索結果。
     * @return 統合後の未取得状態。
     */
    ENUM_CURRENCY_STRENGTH_PAIR_RANK_QUERY_STATUS combineNotFoundStatuses(
        const ENUM_CURRENCY_STRENGTH_PAIR_RANK_QUERY_STATUS fromLiveStatus,
        const ENUM_CURRENCY_STRENGTH_PAIR_RANK_QUERY_STATUS fromTesterStatus
    ) {
        if (fromLiveStatus
                == CURRENCY_STRENGTH_PAIR_RANK_QUERY_DATABASE_NOT_FOUND
                && fromTesterStatus
                    == CURRENCY_STRENGTH_PAIR_RANK_QUERY_DATABASE_NOT_FOUND) {
            return CURRENCY_STRENGTH_PAIR_RANK_QUERY_DATABASE_NOT_FOUND;
        }

        return CURRENCY_STRENGTH_PAIR_RANK_QUERY_RECORD_NOT_FOUND;
    }

    /**
     * LIVEとTESTERの全通貨時系列順位をM5バー時刻単位で統合する。
     *
     * 同一時刻ではLIVEのスナップショット全体を採用する。
     * 片側のみの場合は上限確認後に配列を引き渡し、統合先の確保と全件コピーを省く。
     * 引き渡した側の入力配列は空になるため、呼び出し元では統合後に再利用しない。
     * 両側に履歴がある場合は、合計件数と取得上限の小さい方まで統合先配列を確保する。
     *
     * @param fromLivePoints LIVE順位配列。
     * @param fromTesterPoints TESTER順位配列。
     * @param fromStartM5BarTime 検索開始となるM5バー時刻。
     * @param fromEndM5BarTime 検索終了となるM5バー時刻。
     * @param fromMaximumPointCount 取得を許可する最大件数。
     * @param fromDestination 統合結果の格納先。
     * @return 統合に成功した場合true。
     */
    bool mergeAllRankPointsPreferLive(
        CurrencyStrengthAllRankPoint &fromLivePoints[],
        CurrencyStrengthAllRankPoint &fromTesterPoints[],
        const datetime fromStartM5BarTime,
        const datetime fromEndM5BarTime,
        const int fromMaximumPointCount,
        CurrencyStrengthAllRankPoint &fromDestination[]
    ) {
        ArrayResize(fromDestination, 0);
        int liveCount = ArraySize(fromLivePoints);
        int testerCount = ArraySize(fromTesterPoints);
        int maximumMergedCount = liveCount + testerCount;

        if (maximumMergedCount == 0) {
            return true;
        }

        if (liveCount == 0 || testerCount == 0) {
            if (maximumMergedCount > fromMaximumPointCount) {
                this.logPointLimitExceeded(
                    fromStartM5BarTime,
                    fromEndM5BarTime,
                    fromMaximumPointCount
                );

                return false;
            }

            ResetLastError();
            bool isSwapped = false;

            if (liveCount > 0) {
                isSwapped = ArraySwap(fromDestination, fromLivePoints);
            } else {
                isSwapped = ArraySwap(fromDestination, fromTesterPoints);
            }

            if (!isSwapped) {
                this.logger.error(
                    __FUNCTION__,
                    StringFormat("ArraySwap failed. error=%d", GetLastError())
                );

                return false;
            }

            return true;
        }

        if (maximumMergedCount > fromMaximumPointCount) {
            maximumMergedCount = fromMaximumPointCount;
        }

        if (ArrayResize(fromDestination, maximumMergedCount)
                != maximumMergedCount) {
            this.logger.error(
                __FUNCTION__,
                StringFormat(
                    "ArrayResize failed. requested=%d",
                    maximumMergedCount
                )
            );

            return false;
        }

        int liveIndex = 0;
        int testerIndex = 0;
        int mergedCount = 0;

        while (liveIndex < liveCount || testerIndex < testerCount) {
            if (mergedCount >= fromMaximumPointCount) {
                this.logPointLimitExceeded(
                    fromStartM5BarTime,
                    fromEndM5BarTime,
                    fromMaximumPointCount
                );

                return false;
            }

            if (liveIndex >= liveCount) {
                fromDestination[mergedCount] = fromTesterPoints[testerIndex];
                testerIndex++;
            } else if (testerIndex >= testerCount) {
                fromDestination[mergedCount] = fromLivePoints[liveIndex];
                liveIndex++;
            } else if (fromLivePoints[liveIndex].m5BarTime
                    <= fromTesterPoints[testerIndex].m5BarTime) {
                fromDestination[mergedCount] = fromLivePoints[liveIndex];

                if (fromLivePoints[liveIndex].m5BarTime
                        == fromTesterPoints[testerIndex].m5BarTime) {
                    testerIndex++;
                }

                liveIndex++;
            } else {
                fromDestination[mergedCount] = fromTesterPoints[testerIndex];
                testerIndex++;
            }

            mergedCount++;
        }

        if (ArrayResize(fromDestination, mergedCount) != mergedCount) {
            this.logger.error(
                __FUNCTION__,
                StringFormat("ArrayResize failed. requested=%d", mergedCount)
            );

            return false;
        }

        return true;
    }

    /**
     * LIVEとTESTERの時系列順位をM5バー時刻単位で統合する。
     * 片側のみの場合は上限確認後に配列を引き渡し、統合先の確保と全件コピーを省く。
     * 両側の件数と全M5バー時刻が一致する場合も、LIVE配列をそのまま引き渡す。
     * 引き渡した側の入力配列は空になるため、呼び出し元では統合後に再利用しない。
     * それ以外で両側に履歴がある場合は、合計件数と取得上限の小さい方まで統合先配列を確保する。
     *
     * @param fromLivePoints LIVE順位配列。
     * @param fromTesterPoints TESTER順位配列。
     * @param fromStartM5BarTime 検索開始となるM5バー時刻。
     * @param fromEndM5BarTime 検索終了となるM5バー時刻。
     * @param fromMaximumPointCount 取得を許可する最大件数。
     * @param fromDestination 統合結果の格納先。
     * @return 統合に成功した場合true。
     */
    bool mergePairRankPointsPreferLive(
        CurrencyStrengthPairRankPoint &fromLivePoints[],
        CurrencyStrengthPairRankPoint &fromTesterPoints[],
        const datetime fromStartM5BarTime,
        const datetime fromEndM5BarTime,
        const int fromMaximumPointCount,
        CurrencyStrengthPairRankPoint &fromDestination[]
    ) {
        ArrayResize(fromDestination, 0);
        int liveCount = ArraySize(fromLivePoints);
        int testerCount = ArraySize(fromTesterPoints);
        int maximumMergedCount = liveCount + testerCount;

        if (maximumMergedCount == 0) {
            return true;
        }

        bool sameBarTimes = liveCount == testerCount;
        if (sameBarTimes) {
            for (int i = 0; i < liveCount; i++) {
                if (fromLivePoints[i].m5BarTime != fromTesterPoints[i].m5BarTime) {
                    sameBarTimes = false;
                    break;
                }
            }
        }

        if (liveCount == 0 || testerCount == 0 || sameBarTimes) {
            int transferredCount = liveCount;
            if (liveCount == 0) {
                transferredCount = testerCount;
            }

            if (transferredCount > fromMaximumPointCount) {
                this.logPointLimitExceeded(
                    fromStartM5BarTime,
                    fromEndM5BarTime,
                    fromMaximumPointCount
                );

                return false;
            }

            ResetLastError();
            bool isSwapped = false;

            if (liveCount > 0) {
                isSwapped = ArraySwap(fromDestination, fromLivePoints);
            } else {
                isSwapped = ArraySwap(fromDestination, fromTesterPoints);
            }

            if (!isSwapped) {
                this.logger.error(
                    __FUNCTION__,
                    StringFormat("ArraySwap failed. error=%d", GetLastError())
                );

                return false;
            }

            return true;
        }

        if (maximumMergedCount > fromMaximumPointCount) {
            maximumMergedCount = fromMaximumPointCount;
        }

        if (ArrayResize(fromDestination, maximumMergedCount)
                != maximumMergedCount) {
            this.logger.error(
                __FUNCTION__,
                StringFormat(
                    "ArrayResize failed. requested=%d",
                    maximumMergedCount
                )
            );

            return false;
        }

        int liveIndex = 0;
        int testerIndex = 0;
        int mergedCount = 0;

        while (liveIndex < liveCount || testerIndex < testerCount) {
            if (mergedCount >= fromMaximumPointCount) {
                this.logPointLimitExceeded(
                    fromStartM5BarTime,
                    fromEndM5BarTime,
                    fromMaximumPointCount
                );

                return false;
            }

            if (liveIndex >= liveCount) {
                fromDestination[mergedCount] = fromTesterPoints[testerIndex];
                testerIndex++;
            } else if (testerIndex >= testerCount) {
                fromDestination[mergedCount] = fromLivePoints[liveIndex];
                liveIndex++;
            } else if (fromLivePoints[liveIndex].m5BarTime
                    <= fromTesterPoints[testerIndex].m5BarTime) {
                fromDestination[mergedCount] = fromLivePoints[liveIndex];

                if (fromLivePoints[liveIndex].m5BarTime
                        == fromTesterPoints[testerIndex].m5BarTime) {
                    testerIndex++;
                }

                liveIndex++;
            } else {
                fromDestination[mergedCount] = fromTesterPoints[testerIndex];
                testerIndex++;
            }

            mergedCount++;
        }

        if (ArrayResize(fromDestination, mergedCount) != mergedCount) {
            this.logger.error(
                __FUNCTION__,
                StringFormat("ArrayResize failed. requested=%d", mergedCount)
            );

            return false;
        }

        return true;
    }

    /**
     * 現在開いているDBから指定期間の全8通貨順位を時刻昇順で取得する。
     *
     * @param fromStartM5BarTime 検索開始となるM5バー時刻。
     * @param fromEndM5BarTime 検索終了となるM5バー時刻。
     * @param fromCalculationVersion 集計ルール識別子。
     * @param fromSourceMode 集計実行モード。
     * @param fromSourceServer 集計元の取引サーバー名。
     * @param fromSourceLogin 集計元の口座ログイン番号。
     * @param fromMaximumPointCount 呼び出し元が受け入れる最大件数。
     * @param fromPoints 取得結果の格納先。
     * @return 検索処理に成功した場合true。
     */
    bool findAllRankPointsInActiveDatabase(
        const datetime fromStartM5BarTime,
        const datetime fromEndM5BarTime,
        const string fromCalculationVersion,
        const string fromSourceMode,
        const string fromSourceServer,
        const long fromSourceLogin,
        const int fromMaximumPointCount,
        CurrencyStrengthAllRankPoint &fromPoints[]
    ) {
        ArrayResize(fromPoints, 0);

        if (this.database == NULL || !this.database.isOpen()) {
            return false;
        }

        CurrencyStrengthResultDao resultDao(this.database.getHandle());

        return resultDao.findAllRankPointsInRange(
            fromStartM5BarTime,
            fromEndM5BarTime,
            fromCalculationVersion,
            fromSourceMode,
            fromSourceServer,
            fromSourceLogin,
            fromMaximumPointCount,
            fromPoints
        );
    }

    /**
     * 現在開いているDBから指定期間の順位を時刻昇順で取得する。
     *
     * @param fromStartM5BarTime 検索開始となるM5バー時刻。
     * @param fromEndM5BarTime 検索終了となるM5バー時刻。
     * @param fromCalculationVersion 集計ルール識別子。
     * @param fromSourceMode 集計実行モード。
     * @param fromSourceServer 集計元の取引サーバー名。
     * @param fromSourceLogin 集計元の口座ログイン番号。
     * @param fromBaseCurrency 基軸通貨。
     * @param fromQuoteCurrency 決済通貨。
     * @param fromMaximumPointCount 呼び出し元が受け入れる最大件数。
     * @param fromPoints 取得結果の格納先。
     * @return 検索処理に成功した場合true。
     */
    bool findPairRankPointsInActiveDatabase(
        const datetime fromStartM5BarTime,
        const datetime fromEndM5BarTime,
        const string fromCalculationVersion,
        const string fromSourceMode,
        const string fromSourceServer,
        const long fromSourceLogin,
        const string fromBaseCurrency,
        const string fromQuoteCurrency,
        const int fromMaximumPointCount,
        CurrencyStrengthPairRankPoint &fromPoints[]
    ) {
        ArrayResize(fromPoints, 0);

        if (this.database == NULL || !this.database.isOpen()) {
            return false;
        }

        CurrencyStrengthResultDao resultDao(this.database.getHandle());

        return resultDao.findPairRankPointsInRange(
            fromStartM5BarTime,
            fromEndM5BarTime,
            fromCalculationVersion,
            fromSourceMode,
            fromSourceServer,
            fromSourceLogin,
            fromBaseCurrency,
            fromQuoteCurrency,
            fromMaximumPointCount,
            fromPoints
        );
    }

    /**
     * 年別DBから取得した全通貨順位配列を結果配列の末尾へ追加する。
     *
     * @param fromDestination 追加先配列。
     * @param fromSource 追加元配列。
     * @return 追加に成功した場合true。
     */
    bool appendAllRankPoints(
        CurrencyStrengthAllRankPoint &fromDestination[],
        CurrencyStrengthAllRankPoint &fromSource[]
    ) {
        int destinationCount = ArraySize(fromDestination);
        int sourceCount = ArraySize(fromSource);

        if (sourceCount == 0) {
            return true;
        }

        int totalCount = destinationCount + sourceCount;

        if (ArrayResize(fromDestination, totalCount) != totalCount) {
            this.logger.error(
                __FUNCTION__,
                StringFormat("ArrayResize failed. requested=%d", totalCount)
            );

            return false;
        }

        for (int i = 0; i < sourceCount; i++) {
            fromDestination[destinationCount + i] = fromSource[i];
        }

        return true;
    }

    /**
     * 年別DBから取得した順位配列を結果配列の末尾へ追加する。
     *
     * @param fromDestination 追加先配列。
     * @param fromSource 追加元配列。
     * @return 追加に成功した場合true。
     */
    bool appendPoints(
        CurrencyStrengthPairRankPoint &fromDestination[],
        CurrencyStrengthPairRankPoint &fromSource[]
    ) {
        int destinationCount = ArraySize(fromDestination);
        int sourceCount = ArraySize(fromSource);

        if (sourceCount == 0) {
            return true;
        }

        int totalCount = destinationCount + sourceCount;

        if (ArrayResize(fromDestination, totalCount) != totalCount) {
            this.logger.error(
                __FUNCTION__,
                StringFormat("ArrayResize failed. requested=%d", totalCount)
            );

            return false;
        }

        for (int i = 0; i < sourceCount; i++) {
            fromDestination[destinationCount + i] = fromSource[i];
        }

        return true;
    }

    /**
     * 時系列順位の取得上限超過をログへ出力する。
     *
     * @param fromStartM5BarTime 検索開始となるM5バー時刻。
     * @param fromEndM5BarTime 検索終了となるM5バー時刻。
     * @param fromMaximumPointCount 取得を許可する最大件数。
     */
    void logPointLimitExceeded(
        const datetime fromStartM5BarTime,
        const datetime fromEndM5BarTime,
        const int fromMaximumPointCount
    ) {
        this.logger.error(
            __FUNCTION__,
            StringFormat(
                "currency strength rank point limit exceeded. "
                    + "start=%s end=%s maximum=%d",
                TimeToString(
                    fromStartM5BarTime,
                    TIME_DATE | TIME_MINUTES
                ),
                TimeToString(
                    fromEndM5BarTime,
                    TIME_DATE | TIME_MINUTES
                ),
                fromMaximumPointCount
            )
        );
    }

    /**
     * 現在開いているDBから指定時刻以前の最新順位を取得する。
     *
     * @param fromTargetM5BarTime 検索上限となるM5バー時刻。
     * @param fromCalculationVersion 集計ルール識別子。
     * @param fromSourceMode 集計実行モード。
     * @param fromSourceServer 集計元の取引サーバー名。
     * @param fromSourceLogin 集計元の口座ログイン番号。
     * @param fromBaseCurrency 基軸通貨。
     * @param fromQuoteCurrency 決済通貨。
     * @param fromInfo 取得結果の格納先。
     * @return 通貨ペア順位検索の結果状態。
     */
    ENUM_CURRENCY_STRENGTH_PAIR_RANK_QUERY_STATUS findLatestPairRanksInActiveDatabase(
        const datetime fromTargetM5BarTime,
        const string fromCalculationVersion,
        const string fromSourceMode,
        const string fromSourceServer,
        const long fromSourceLogin,
        const string fromBaseCurrency,
        const string fromQuoteCurrency,
        CurrencyStrengthPairRankInfo &fromInfo
    ) {
        if (this.database == NULL || !this.database.isOpen()) {
            return CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR;
        }

        CurrencyStrengthResultDao resultDao(this.database.getHandle());
        bool isFound = false;

        ulong started = DrawWorkload::startStrengthPart();
        bool success = resultDao.findLatestPairRanksAtOrBefore(
            fromTargetM5BarTime,
            fromCalculationVersion,
            fromSourceMode,
            fromSourceServer,
            fromSourceLogin,
            fromBaseCurrency,
            fromQuoteCurrency,
            fromInfo,
            isFound
        );
        if (fromSourceMode == "LIVE") {
            DrawWorkload::recordStrengthPart(workloadStrengthLive, started);
        } else if (fromSourceMode == "TESTER") {
            DrawWorkload::recordStrengthPart(workloadStrengthTester, started);
        }

        if (!success) {
            return CURRENCY_STRENGTH_PAIR_RANK_QUERY_ERROR;
        }

        if (!isFound) {
            return CURRENCY_STRENGTH_PAIR_RANK_QUERY_RECORD_NOT_FOUND;
        }

        return CURRENCY_STRENGTH_PAIR_RANK_QUERY_FOUND;
    }

    /**
     * 指定M5バー時刻に対応する参照元DBを読み取り専用で開く。
     *
     * 対象ファイルが存在しない場合はエラーにせず、
     * fromDatabaseExistsへfalseを設定する。
     *
     * @param fromM5BarTime 検索上限となるM5バー時刻。
     * @param fromDatabaseExists 対象DBが存在する場合true。
     * @param fromCurrentRanks 現在順位の検索で接続時間を計測する場合true。
     * @return ファイル解決とオープン判定に成功した場合true。
     */
    bool openFor(
        const datetime fromM5BarTime,
        bool &fromDatabaseExists,
        const bool fromCurrentRanks = false
    ) {
        fromDatabaseExists = false;
        int resolvedYear = CurrencyStrengthDatabaseFileResolver::getYear(
            fromM5BarTime
        );

        if (resolvedYear <= 0) {
            this.logger.error(
                __FUNCTION__,
                StringFormat(
                    "database file resolution failed. base=%s m5=%s",
                    this.baseFileName,
                    TimeToString(fromM5BarTime, TIME_DATE | TIME_MINUTES)
                )
            );

            return false;
        }

        return this.openForYear(resolvedYear, fromDatabaseExists, fromCurrentRanks);
    }

    /**
     * 指定年に対応する参照元DBを読み取り専用で開く。
     *
     * 対象ファイルが存在しない場合はエラーにせず、
     * fromDatabaseExistsへfalseを設定する。
     *
     * @param fromYear 参照対象年。
     * @param fromDatabaseExists 対象DBが存在する場合true。
     * @param fromCurrentRanks 順位差などの履歴取得と重複させず、現在順位の接続だけを計測する。
     * @return ファイル解決とオープン判定に成功した場合true。
     */
    bool openForYear(
        const int fromYear,
        bool &fromDatabaseExists,
        const bool fromCurrentRanks = false
    ) {
        fromDatabaseExists = false;
        string resolvedFileName = this.baseFileName;

        if (this.splitByYear
                && !CurrencyStrengthDatabaseFileResolver::resolveFileNameForYear(
            this.baseFileName,
            fromYear,
            resolvedFileName
        )) {
            this.logger.error(
                __FUNCTION__,
                StringFormat(
                    "database file resolution failed. base=%s year=%d",
                    this.baseFileName,
                    fromYear
                )
            );

            return false;
        }

        if (resolvedFileName == "" || fromYear < 1970) {
            return false;
        }

        if (this.database != NULL
                && this.database.isOpen()
                && this.activeFileName == resolvedFileName) {
            this.activeYear = fromYear;
            fromDatabaseExists = true;

            return true;
        }

        int fileFlags = 0;

        if (this.useCommonFolder) {
            fileFlags = FILE_COMMON;
        }

        if (!FileIsExist(resolvedFileName, fileFlags)) {
            return true;
        }

        SqliteDatabase *nextDatabase = this.acquireDatabase(resolvedFileName, fromCurrentRanks);
        if (nextDatabase == NULL) {
            return false;
        }

        SqliteDatabase *previousDatabase = this.database;
        if (previousDatabase != NULL && this.activeFileName == this.retainedFileName) {
            this.retainedDatabase = previousDatabase;
            previousDatabase = NULL;
        }

        this.database = nextDatabase;
        this.activeYear = fromYear;
        this.activeFileName = resolvedFileName;
        fromDatabaseExists = true;

        if (previousDatabase != NULL) {
            delete previousDatabase;
            previousDatabase = NULL;
        }

        this.logger.info(
            __FUNCTION__,
            StringFormat(
                "currency strength rank database selected. year=%d fileName=%s",
                this.activeYear,
                this.activeFileName
            )
        );

        return true;
    }

    /**
     * 同一照会中の退避接続を戻す。新規に開く場合だけ接続時間を計測する。
     */
    SqliteDatabase *acquireDatabase(const string fromFileName, const bool fromCurrentRanks) {
        if (this.retainedDatabase != NULL && this.retainedFileName == fromFileName
                && this.retainedDatabase.isOpen()) {
            SqliteDatabase *retained = this.retainedDatabase;
            this.retainedDatabase = NULL;

            return retained;
        }

        ulong started = 0;
        if (fromCurrentRanks) {
            started = DrawWorkload::startStrengthPart();
        }

        SqliteDatabase *nextDatabase = new SqliteDatabase(
            fromFileName,
            this.useCommonFolder
        );
        bool opened = nextDatabase != NULL && nextDatabase.openReadOnly();
        if (fromCurrentRanks) {
            DrawWorkload::recordStrengthPart(workloadStrengthOpen, started);
        }

        if (!opened) {
            if (nextDatabase != NULL) {
                delete nextDatabase;
                nextDatabase = NULL;
            }

            this.logger.error(
                __FUNCTION__,
                StringFormat(
                    "read-only database open failed. fileName=%s",
                    fromFileName
                )
            );

            return NULL;
        }

        return nextDatabase;
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_YEARLY_RANK_QUERY_SERVICE_MQH

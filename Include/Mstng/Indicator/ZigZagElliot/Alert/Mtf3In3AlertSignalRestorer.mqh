//+------------------------------------------------------------------+
//|                                   Mtf3In3AlertSignalRestorer.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_MTF3_IN3_ALERT_SIGNAL_RESTORER_MQH
#define MSTNG_INDICATOR_MTF3_IN3_ALERT_SIGNAL_RESTORER_MQH

#include <Arrays\ArrayString.mqh>
#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Database\Dao\Alert\ZigZagElliotAlertDao.mqh>
#include <Mstng\Database\DatabaseYear.mqh>
#include <Mstng\Database\Entity\Alert\ZigZagElliotAlertRunEntity.mqh>
#include <Mstng\Database\Service\ZigZagElliotAlertPersistenceService.mqh>
#include <Mstng\Database\SqliteDatabase.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Signal\SignalCount.mqh>

/**
 * DB接続前と回数復元時に共通で使う照合の要否。
 */
enum ENUM_ALERT_RESTORE_ACTION {
    ALERT_RESTORE_INVALID,
    ALERT_RESTORE_CHECKED,
    ALERT_RESTORE_LOOKUP
};

/**
 * 保存済みアラート回数を復元し、照合済みの起点・方向を保持する。
 * DB接続・回数・ロガーは呼出側から借用し、取得失敗時は再試行できる状態を保つ。
 */
class Mtf3In3AlertSignalRestorer {
public:
    /**
     * 過年度の照合に使う元の保存先。照合済みの起点は年をまたいでも保持する。
     */
    void configureYear(const string fromFile, const bool fromCommon, const int fromFirst, const int fromYear) {
        this.baseFile = fromFile;
        this.common = fromCommon;
        this.firstYear = fromFirst;
        this.year = fromYear;
    }

    /**
     * コントローラーの破棄・再初期化時に照合済みの記録を消去する。
     * DB接続の再試行だけでは消去しない。
     */
    void reset() {
        this.checkedSignalKeys.Clear();
        this.year = 0;
    }

    /**
     * 起点・方向のDB照合と必要な回数復元が完了しているか返す。
     * 保存回数0の場合も照合完了として扱う。
     */
    bool isRestored(const datetime fromReferenceTime, const bool fromIsBuy) {
        return this.checkedSignalKeys.SearchLinear(this.createSignalKey(fromReferenceTime, fromIsBuy)) >= 0;
    }

    /**
     * 照合済みの起点でも復元先を先に確認し、入力不正時は判定を保留する。
     */
    ENUM_ALERT_RESTORE_ACTION getRestoreAction(SignalCount *fromSignalCount, const datetime fromReferenceTime,
            const bool fromIsBuy) {
        if (fromReferenceTime <= 0 || fromSignalCount == NULL) {
            return ALERT_RESTORE_INVALID;
        }

        if (this.isRestored(fromReferenceTime, fromIsBuy)) {
            return ALERT_RESTORE_CHECKED;
        }

        return ALERT_RESTORE_LOOKUP;
    }

    /**
     * 未照合の起点・方向をDBで確認し、正の保存回数だけを反映する。
     * 照合・復元・キー登録に失敗した場合はfalseを返し、次回の再試行を許可する。
     * @return 判定を継続できる場合true。
     */
    bool restore(const MarketContext &fromMarketContext, const ZigZagElliotAlertRunEntity &fromRun,
            ZigZagElliotAlertPersistenceService *fromPersistenceService, SignalCount *fromSignalCount,
            const datetime fromReferenceTime, const bool fromIsBuy, Logger &fromLogger) {
        ENUM_ALERT_RESTORE_ACTION action = this.getRestoreAction(fromSignalCount, fromReferenceTime, fromIsBuy);
        if (action != ALERT_RESTORE_LOOKUP) {
            return action == ALERT_RESTORE_CHECKED;
        }

        int savedCount = 0;
        if (fromPersistenceService == NULL || !fromPersistenceService.loadAlertSignalCount(
                fromRun.sourceServer, fromRun.sourceLogin,
                fromMarketContext.symbolName, fromMarketContext.timeFrame,
                fromReferenceTime, fromIsBuy, TimeCurrent(), savedCount)) {
            fromLogger.error(__FUNCTION__, "signal history lookup failed; alert judgment deferred");
            return false;
        }

        if (this.year > 0 && !this.includePrevious(fromMarketContext, fromRun,
                fromReferenceTime, fromIsBuy, savedCount)) {
            fromLogger.error(__FUNCTION__, "previous alert history lookup failed; alert judgment deferred");

            return false;
        }

        if (savedCount > 0 && !fromSignalCount.restoreCount(
                fromReferenceTime, fromIsBuy, savedCount)) {
            fromLogger.error(__FUNCTION__, "signal count restore failed; alert judgment deferred");
            return false;
        }

        return this.completeRestore(fromReferenceTime, fromIsBuy, savedCount, fromLogger, __FUNCTION__);
    }

private:
    /** DB照合と復元を完了した起点・方向。回数を繰り返し巻き戻さない。 */
    CArrayString checkedSignalKeys;

    /** 年別化前の入力名。 */
    string baseFile;

    /** 共通フォルダーを使う場合true。 */
    bool common;

    /** 分割開始年。 */
    int firstYear;

    /** 現在の保存先年。 */
    int year;

    /**
     * 起点から前年までの同一方向の累計最大値を照合する。過年度DBは読取専用。
     */
    bool includePrevious(const MarketContext &fromMarket, const ZigZagElliotAlertRunEntity &fromRun,
            const datetime fromReference, const bool fromIsBuy, int &fromCount) {
        int first = DatabaseYear::resolve(fromReference, this.firstYear);
        if (first < 0) {
            return false;
        }

        for (int yearIndex = first; yearIndex < this.year; yearIndex++) {
            string fileName = DatabaseYear::path(this.baseFile, yearIndex);
            if (yearIndex == 0) {
                yearIndex = this.firstYear - 1;
            }

            if (!DatabaseYear::exists(fileName, this.common)) {
                continue;
            }

            SqliteDatabase previous(fileName, this.common);
            if (!previous.openReadOnly()) {
                return false;
            }

            ZigZagElliotAlertDao dao(previous.getHandle());
            int saved = 0;
            if (!dao.loadAlertSignalCount(fromRun.sourceServer, fromRun.sourceLogin,
                    fromMarket.symbolName, fromMarket.timeFrame, fromReference, fromIsBuy, TimeCurrent(), saved)) {
                return false;
            }

            fromCount = MathMax(fromCount, saved);
        }

        return true;
    }

    /**
     * 0件でも照合済みに登録し、登録に成功した正の復元回数だけをログに残す。
     */
    bool completeRestore(const datetime fromReferenceTime, const bool fromIsBuy, const int fromSavedCount,
            Logger &fromLogger, const string fromMethod) {
        if (!this.checkedSignalKeys.Add(this.createSignalKey(fromReferenceTime, fromIsBuy))) {
            return false;
        }

        if (fromSavedCount > 0) {
            fromLogger.info(fromMethod, StringFormat(
                "alert signal restored. referenceTime=%s isBuy=%s count=%d",
                TimeToString(fromReferenceTime, TIME_DATE | TIME_SECONDS),
                (string)fromIsBuy, fromSavedCount));
        }

        return true;
    }

    /**
     * 補正前のシグナル基準時刻と売買方向から照合キーを作る。
     */
    static string createSignalKey(const datetime fromReferenceTime, const bool fromIsBuy) {
        return StringFormat("%I64d|%d", (long)fromReferenceTime, (int)fromIsBuy);
    }
};

#endif // MSTNG_INDICATOR_MTF3_IN3_ALERT_SIGNAL_RESTORER_MQH

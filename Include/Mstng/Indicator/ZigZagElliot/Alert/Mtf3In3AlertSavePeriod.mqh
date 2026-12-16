//+------------------------------------------------------------------+
//|                                       Mtf3In3AlertSavePeriod.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_MTF3_IN3_ALERT_SAVE_PERIOD_MQH
#define MSTNG_INDICATOR_MTF3_IN3_ALERT_SAVE_PERIOD_MQH

#include <Mstng\Util\Util.mqh>

/**
 * 通常版の保存開始日時と接続ごとの初回到達・初回保存を管理する。
 * 時刻が巻き戻った場合も保存可否は現在足の開始時刻で判定する。
 */
class Mtf3In3AlertSavePeriod {
public:
    /**
     * 初期状態では日時制限を設けない。
     */
    Mtf3In3AlertSavePeriod() {
        this.initialize(0);
    }

    /**
     * 保存開始サーバー日時を設定し、初回記録をリセットする。
     */
    void initialize(const datetime fromSaveStartTime) {
        this.saveStartTime = fromSaveStartTime;
        this.reset();
    }

    /**
     * 再接続時は設定日時を維持する。
     */
    void reset() {
        this.databaseSavePeriodReached = false;
        this.databaseFirstSnapshotSaved = false;
    }

    /**
     * 実行モードへ適用するDB保存開始日時を取得する。
     *
     * @return テスターの設定日時。LIVEは0
     */
    datetime getEffectiveDatabaseSaveStartTime() {
        if (!Util::isStrategyTester()) {
            return 0;
        }

        return this.saveStartTime;
    }

    /**
     * 取得済みの対象足がテスターのDB保存開始日時に達したか判定する。
     *
     * @param fromCurrentBarTime 分析に使用した現在足の開始サーバー時刻
     * @return LIVE、日時制限なし、または保存対象期間の場合true
     */
    bool isDatabaseSaveTimeReached(const datetime fromCurrentBarTime) {
        if (!Util::isStrategyTester()
                || this.saveStartTime == 0) {
            return true;
        }

        return fromCurrentBarTime > 0
            && fromCurrentBarTime >= this.saveStartTime;
    }

    /**
     * 対象期間内の足で呼び出し、制限付きテスターの初回到達時だけtrueを返す。
     */
    bool markPeriodReached() {
        if (this.databaseSavePeriodReached || this.getEffectiveDatabaseSaveStartTime() <= 0) {
            return false;
        }

        this.databaseSavePeriodReached = true;

        return true;
    }

    /**
     * 保存成功後に呼び出し、制限付きテスターの初回保存時だけtrueを返す。
     */
    bool markFirstSave() {
        if (this.databaseFirstSnapshotSaved || this.getEffectiveDatabaseSaveStartTime() <= 0) {
            return false;
        }

        this.databaseFirstSnapshotSaved = true;

        return true;
    }

private:
    /** 設定されたテスター保存開始サーバー日時。0は制限なし。 */
    datetime saveStartTime;

    /** 保存対象期間への到達をログへ記録済みの場合true。 */
    bool databaseSavePeriodReached;

    /** 保存開始日時以降の初回保存をログへ記録済みの場合true。 */
    bool databaseFirstSnapshotSaved;
};

#endif

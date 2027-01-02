//+------------------------------------------------------------------+
//|                                     ZigZagElliotMonitorTypes.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_MONITOR_TYPES_MQH
#define MSTNG_ZIGZAG_ELLIOT_MONITOR_TYPES_MQH

#include <Mstng\Indicator\ZigZagElliotMonitor\Evaluation\ZigZagElliotMonitorEntryDetails.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Selection\ZigZagElliotMonitorPriority.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Snapshot\ZigZagElliotMonitorDirectionSnapshot.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Snapshot\ZigZagElliotMonitorStrengthSnapshot.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Snapshot\ZigZagElliotMonitorWaveSnapshot.mqh>

/**
 * 監視対象1通貨の判定状態。
 */
enum ZigZagElliotMonitorStatus {
    ZIGZAG_MONITOR_WAITING = 0,
    ZIGZAG_MONITOR_NOT_MATCHED = 1,
    ZIGZAG_MONITOR_ENTRY = 2,
    ZIGZAG_MONITOR_ERROR = 3
};

/**
 * 不成立の内訳。表示文言を変更しても行の色と並び順を維持する。
 * 買い・売り準備は不成立の理由とは別にpreparationDirectionで保持する。
 */
enum ZigZagElliotMonitorReason {
    ZIGZAG_MONITOR_REASON_NONE = 0,
    ZIGZAG_MONITOR_REASON_STRENGTH = 1,
    ZIGZAG_MONITOR_REASON_M1 = 2,
    ZIGZAG_MONITOR_REASON_H4_EMA = 3,
    ZIGZAG_MONITOR_REASON_H1_RANGE = 4,
    ZIGZAG_MONITOR_REASON_CONFIRMED = 5
};

/**
 * 判定列の表示と並べ替えに使う共通分類。値は現在足の標準優先順。
 */
enum ZigZagElliotMonitorJudgmentGroup {
    ZIGZAG_MONITOR_GROUP_ENTRY = 0,
    ZIGZAG_MONITOR_GROUP_M1 = 1,
    ZIGZAG_MONITOR_GROUP_CONFIRMED = 2,
    ZIGZAG_MONITOR_GROUP_OTHER = 3,
    ZIGZAG_MONITOR_GROUP_WAITING = 4,
    ZIGZAG_MONITOR_GROUP_ERROR = 5
};

/**
 * 分析オブジェクトを解放した後も保持できる監視足の判定結果。
 */
struct ZigZagElliotMonitorResult {
    /** 今回の取得・判定状態。 */
    ZigZagElliotMonitorStatus status;

    /** 判定が不成立になった理由。表示文言からは判定しない。 */
    ZigZagElliotMonitorReason reasonCode;

    /** 今回の監視足で再試行を終えてよい場合true。 */
    bool completed;

    /** 成否にかかわらず今回の評価で波動分析を開始した場合true。巡回制御用。 */
    bool analysisAttempted;

    /** エントリー成立方向。 */
    bool isBuy;

    /** 表示専用の準備方向。買いは1、売りは-1、対象外は0。 */
    int preparationDirection;

    /** 補正前の監視足のシグナル基準時刻。 */
    datetime signalTime;

    /** 判定した監視足の開始時刻。 */
    datetime barTime;

    /** 通貨強弱の対象M5開始時刻。 */
    datetime targetM5BarTime;

    /** 実際の判定サーバー時刻。 */
    datetime evaluatedAtSrv;

    /** 待機・不成立・失敗の説明。 */
    string message;

    /** 一覧の判定列に表示する短い理由。 */
    string shortMessage;

    /** 直近の確認処理に要したミリ秒。未計測は-1。 */
    double durationMs;

    /** この確認で取得した現在順位と両期間の増減。描画専用の値コピー。 */
    ZigZagElliotMonitorStrengthSnapshot strength;

    /** 安定した確認で採用した上位足と監視足の波動。未分析と未採用を区別する。 */
    ZigZagElliotMonitorWaveSnapshot waves;

    /** 安定した確認で取得した補正前6時間足のBUY・SELL方向。 */
    ZigZagElliotMonitorDirectionSnapshot directions;

    /** 同じ評価で使った監視足の条件の値・停止理由・確定したシグナル回数。 */
    ZigZagElliotMonitorEntryDetails details;

    /** 全通貨確認後の表示選定用。売買判定には使用しない。 */
    ZigZagElliotMonitorPriority priority;

    /**
     * 未取得の状態へ戻す。
     */
    void reset() {
        this.status = ZIGZAG_MONITOR_WAITING;
        this.reasonCode = ZIGZAG_MONITOR_REASON_NONE;
        this.completed = false;
        this.analysisAttempted = false;
        this.isBuy = false;
        this.preparationDirection = 0;
        this.signalTime = 0;
        this.barTime = 0;
        this.targetM5BarTime = 0;
        this.evaluatedAtSrv = 0;
        this.message = "準備待ち";
        this.shortMessage = "準備待ち";
        this.durationMs = -1.0;
        this.strength.reset();
        this.waves.reset();
        this.directions.reset();
        this.details.reset();
        this.priority.reset();
    }

    /**
     * 再試行する状態を記録し、取得済みの足時刻と通貨順位は保持する。
     */
    void setPending(const string fromMessage, const string fromShortMessage,
            const ZigZagElliotMonitorStatus fromStatus = ZIGZAG_MONITOR_WAITING) {
        this.status = fromStatus;
        this.completed = false;
        this.message = fromMessage;
        this.shortMessage = fromShortMessage;
    }

    /**
     * 監視足で必要な順位の方向が一致しない場合は今回の監視足の判定を完了する。
     */
    void rejectStrength() {
        this.status = ZIGZAG_MONITOR_NOT_MATCHED;
        this.reasonCode = ZIGZAG_MONITOR_REASON_STRENGTH;
        this.completed = true;
        this.message = "通貨強弱・中短期の方向条件が未達";
        if (_Period == PERIOD_M5) {
            this.message = "通貨強弱・長中期と中短期の方向条件が未達";
        }
        this.shortMessage = "強弱未達";
    }

    /**
     * 前回の表示を残していても、今回の確定ENTRYだけを優先表示する。
     */
    bool isCurrentEntry(const datetime fromBarTime) const {
        return fromBarTime > 0 && this.completed && this.status == ZIGZAG_MONITOR_ENTRY
            && this.barTime == fromBarTime;
    }

    /**
     * 保持している判定を分類する。前回足や確認中の扱いは描画とソートの各処理で決める。
     * 売買準備は監視足の条件未達と同順位とし、H4・H1値幅・強弱の不成立はその他にまとめる。
     */
    ZigZagElliotMonitorJudgmentGroup getJudgmentGroup() const {
        if (this.status == ZIGZAG_MONITOR_ENTRY) {
            return ZIGZAG_MONITOR_GROUP_ENTRY;
        }

        if (this.status == ZIGZAG_MONITOR_NOT_MATCHED) {
            if (this.preparationDirection != 0 || this.reasonCode == ZIGZAG_MONITOR_REASON_M1) {
                return ZIGZAG_MONITOR_GROUP_M1;
            }

            if (this.reasonCode == ZIGZAG_MONITOR_REASON_CONFIRMED) {
                return ZIGZAG_MONITOR_GROUP_CONFIRMED;
            }

            return ZIGZAG_MONITOR_GROUP_OTHER;
        }

        if (this.status == ZIGZAG_MONITOR_ERROR) {
            return ZIGZAG_MONITOR_GROUP_ERROR;
        }

        return ZIGZAG_MONITOR_GROUP_WAITING;
    }
};

#endif // MSTNG_ZIGZAG_ELLIOT_MONITOR_TYPES_MQH

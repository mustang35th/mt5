//+------------------------------------------------------------------+
//|                                   M5ObservationRefreshPolicy.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_M5_OBSERVATION_REFRESH_POLICY_MQH
#define MSTNG_INDICATOR_M5_OBSERVATION_REFRESH_POLICY_MQH

#include <Mstng\Database\Query\M5ObservationReuseRange.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Read\M5ObservationReadState.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 1回の保存M5観測更新で、読込条件と表示反映前の取得結果を受け渡す。
 * 前回までの確定値はM5ObservationReadStateで管理する。
 */
struct M5ObservationRefresh {
    /** 更新開始時の端末稼働時間。 */
    ulong nowTick;

    /** クリックした表示足の開始時刻。 */
    datetime selectedBar;

    /** 表示可能な観測の上限となるサーバー時刻。 */
    datetime knownTime;

    /** 表示範囲の開始時刻。 */
    datetime startTime;

    /** 表示範囲の終了時刻（含まない）。 */
    datetime endTime;

    /** 表示範囲の移動時にH1の重複区間を照合する場合true。 */
    bool h1Display;

    /** 補正DBを照合する表示足の秒数。M1・M5は時刻を限定しない。 */
    int displaySeconds;

    /** 表示枠を上限までに制限した場合true。 */
    bool limited;

    /** 表示範囲・参照元の変更または時刻巻戻りがあった場合true。 */
    bool rangeInvalidated;

    /** チャートの現在足が変わった場合true。 */
    bool barChanged;

    /** 前回の読込試行よりサーバー時刻が戻った場合true。 */
    bool clockRewound;

    /** 差分読込の開始候補。全体取得は0。 */
    datetime incrementalStart;

    /** 画面操作またはM5更新時に再利用を検討する前回の表示区間。 */
    M5ObservationReuseRange reuseRange;

    /** 読込開始前に確認した更新番号。 */
    long dataVersion;

    /** DB再読込を省略して既存の表示配列を使う場合true。 */
    bool reused;

    /** 通常観測の読込で決定したRun。 */
    long selectedRunId;

    /** 過去分の追加も考慮した実際の読込開始時刻。 */
    datetime readStartTime;

    /** 今回読み取った観測のID上限。 */
    long maxId;
};

/**
 * 保存M5観測の更新時期と読込範囲を決める。読込状態は参照だけに限定する。
 */
class M5ObservationRefreshPolicy {
public:
    /**
     * 同じ範囲なら末尾差分を、範囲が変わった場合は重複する過去区間の再利用を検討する。
     */
    static void prepareReadRange(M5ObservationReadState &fromState, M5ObservationRefresh &fromRefresh,
            const bool fromReset, const int fromRecordCount) {
        fromRefresh.rangeInvalidated = fromReset || fromRefresh.startTime != fromState.getLoadedStart()
            || fromRefresh.endTime != fromState.getLoadedEnd();
        fromRefresh.incrementalStart = fromState.getIncrementalStart(fromRefresh.nowTick, fromRefresh.startTime,
            fromRefresh.endTime, fromRefresh.rangeInvalidated, Util::isStrategyTester(), fromRecordCount);
        fromRefresh.reuseRange.clear();
        if (fromReset || !fromRefresh.rangeInvalidated || Util::isStrategyTester()) {
            return;
        }

        datetime reusableEnd = fromState.getReusableEnd(fromRefresh.nowTick, fromRefresh.h1Display);

        if (reusableEnd > 0) {
            fromRefresh.reuseRange.prepare(fromRefresh.startTime, fromRefresh.endTime,
                fromState.getLoadedStart(), reusableEnd);
        }
    }

    /**
     * 足や範囲が変わった場合は、DB更新番号が同じでも再取得する。
     */
    static bool canReuseObservations(M5ObservationReadState &fromState, const M5ObservationRefresh &fromRefresh) {
        return fromState.canReuseObservations(fromRefresh.nowTick, fromRefresh.dataVersion,
            fromRefresh.rangeInvalidated || fromRefresh.barChanged || fromRefresh.clockRewound,
            Util::isStrategyTester(), fromRefresh.h1Display);
    }

    /**
     * 新旧のDB更新番号が取得できない場合は全範囲の再取得を指示する。
     */
    static datetime resolveReadStart(M5ObservationReadState &fromState, const M5ObservationRefresh &fromRefresh) {
        if (fromRefresh.dataVersion <= 0 || fromState.getObservationDataVersion() <= 0) {
            return 0;
        }

        return fromRefresh.incrementalStart;
    }

    /**
     * 観測を置き換えた範囲の開始時刻。保存パネルの無効化と通貨強弱の再反映で共有する。
     * 配列を再利用した場合は終了時刻を返し、観測の変更範囲を空にする。
     */
    static datetime resolveChangedStart(const M5ObservationRefresh &fromRefresh, const bool fromUpdateInPlace) {
        if (fromRefresh.reused) {
            return fromRefresh.endTime;
        }

        if (fromUpdateInPlace) {
            return fromRefresh.readStartTime;
        }

        return fromRefresh.startTime;
    }
};

#endif // MSTNG_INDICATOR_M5_OBSERVATION_REFRESH_POLICY_MQH

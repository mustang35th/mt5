//+------------------------------------------------------------------+
//|                                   M5ObservationRefreshPolicy.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_M5_OBSERVATION_REFRESH_POLICY_MQH
#define MSTNG_INDICATOR_M5_OBSERVATION_REFRESH_POLICY_MQH

#include <Mstng\Database\Query\M5ObservationReuseRange.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Read\M5ObservationReadState.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationRefreshInterval.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\AuxiliaryUpdateSchedule.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ElliotAnalysisSchedule.mqh>
#include <Mstng\Util\Util.mqh>

/** 可視範囲の確認後に表示側で実行する処理。 */
enum ENUM_M5_OBSERVATION_READ_ACTION {
    M5_OBSERVATION_READ_SKIP,
    M5_OBSERVATION_READ_REDRAW,
    M5_OBSERVATION_READ_DEFER,
    M5_OBSERVATION_READ_FETCH,
    M5_OBSERVATION_READ_RESET
};

/**
 * 1回の保存M5観測更新で、読込条件と表示反映前の取得結果を受け渡す。
 * 前回までの確定値はM5ObservationReadStateで管理する。
 */
struct M5ObservationRefresh {
    /** 更新開始時の端末稼働時間。 */
    ulong nowTick;

    /** 定期読込の周期内の担当時刻（ミリ秒）。 */
    ulong pollPhase;

    /** クリックした表示足の開始時刻。定期更新は0。 */
    datetime selectedBar;

    /** 表示可能な観測の上限となるサーバー時刻。 */
    datetime knownTime;

    /** 表示範囲の開始時刻。 */
    datetime startTime;

    /** 表示範囲の終了時刻（含まない）。 */
    datetime endTime;

    /** 表示範囲の移動時にH1の重複区間を照合する場合true。 */
    bool h1Display;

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
     * 15秒周期のどの5秒枠を使うかをChartIDで分散し、分析担当秒から2秒ずらす。
     * @return 周期の先頭から読込枠までのミリ秒数。
     */
    static ulong resolvePollPhase(const string fromTerminalPath, const long fromChartId) {
        int analysisSlot = ElliotAnalysisSchedule::resolveLiveSlot(fromTerminalPath, fromChartId);
        ulong windowMillis = (ulong)ZZE_SLOT_SECONDS * 1000;
        ulong windowCount = M5_OBSERVATION_POLL_MS / windowMillis;
        ulong windowIndex = (ulong)fromChartId % windowCount;
        ulong offset = (ulong)(analysisSlot + 2) * 1000;

        return (windowIndex * windowMillis + offset) % M5_OBSERVATION_POLL_MS;
    }

    /**
     * 今回の時刻と前回試行を比較し、可視範囲の取得に進むか決める。
     * 表示範囲の強制取得と参照元の再接続で同じ巻戻り判定を使う。
     */
    static bool prepareCheck(M5ObservationReadState &fromState, M5ObservationRefresh &fromRefresh,
            const datetime fromChartBarTime, const bool fromViewChanged) {
        fromRefresh.clockRewound = fromState.getLastKnownTime() > fromRefresh.knownTime;
        fromRefresh.barChanged = fromState.getLastChartBarTime() != fromChartBarTime;

        bool tester = Util::isStrategyTester();
        bool newBar = fromState.getLastCheckedBar() != fromChartBarTime || (tester && fromRefresh.barChanged);
        if (shouldCheckVisibleRange(fromState, fromRefresh.nowTick, fromViewChanged,
                newBar, fromRefresh.clockRewound)) {
            return true;
        }

        // 静止中もDBの巡回位相を遅らせない。
        return fromState.getLastAttemptTick() > 0 && AuxiliaryUpdateSchedule::isPhaseDue(
            fromRefresh.nowTick, fromState.getLastAttemptTick(), M5_OBSERVATION_POLL_MS, fromRefresh.pollPhase, tester);
    }

    /**
     * 静止中は3秒、テスターは1秒間隔とし、操作・新足・時刻巻戻りは即時確認する。
     */
    static bool shouldCheckVisibleRange(M5ObservationReadState &fromState, const ulong fromNowTick,
            const bool fromViewChanged,
            const bool fromBarChanged, const bool fromClockRewound) {
        ulong last = fromState.getLastCheckTick();
        if (fromViewChanged || fromBarChanged || fromClockRewound || last == 0 || fromNowTick < last) {
            return true;
        }

        if (Util::isStrategyTester()) {
            return fromNowTick - last >= M5_OBSERVATION_TESTER_CHECK_MS;
        }

        return fromNowTick - last >= M5_OBSERVATION_RANGE_CHECK_MS;
    }

    /**
     * 表示操作・更新周期・参照元から今回の処理を決める。描画や接続の変更は呼出側が行う。
     * 参照元の変更と時刻巻戻りはスクロール中でも再接続して読み直す。
     */
    static ENUM_M5_OBSERVATION_READ_ACTION resolveAction(M5ObservationReadState &fromState,
            const M5ObservationRefresh &fromRefresh, const bool fromViewChanged, const bool fromRangeChanged,
            const bool fromSourceChanged, const bool fromClockRewound) {
        if (fromSourceChanged || fromClockRewound) {
            return M5_OBSERVATION_READ_RESET;
        }

        if (!shouldRefreshObservations(fromState, fromRefresh.nowTick, fromViewChanged, fromRangeChanged,
                fromSourceChanged, fromClockRewound, fromRefresh.barChanged, fromRefresh.pollPhase)) {
            if (fromViewChanged) {
                return M5_OBSERVATION_READ_REDRAW;
            }

            return M5_OBSERVATION_READ_SKIP;
        }

        if (shouldDeferObservationRead(fromState, fromRefresh.nowTick, fromRefresh.barChanged,
                fromSourceChanged, fromClockRewound)) {
            return M5_OBSERVATION_READ_DEFER;
        }

        return M5_OBSERVATION_READ_FETCH;
    }

    /**
     * 初回・参照元変更・巻戻り・操作による範囲変更、または分散15秒周期で更新する。
     * テスターは範囲または表示足が変わった場合にも更新する。
     */
    static bool shouldRefreshObservations(M5ObservationReadState &fromState, const ulong fromNowTick,
            const bool fromViewChanged, const bool fromRangeChanged,
            const bool fromSourceChanged, const bool fromClockRewound, const bool fromBarChanged,
            const ulong fromPollPhase) {
        bool tester = Util::isStrategyTester();

        return (fromRangeChanged && (fromViewChanged || tester))
            || fromSourceChanged || fromClockRewound || fromState.getLastAttemptTick() == 0
            || AuxiliaryUpdateSchedule::isPhaseDue(fromNowTick, fromState.getLastAttemptTick(),
                M5_OBSERVATION_POLL_MS, fromPollPhase, tester)
            || (tester && fromBarChanged);
    }

    /**
     * 足・参照元・時刻が変わらない連続スクロールでは、前回読込から250ms待つ。
     */
    static bool shouldDeferObservationRead(M5ObservationReadState &fromState, const ulong fromNowTick,
            const bool fromBarChanged, const bool fromSourceChanged, const bool fromClockRewound) {
        return !fromBarChanged && !fromSourceChanged && !fromClockRewound
            && fromState.getLastAttemptTick() > 0
            && fromNowTick - fromState.getLastAttemptTick() < M5_OBSERVATION_SCROLL_RETRY_MS;
    }

    /**
     * 前回の表示範囲を上書きする前に、差分取得できる先頭の時刻を決める。
     */
    static datetime getIncrementalStart(M5ObservationReadState &fromState, const M5ObservationRefresh &fromRefresh,
            const bool fromSourceInvalidated, const bool fromViewChanged, const int fromRecordCount) {
        bool invalidated = fromSourceInvalidated || (fromViewChanged && fromRefresh.rangeInvalidated);

        return fromState.getIncrementalStart(fromRefresh.nowTick, fromRefresh.startTime, fromRefresh.endTime,
            invalidated, Util::isStrategyTester(), fromRecordCount);
    }

    /**
     * 前回の読込範囲が残っている間に、差分の開始候補と再利用する区間を決める。
     * 接続を初期化した回は表示範囲が同じでも全体を読み直す。
     */
    static void prepareReadRange(M5ObservationReadState &fromState, M5ObservationRefresh &fromRefresh,
            const ENUM_M5_OBSERVATION_READ_ACTION fromAction, const bool fromRangeChanged,
            const bool fromViewChanged, const int fromRecordCount) {
        bool reset = fromAction == M5_OBSERVATION_READ_RESET;
        fromRefresh.rangeInvalidated = fromRangeChanged || reset;
        fromRefresh.incrementalStart = getIncrementalStart(fromState, fromRefresh, reset, fromViewChanged, fromRecordCount);
        prepareReuseRange(fromState, fromRefresh, fromViewChanged, reset);
    }

    /**
     * 手動で範囲が変わった場合と未変更のDBでM5が進んだ場合に、確定済みの共通区間を候補にする。
     */
    static void prepareReuseRange(M5ObservationReadState &fromState, M5ObservationRefresh &fromRefresh,
            const bool fromViewChanged, const bool fromReset) {
        fromRefresh.reuseRange.clear();
        if (fromReset || fromRefresh.incrementalStart > 0 || Util::isStrategyTester()) {
            return;
        }

        datetime reusableEnd = 0;
        if (fromRefresh.rangeInvalidated && (fromViewChanged || fromRefresh.h1Display)) {
            reusableEnd = fromState.getReusableEnd(fromRefresh.nowTick, fromRefresh.h1Display);
        } else if (!fromViewChanged) {
            reusableEnd = fromState.getStablePrefixEnd(fromRefresh.nowTick, fromRefresh.knownTime);
        }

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

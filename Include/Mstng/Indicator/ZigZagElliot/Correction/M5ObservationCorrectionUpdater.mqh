//+------------------------------------------------------------------+
//|                               M5ObservationCorrectionUpdater.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_CORRECTION_UPDATER_MQH
#define MSTNG_M5_OBSERVATION_CORRECTION_UPDATER_MQH

#include <Mstng\Common\M5BarInterval.mqh>
#include <Mstng\Database\Query\M5ObservationCorrectionSummaryReader.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Read\M5ObservationReadSource.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Read\M5ObservationReadState.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationRefreshPolicy.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationUpdateTiming.mqh>

/**
 * 1回の更新で補正DBを照合する配列・時刻範囲と、前回結果の保持可否。
 */
struct M5ObservationCorrectionPlan {
    /** 新規取得分ではなく、統合済みの表示配列を照合する場合true。 */
    bool onDisplay;

    /** LIVE・TESTERとも上位足では指定した秒数の開始時刻だけを検索する。 */
    int displaySeconds;

    /** 未変更の表示配列を再確認し、DB側も未変更なら既存結果を保持できる場合true。 */
    bool retained;

    /** 照合対象の開始時刻。 */
    datetime startTime;

    /** 照合対象の終了時刻（含まない）。 */
    datetime endTime;
};

/**
 * 保存M5観測の取得方法に応じて補正DBの照合範囲と既存結果の再利用可否を決定する。
 */
class M5ObservationCorrectionUpdater {
public:
    /**
     * 上位足は統合後の表示配列から代表記録を選んで照合する。
     * 一覧を再利用した場合や範囲を統合した場合も、表示中の観測を対象にする。
     */
    static void applyToDisplayIfDue(const M5ObservationReadSource &fromSource, const M5ObservationRefresh &fromRefresh,
            M5ObservationReadState &fromState, M5ObservationCorrectionSummaryReader &fromSummaries,
            M5ObservationSummary &fromRecords[], M5ObservationUpdateTiming &fromTiming) {
        M5ObservationCorrectionPlan plan;
        resolveCorrectionPlan(fromRefresh, plan);
        if (!plan.onDisplay || (plan.retained && !fromState.beginCorrectionCheck(fromRefresh.nowTick))) {
            return;
        }

        applyPlan(fromSource, plan, fromSummaries, fromRecords, fromTiming);
        fromTiming.enter(observationPrepare, GetMicrosecondCount());
    }

    /**
     * M5の全件・末尾差分を取得したときに実行する。上位足と範囲差分は表示配列への統合後に照合する。
     */
    static void apply(const M5ObservationReadSource &fromSource, const M5ObservationRefresh &fromRefresh,
            M5ObservationCorrectionSummaryReader &fromSummaries, M5ObservationSummary &fromRecords[],
            M5ObservationUpdateTiming &fromTiming) {
        M5ObservationCorrectionPlan plan;
        resolveCorrectionPlan(fromRefresh, plan);
        if (!plan.onDisplay) {
            applyPlan(fromSource, plan, fromSummaries, fromRecords, fromTiming);
        }
    }

private:
    /**
     * M5の全件・増分は取得分、上位足・範囲統合・再確認は表示範囲全体を対象にする。
     * 再確認の期限は表示配列の準備ができてから消費する。
     */
    static void resolveCorrectionPlan(const M5ObservationRefresh &fromRefresh, M5ObservationCorrectionPlan &fromPlan) {
        fromPlan.retained = fromRefresh.reused;
        fromPlan.displaySeconds = fromRefresh.displaySeconds;

        // 上位足は差分の結合後に、各表示足の開始枠だけを照合する。
        fromPlan.onDisplay = fromPlan.displaySeconds > M5_BAR_SECONDS || fromRefresh.reused || fromRefresh.reuseRange.isAvailable();
        fromPlan.startTime = fromRefresh.readStartTime;
        fromPlan.endTime = fromRefresh.endTime;
        if (fromPlan.onDisplay) {
            fromPlan.startTime = fromRefresh.startTime;
        }
    }

    /**
     * 選択した配列を計測対象に含めて一度だけ照合する。
     */
    static void applyPlan(const M5ObservationReadSource &fromSource, const M5ObservationCorrectionPlan &fromPlan,
            M5ObservationCorrectionSummaryReader &fromSummaries, M5ObservationSummary &fromRecords[],
            M5ObservationUpdateTiming &fromTiming) {
        fromTiming.enter(observationDbCorrection, GetMicrosecondCount());

        fromSummaries.apply(fromRecords, fromSource.correctionFile, fromSource.fileName,
            fromSource.useCommonFolder, fromSource.mode, fromSource.symbol, fromPlan.startTime, fromPlan.endTime,
            fromPlan.retained, fromPlan.displaySeconds);
    }
};

#endif // MSTNG_M5_OBSERVATION_CORRECTION_UPDATER_MQH

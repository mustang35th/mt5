//+------------------------------------------------------------------+
//|                                         DrawWorkloadCounters.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_WORKLOAD_COUNTERS_MQH
#define MSTNG_DRAW_WORKLOAD_COUNTERS_MQH

#include <Mstng\Common\DrawWorkloadGroup.mqh>

/**
 * 前面の復元を要求した描画処理。要求は復元実行前に一つにまとまる場合がある。
 */
enum ENUM_DRAW_FRONT_REASON {
    frontWave,
    frontZigZag,
    frontRound,
    frontToday,
    frontInfo,
    frontBidAsk,
    frontTiming,
    frontAlert,
    frontStrength,
    frontObservationStatus,
    frontRetry,
    frontChart,
    frontPanel,
    frontReasonCount
};

/**
 * 定期確認、欠損復旧、線の増減、表示条件の取得失敗を区別する診断項目。
 */
enum ENUM_DRAW_CHECK_DETAIL {
    observationStatusChecks,
    statusMissing,
    statusRestored,
    axisTextChecks,
    axisAppend,
    axisLineChecks,
    axisRemainingChecks,
    axisMissing,
    axisRestored,
    zigZagDeletes,
    zigZagCreates,
    zigZagRebuilds,
    auditPanelDeferred,
    auditPanelSkipped,
    auditStatusDeferred,
    auditInfoDeferred,
    auditAxisDeferred,
    auditOtherDeferred,
    auditDeferredTimers,
    auditWaitMaxMs,
    auditResumed,
    auditResumeMaxMs,
    viewApiFirstBar,
    viewApiVisibleBars,
    viewApiScale,
    viewApiShift,
    viewApiScaleFix11,
    viewApiScalePoints,
    viewApiShiftSize,
    viewApiPriceMin,
    viewApiPriceMax,
    viewInvalidFirst,
    viewInvalidVisible,
    viewInvalidRange,
    viewRangeRetry,
    viewRangeRecovered,
    viewLabelResumed,
    statusRetryLayout,
    statusRetryPanel,
    statusPanelOnly,
    statusRetryMissing,
    statusRetryFailure,
    panelHiddenCleanup,
    findMaxUs,
    auditReducedTimers,
    auditBackgroundDeferred,
    auditFindMaxUs,
    pointCopyCalls,
    pointCopyCount,
    pointCopyUs,
    strengthGapExtendedFlat,
    strengthGapExtendedYear,
    strengthGapStoppedMissing,
    strengthGapStoppedBreak,
    alertRetryCalls,
    alertRetryUs,
    alertRetryMaxUs,
    alertRetryFailed,
    idleMissMode,
    idleMissBar,
    idleMissPrevious,
    idleMissServer,
    idleMissStrength,
    idleMissTick,
    idleMissCapture,
    idleMissExpired,
    idleMissLimit,
    idleMissHistory,
    idleMissChanged,
    horizontalPointCopies,
    strengthQuerySkip,
    nameIndexRebuilds,
    nameIndexMoves,
    correctionDetailOpens,
    correctionDetailReuses,
    correctionDetailHits,
    correctionDetailReads,
    correctionDetailErrors,
    correctionDetailUnversioned,
    waveRenderAnalysis,
    waveRenderChart,
    waveRenderRetry,
    waveRenderView,
    waveRenderRepair,
    waveRenderSkipped,
    waveRenderZigZag,
    waveRenderLabels,
    waveRetryTable,
    waveRetryPending,
    waveRetryIncomplete,
    waveIncompleteZigZag,
    waveEndpointPending,
    waveIncompleteObjects,
    waveIncompleteLabels,
    waveIncompleteHorizontal,
    labelViewUnavailable,
    labelKeyUnavailable,
    idleExtended,
    waveLabelWait,
    statusLabelUs,
    statusLabelMaxUs,
    statusFitUs,
    statusFitMaxUs,
    statusWaveUs,
    statusWaveMaxUs,
    statusRoundUs,
    statusRoundMaxUs,
    statusTodayUs,
    statusTodayMaxUs,
    statusRedrawUs,
    statusRedrawMaxUs,
    statusCompleteUs,
    statusCompleteMaxUs,
    fitViewReuse,
    fitSharedChecks,
    fitIdleChecked,
    fitIdleSkipped,
    fitIdleChanged,
    panelDirty,
    panelResized,
    panelAuditDue,
    panelRowRetained,
    panelLiveChanged,
    panelComparisonChanged,
    panelClockChanged,
    panelLiveRetained,
    todayQuoteUs,
    todayQuoteMaxUs,
    todayInfoUs,
    todayInfoMaxUs,
    todayStartUs,
    todayStartMaxUs,
    todayCheckUs,
    todayCheckMaxUs,
    todayApplyUs,
    todayApplyMaxUs,
    fitViewUs,
    fitViewMaxUs,
    fitRatesUs,
    fitRatesMaxUs,
    fitApplyUs,
    fitApplyMaxUs,
    waveTextCreates,
    waveTrendCreates,
    waveFeCreates,
    panelReplaceFront,
    panelReplaceMissing,
    slowFindCount,
    segmentHit,
    segmentMiss,
    fitFirstUs,
    fitFirstMaxUs,
    fitVisibleUs,
    fitVisibleMaxUs,
    fitHeightUs,
    fitHeightMaxUs,
    fitPriceMinUs,
    fitPriceMinMaxUs,
    fitPriceMaxUs,
    fitPriceMaxMaxUs,
    fitFixedMinUs,
    fitFixedMinMaxUs,
    fitFixedMaxUs,
    fitFixedMaxMaxUs,
    fallbackDrawUs,
    fallbackDrawMaxUs,
    regularDrawUs,
    regularDrawMaxUs,
    fallbackCalculateUs,
    fallbackCalculateMaxUs,
    fallbackFlushUs,
    fallbackFlushMaxUs,
    waveInvalidated,
    waveStructure,
    waveAuditRepair,
    waveAppend,
    waveSuffixReuse,
    fallbackQueued,
    fitPriceSkip,
    axisAuditRetained,
    idleTimeReused,
    idleTimeRejected,
    fallbackRecoveryTimer,
    fallbackRecoveryTick,
    fallbackSuperseded,
    fallbackExpired,
    segmentRelocated,
    segmentLatestHit,
    segmentLatestMiss,
    fallbackLatencyUs,
    fallbackLatencyMaxUs,
    waveHistoryDeferred,
    waveInputSame,
    waveInputChanged,
    waveInputUs,
    waveInputMaxUs,
    analysisM1Us,
    analysisM1MaxUs,
    analysisM5Us,
    analysisM5MaxUs,
    analysisM15Us,
    analysisM15MaxUs,
    analysisH1Us,
    analysisH1MaxUs,
    analysisH4Us,
    analysisH4MaxUs,
    analysisD1Us,
    analysisD1MaxUs,
    analysisW1Us,
    analysisW1MaxUs,
    analysisMN1Us,
    analysisMN1MaxUs,
    chartIntegerWaitUs,
    chartIntegerWaitMaxUs,
    chartDoubleWaitUs,
    chartDoubleWaitMaxUs,
    waveInputCold,
    waveInputBar,
    waveInputPrice,
    waveInputSize,
    waveInputPoint,
    waveInputInvalid,
    slowFind100,
    slowInteger100,
    slowDouble100,
    slowWaveDraw100,
    slowAnalysis100,
    waveInputContext,
    waveInputFrame,
    waveInputEmpty,
    waveInputCapacity,
    waveInputAllocation,
    waveInputNullPoint,
    waveInputSparseIndex,
    waveInputNoOriginal,
    entryCheckRefresh,
    entryCheckExpired,
    entryCheckForming,
    entryCheckReuse,
    pastH1Bypass,
    pastH1Miss,
    pastH1Hit,
    pastH4Bypass,
    pastH4Miss,
    pastH4Hit,
    syncWait100,
    syncWait500,
    fitModeReads,
    fitModeUs,
    fitModeMaxUs,
    fitModeReuse,
    roundAuditSkip,
    backgroundWaveSkip,
    backgroundPanelSkip,
    backgroundFitSkip,
    frontRestoreUs,
    frontRestoreMaxUs,
    frontRestoreCount,
    recoveryDrawWait,
    integerMinimizedUs,
    integerTopUs,
    integerMaximizedUs,
    integerWidthUs,
    integerHeightUs,
    integerScaleUs,
    integerFirstUs,
    integerVisibleUs,
    integerShiftUs,
    integerOtherUs,
    backgroundVisibleWave,
    unknownDisplayWave,
    waveLineHistoryCheck,
    waveLineCurrentCheck,
    waveLineDeletionCheck,
    regularDrawPeakStartMs,
    regularDrawQueued,
    regularDrawExpired,
    regularDrawWaitUs,
    regularDrawWaitMaxUs,
    regularDrawMerged,
    backgroundReuseSkip,
    // 削除通知の購読・欠落検出・部分復元。
    waveEventOnlyPass,
    waveEventFallback,
    waveEventNotice,
    waveEventOverflow,
    waveEventMissing,
    waveEventRestored,
    waveEventRestoreFailed,
    // 所有する波動オブジェクトの一括復旧。
    waveManualReset,
    waveFailureReset,
    // 表示状態と表示足範囲の同期取得回数・最長待ち時間。
    integerVisibilityCalls,
    integerVisibilityMaxUs,
    integerRangeCalls,
    integerRangeMaxUs,
    // 背面M1の同一足描画の予約と取り出し。
    backgroundRepeatQueued,
    backgroundRepeatTaken,
    drawCheckDetailCount
};

/**
 * 通常タイマーの診断区間で集計する件数と累積マイクロ秒。遅延ピークの集計とは独立させる。
 */
struct DrawWorkloadCounters {
    /** 50ms以上かかった存在確認のうち最長の対象。 */
    string slowFindObject;

    /** 価格範囲を再取得できなかった最初の画面条件。 */
    string invalidRange;

    /** 定期確認・復旧・描画の件数と処理時間。時間の単位は項目名の末尾で示す。 */
    ulong checkDetails[drawCheckDetailCount];

    /** 分析再利用の照合に必要な全時間足の合計本数の区間最大値。 */
    long idleMaxBars;

    /** 合計本数が最大の試行の時間足数。 */
    int idleFrameCount;

    /** 合計本数が最大の試行の時間足。 */
    ENUM_TIMEFRAMES idleFrames[8];

    /** 合計本数が最大の試行の時間足別の照合本数。 */
    int idleLengths[8];

    /** 価格照合に使用した保存・作業配列の論理サイズの区間最大値。 */
    long idleMaxBytes;

    /** 直近の表示条件取得エラーの対象。未発生時は参照しない。 */
    ENUM_DRAW_CHECK_DETAIL viewErrorDetail;

    /** 直近のチャートAPI失敗で取得したエラー番号。 */
    int viewError;

    /** 原因別の前面復元要求数。 */
    ulong frontRequests[frontReasonCount];

    /** 前面復元の予約を最初に発生させた描画要因別の回数。 */
    ulong frontFirst[frontReasonCount];

    /** 観測DBから復元に渡した行数。 */
    ulong sqlRows;

    /** 観測DBの読込回数。 */
    ulong reads;

    /** 観測SQLの累積処理時間。 */
    ulong sqlUs;

    /** DB更新番号の変更検知数。 */
    ulong versionChanges;

    /** 座標逆変換のAPI失敗数。 */
    ulong apiFailures;

    /** メイン以外への逆変換数。 */
    ulong otherWindows;

    /** 画面外の逆変換省略数。 */
    ulong outside;

    /** 表示範囲が同じだったチャート変更通知の処理数。 */
    ulong viewSame;

    /** 表示範囲が変化したチャート変更通知の処理数。 */
    ulong viewMoved;

    /** パネル本体の描画試行回数。 */
    ulong panelDraw;

    /** 表示データ・注意・配置の組み立て時間（マイクロ秒）。 */
    ulong panelBuildUs;

    /** 同一表示の描画省略回数。 */
    ulong panelSkip;

    /** パネルの最前面復元要求数。 */
    ulong panelFront;

    /** 重なり順が変わらず省略したパネル前面復元数。 */
    ulong panelFrontSkip;

    /** パネルの世代切替成功数。 */
    ulong panelReplace;

    /** 現行パネルの削除通知数。 */
    ulong panelDeleted;

    /** パネルの世代作成または描画完了の失敗数。 */
    ulong panelFail;

    /** 波動パネルの押下状態の書込回数。 */
    ulong buttonWrites;

    /** 同じ描画区間内での波動ラベル表示範囲の再利用回数。 */
    ulong labelViewReuse;

    /** 専用接頭辞の状態欄の新規登録で省略した存在確認数。 */
    ulong statusFindSkip;

    /** 既存の配置を維持した分析後の状態欄の復元省略数。 */
    ulong statusRestoreSkip;

    /** 時間上限で延期した存在確認の回数。 */
    ulong auditDeferred;

    /** 確認周期内のため省略した処理時間ラベル確認数。 */
    ulong timerLabelSkip;

    /** 時刻の範囲から完全に画面外と判定した波動点数。 */
    ulong waveTimeSkip;

    /** 部品別の存在確認回数。 */
    ulong calls[workloadGroupCount];

    /** 部品別の存在確認累積時間。 */
    ulong waitUs[workloadGroupCount];

    /** 描画対象ごとの存在確認1回の最大待ち時間（マイクロ秒）。 */
    ulong findPeakUs[workloadGroupCount];
};

#endif // MSTNG_DRAW_WORKLOAD_COUNTERS_MQH

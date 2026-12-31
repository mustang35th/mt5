//+------------------------------------------------------------------+
//|                                                 DrawWorkload.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_WORKLOAD_MQH
#define MSTNG_DRAW_WORKLOAD_MQH

#include <Mstng\Common\AlertSaveTiming.mqh>
#include <Mstng\Common\DrawWorkloadCounters.mqh>
#include <Mstng\Common\DrawWorkloadGroup.mqh>
#include <Mstng\Common\DrawWorkloadLogFormatter.mqh>

/**
 * 既存の定期ログにビルド識別子と描画・観測の内訳を追加する。
 */
class DrawWorkload {
public:
    /**
     * 診断の有効・無効を切り替えて前の区間を破棄する。
     */
    static void reset(const bool fromActive) {
        active = fromActive;
        AlertSaveTiming::reset(fromActive);
        ZeroMemory(totals);
    }

    /**
     * 1回の検索を総数・描画対象・確認目的の各区分に記録する。
     * 対象別と目的別は同じ検索の内訳なので総数には加算しない。
     */
    static void recordFind(const int fromOwner, const string fromName, const ulong fromElapsed,
            const ENUM_DRAW_WORKLOAD_GROUP fromPurpose = workloadGroupCount) {
        if (!active) {
            return;
        }

        recordOperation(workloadAllFind, fromElapsed);
        if (fromElapsed >= 50000) {
            totals.checkDetails[slowFindCount]++;
            if (fromElapsed > totals.checkDetails[findMaxUs]) {
                totals.slowFindObject = fromName;
            }
        }

        if (fromElapsed > totals.checkDetails[findMaxUs]) {
            totals.checkDetails[findMaxUs] = fromElapsed;
        }

        int index = DrawWorkloadGroup::findGroup(fromOwner, fromName);
        if (index >= 0) {
            recordOperation((ENUM_DRAW_WORKLOAD_GROUP)index, fromElapsed);
            if (fromElapsed > totals.findPeakUs[index]) {
                totals.findPeakUs[index] = fromElapsed;
            }
        }

        if (DrawWorkloadGroup::isFindPurpose(fromPurpose)) {
            recordOperation(fromPurpose, fromElapsed);
            if (fromPurpose == workloadAuditFind) {
                if (fromElapsed > totals.checkDetails[auditFindMaxUs]) {
                    totals.checkDetails[auditFindMaxUs] = fromElapsed;
                }

                recordOperation((ENUM_DRAW_WORKLOAD_GROUP)DrawWorkloadGroup::auditGroup(index), fromElapsed);
            }
        }
    }

    /**
     * 補正照合・ツールチップ等の同期処理を既存の区間集計に追加する。
     */
    static void recordOperation(const ENUM_DRAW_WORKLOAD_GROUP fromGroup, const ulong fromElapsed) {
        if (active) {
            totals.calls[fromGroup]++;
            totals.waitUs[fromGroup] += fromElapsed;
            // 同じ待ちを含む内訳グループは数えず、遅い呼び出しを種類ごとに数える。
            if (fromElapsed >= 100000) {
                if (fromGroup == workloadAllFind) {
                    totals.checkDetails[slowFind100]++;
                } else if (fromGroup == workloadWaveDraw) {
                    totals.checkDetails[slowWaveDraw100]++;
                } else if (fromGroup == workloadWaveAnalysis) {
                    totals.checkDetails[slowAnalysis100]++;
                }
            }
        }
    }

    /**
     * 計測を無効にした通常処理で行ごとの時刻取得を避ける。
     */
    static bool isActive() { return active; }

    /**
     * H1・H4の過去区間で保持対象外と照合不一致による再分析を区別する。
     */
    static void recordPastSegment(const ENUM_TIMEFRAMES fromFrame, const bool fromEligible, const bool fromReused) {
        if (!active || (fromFrame != PERIOD_H1 && fromFrame != PERIOD_H4)) {
            return;
        }

        if (fromFrame == PERIOD_H1) {
            if (!fromEligible) {
                recordCheck(pastH1Bypass);
            } else if (fromReused) {
                recordCheck(pastH1Hit);
            } else {
                recordCheck(pastH1Miss);
            }
        } else if (!fromEligible) {
            recordCheck(pastH4Bypass);
        } else if (fromReused) {
            recordCheck(pastH4Hit);
        } else {
            recordCheck(pastH4Miss);
        }
    }

    /**
     * 通常分析の時間足ごとの累計時間と最長時間を記録する。
     */
    static void recordAnalysisFrame(const ENUM_TIMEFRAMES fromFrame, const ulong fromStarted) {
        if (!active) {
            return;
        }

        ulong elapsed = GetMicrosecondCount() - fromStarted;
        switch (fromFrame) {
            case PERIOD_M1: recordStatus(analysisM1Us, analysisM1MaxUs, elapsed); break;
            case PERIOD_M5: recordStatus(analysisM5Us, analysisM5MaxUs, elapsed); break;
            case PERIOD_M15: recordStatus(analysisM15Us, analysisM15MaxUs, elapsed); break;
            case PERIOD_H1: recordStatus(analysisH1Us, analysisH1MaxUs, elapsed); break;
            case PERIOD_H4: recordStatus(analysisH4Us, analysisH4MaxUs, elapsed); break;
            case PERIOD_D1: recordStatus(analysisD1Us, analysisD1MaxUs, elapsed); break;
            case PERIOD_W1: recordStatus(analysisW1Us, analysisW1MaxUs, elapsed); break;
            case PERIOD_MN1: recordStatus(analysisMN1Us, analysisMN1MaxUs, elapsed); break;
        }
    }

    /**
     * 必要本数が最大の試行について同じ時点の内訳を保持する。上限超過時も対象とする。
     */
    static void recordIdleHistory(const ENUM_TIMEFRAMES &fromFrames[], const int &fromLengths[],
            const int fromCount, const long fromBars) {
        if (!active || fromBars <= totals.idleMaxBars || fromCount > ArraySize(totals.idleFrames)) {
            return;
        }

        totals.idleMaxBars = fromBars;
        totals.idleFrameCount = fromCount;
        for (int i = 0; i < fromCount; i++) {
            totals.idleFrames[i] = fromFrames[i];
            totals.idleLengths[i] = fromLengths[i];
        }
    }

    /**
     * 読込に使用した配列の要素サイズを記録する。予約領域や管理情報は含めない。
     */
    static void recordIdleBuffers(const int fromSaved, const int fromWorking) {
        if (!active) {
            return;
        }

        long bytes = (long)(fromSaved + fromWorking) * sizeof(MqlRates);
        if (bytes > totals.idleMaxBytes) {
            totals.idleMaxBytes = bytes;
        }
    }

    /**
     * 診断を有効にしている場合だけ通貨強弱の開始時刻を取得する。
     */
    static ulong startStrengthPart() {
        if (!active) {
            return 0;
        }

        return GetMicrosecondCount();
    }

    /**
     * 通貨強弱の取得・表示を処理別に集計する。
     */
    static void recordStrengthPart(const ENUM_DRAW_WORKLOAD_GROUP fromGroup, const ulong fromStarted) {
        if (active) {
            recordOperation(fromGroup, GetMicrosecondCount() - fromStarted);
        }
    }

    /**
     * 名前索引の再構築回数と既存添字の転記数を処理単位で加算する。
     */
    static void recordIndexWork(const ulong fromRebuilds, const ulong fromMoves) {
        if (active) {
            totals.checkDetails[nameIndexRebuilds] += fromRebuilds;
            totals.checkDetails[nameIndexMoves] += fromMoves;
        }
    }

    /**
     * 水平線用一覧に実際に登録できた複製点数を記録する。
     */
    static void recordHorizontalCopies(const int fromCount) {
        if (active && fromCount > 0) {
            totals.checkDetails[horizontalPointCopies] += (ulong)fromCount;
        }
    }

    /**
     * ポイント列の複製を計測する場合だけ現在時刻を取得する。
     */
    static ulong startPointCopy() {
        if (!active) {
            return 0;
        }

        return GetMicrosecondCount();
    }

    /**
     * ZigZagポイントの複製回数、登録点数と所要時間を記録する。
     */
    static void recordPointCopy(const ulong fromStarted, const int fromCount) {
        if (!active || fromStarted == 0) {
            return;
        }

        ulong ended = GetMicrosecondCount();
        if (ended >= fromStarted) {
            totals.checkDetails[pointCopyCalls]++;
            totals.checkDetails[pointCopyCount] += (ulong)fromCount;
            totals.checkDetails[pointCopyUs] += ended - fromStarted;
        }
    }

    /**
     * 実際に試行したアラート再保存だけを、初回保存と分けて計測する。
     */
    static void recordAlertRetry(const ulong fromStarted, const bool fromSaved) {
        if (!active) {
            return;
        }

        ulong ended = GetMicrosecondCount();
        if (ended < fromStarted) {
            return;
        }

        ulong elapsed = ended - fromStarted;
        totals.checkDetails[alertRetryCalls]++;
        totals.checkDetails[alertRetryUs] += elapsed;
        if (elapsed > totals.checkDetails[alertRetryMaxUs]) {
            totals.checkDetails[alertRetryMaxUs] = elapsed;
        }
        if (!fromSaved) {
            totals.checkDetails[alertRetryFailed]++;
        }
    }

    /**
     * 保存観測読込時の取得行数とSQL時間を蓄積する。
     */
    static void recordQuery(const int fromRows, const ulong fromSqlUs, const bool fromVersionChanged) {
        if (!active) {
            return;
        }

        totals.reads++;
        totals.sqlRows += (ulong)fromRows;
        totals.sqlUs += fromSqlUs;
        if (fromVersionChanged) {
            totals.versionChanges++;
        }
    }

    /**
     * 座標変換の失敗と副ウィンドウへの変換を区別する。
     */
    static void recordInverse(const bool fromSuccess, const int fromWindow) {
        if (!fromSuccess) {
            totals.apiFailures++;
        } else if (fromWindow != 0) {
            totals.otherWindows++;
        }
    }

    /**
     * 画面外を理由に逆変換を省略した件数を加算する。
     */
    static void recordOutside() {
        totals.outside++;
    }

    /**
     * 表示範囲が同じだったチャート変更通知の処理数。
     */
    static void recordViewSame() {
        increment(totals.viewSame);
    }

    /**
     * 表示範囲が変化したチャート変更通知の処理数。
     */
    static void recordViewMoved() {
        increment(totals.viewMoved);
    }

    /**
     * 表示データとレイアウトの準備時間だけを計測する。
     */
    static void recordPanelBuild(const ulong fromStart) {
        if (active) {
            totals.panelDraw++;
            totals.panelBuildUs += GetMicrosecondCount() - fromStart;
        }
    }

    /**
     * 同一表示の描画省略回数を集計する。
     */
    static void recordPanelSkip() {
        increment(totals.panelSkip);
    }

    /**
     * 前面復元の要求元を記録する。実際の再生成は別途集計する。
     */
    static void recordFront(const ENUM_DRAW_FRONT_REASON fromReason, const bool fromFirst = false) {
        increment(totals.frontRequests[fromReason]);
        if (fromFirst) {
            increment(totals.frontFirst[fromReason]);
        }
    }

    /**
     * パネルの最前面復元要求数。
     */
    static void recordPanelFront() {
        increment(totals.panelFront);
    }

    /**
     * 重なり順が変わらず省略したパネル前面復元数を記録する。
     */
    static void recordPanelFrontSkip() {
        increment(totals.panelFrontSkip);
    }

    /**
     * パネルの世代切替成功数を記録する。
     */
    static void recordPanelReplace() {
        increment(totals.panelReplace);
    }

    /**
     * 現行パネルの削除通知数。
     */
    static void recordPanelDeleted() {
        increment(totals.panelDeleted);
    }

    /**
     * パネルの世代作成または描画完了の失敗数。
     */
    static void recordPanelFail() {
        increment(totals.panelFail);
    }

    /**
     * 波動パネルの押下状態の書込回数を集計する。
     */
    static void recordButtonWrites() {
        increment(totals.buttonWrites);
    }

    /**
     * 同じ描画区間内での波動ラベル表示範囲の再利用回数を集計する。
     */
    static void recordLabelViewReuse() {
        increment(totals.labelViewReuse);
    }

    /**
     * 専用接頭辞の状態欄の新規登録で省略した存在確認数を記録する。
     */
    static void recordStatusFindSkip() {
        increment(totals.statusFindSkip);
    }

    /**
     * 既存の配置を維持した分析後の状態欄の復元省略数を記録する。
     */
    static void recordStatusRestoreSkip() {
        increment(totals.statusRestoreSkip);
    }

    /**
     * 時間上限で延期した存在確認の回数を集計する。
     */
    static void recordAuditDeferred(const ENUM_DRAW_CHECK_DETAIL fromPart, const bool fromFirst,
            const ulong fromWaitMs) {
        if (!active) {
            return;
        }

        totals.auditDeferred++;
        totals.checkDetails[fromPart]++;
        if (fromFirst) {
            totals.checkDetails[auditDeferredTimers]++;
        }

        if (fromWaitMs > totals.checkDetails[auditWaitMaxMs]) {
            totals.checkDetails[auditWaitMaxMs] = fromWaitMs;
        }
    }

    /**
     * 延期開始から担当が確認を再開できるまでの最長時間を記録する。
     */
    static void recordAuditResume(const ulong fromWaitMs) {
        if (!active) {
            return;
        }

        totals.checkDetails[auditResumed]++;
        if (fromWaitMs > totals.checkDetails[auditResumeMaxMs]) {
            totals.checkDetails[auditResumeMaxMs] = fromWaitMs;
        }
    }

    /**
     * 表示条件キーを取得できなかった項目と直近のAPIエラーを記録する。
     * 点ごとの座標変換失敗とは区別し、取得処理1回につき最初の失敗だけを数える。
     */
    static void recordViewError(const ENUM_DRAW_CHECK_DETAIL fromDetail, const int fromError) {
        if (!active) {
            return;
        }

        totals.checkDetails[fromDetail]++;
        totals.viewErrorDetail = fromDetail;
        totals.viewError = fromError;
    }

    /**
     * 価格範囲が不正なままのとき、固定スケールの照会は集計区間で一度に限る。
     */
    static void recordInvalidRange(const long fromChart, const int fromWidth, const int fromHeight,
            const long fromFirst, const long fromVisible, const long fromScale, const double fromMin,
            const double fromMax) {
        if (!active || totals.invalidRange != "") {
            return;
        }

        long fixedScale = 0;
        if (!ChartGetInteger(fromChart, CHART_SCALEFIX, 0, fixedScale)) {
            fixedScale = -1;
        }

        string reason = "equal";
        if (!MathIsValidNumber(fromMin) || !MathIsValidNumber(fromMax)) {
            reason = "nonFinite";
        } else if (fromMin > fromMax) {
            reason = "reversed";
        }

        totals.invalidRange = StringFormat(" InvalidRange(reason=%s min=%.17g max=%.17g width=%d height=%d first=%I64d visible=%I64d scale=%I64d fixed=%I64d)",
            reason, fromMin, fromMax, fromWidth, fromHeight, fromFirst, fromVisible, fromScale, fixedScale);
    }

    /**
     * 時間のかかる整数プロパティを通常の診断区間単位で集計する。
     */
    static void recordInteger(const ENUM_CHART_PROPERTY_INTEGER fromProperty, const ulong fromElapsed) {
        if (!active) {
            return;
        }

        ENUM_DRAW_CHECK_DETAIL key = integerOtherUs;
        switch (fromProperty) {
            case CHART_IS_MINIMIZED: key = integerMinimizedUs; break;
            case CHART_BRING_TO_TOP: key = integerTopUs; break;
            case CHART_IS_MAXIMIZED: key = integerMaximizedUs; break;
            case CHART_WIDTH_IN_PIXELS: key = integerWidthUs; break;
            case CHART_HEIGHT_IN_PIXELS: key = integerHeightUs; break;
            case CHART_SCALE: key = integerScaleUs; break;
            case CHART_FIRST_VISIBLE_BAR: key = integerFirstUs; break;
            case CHART_VISIBLE_BARS: key = integerVisibleUs; break;
            case CHART_SHIFT: key = integerShiftUs; break;
        }

        totals.checkDetails[key] += fromElapsed;
        if (key == integerMinimizedUs || key == integerTopUs || key == integerMaximizedUs) {
            addAndTrackPeak(integerVisibilityCalls, 1, integerVisibilityMaxUs, fromElapsed);
        } else if (key == integerFirstUs || key == integerVisibleUs) {
            addAndTrackPeak(integerRangeCalls, 1, integerRangeMaxUs, fromElapsed);
        }
    }

    /**
     * 状態更新の各処理について累積時間と1回の最大時間を記録する。
     */
    static void recordStatus(const ENUM_DRAW_CHECK_DETAIL fromTotal, const ENUM_DRAW_CHECK_DETAIL fromPeak,
            const ulong fromElapsed) {
        if (!active) {
            return;
        }

        bool newPeak = addAndTrackPeak(fromTotal, fromElapsed, fromPeak, fromElapsed);
        if (fromElapsed >= 100000) {
            if (fromTotal == chartIntegerWaitUs) {
                totals.checkDetails[slowInteger100]++;
            } else if (fromTotal == chartDoubleWaitUs) {
                totals.checkDetails[slowDouble100]++;
            }
        }

        // 同じPCのチャート間で、通常描画のピーク開始時刻を起動後ミリ秒で照合する。
        if (newPeak && fromTotal == regularDrawUs) {
            ulong now = GetTickCount64();
            ulong duration = fromElapsed / 1000;
            if (now >= duration) {
                totals.checkDetails[regularDrawPeakStartMs] = now - duration;
            }
        }
    }

    /**
     * 存在確認と表示条件の内訳を記録する。同期照会回数と待ち時間は加算しない。
     */
    static void recordCheck(const ENUM_DRAW_CHECK_DETAIL fromDetail) {
        increment(totals.checkDetails[fromDetail]);
    }

    /**
     * 確認周期内のため省略した処理時間ラベル確認数を記録する。
     */
    static void recordTimerLabelSkip() {
        increment(totals.timerLabelSkip);
    }

    /**
     * 時刻の範囲から完全に画面外と判定した波動点数を記録する。
     */
    static void recordWaveTimeSkip() {
        increment(totals.waveTimeSkip);
    }

    /**
     * 通常時もタイマー診断と同じ区間で集計してからリセットする。
     */
    static string takeLog() {
        if (!active) {
            return "";
        }

        string result = DrawWorkloadLogFormatter::format(totals);
        reset(active);

        return result;
    }

private:
    /**
     * 件数または累積時間を加算し、今回の待ち時間が最大値を更新した場合だけtrueを返す。
     */
    static bool addAndTrackPeak(const ENUM_DRAW_CHECK_DETAIL fromTotal, const ulong fromAmount,
            const ENUM_DRAW_CHECK_DETAIL fromPeak, const ulong fromElapsed) {
        totals.checkDetails[fromTotal] += fromAmount;
        if (fromElapsed <= totals.checkDetails[fromPeak]) {
            return false;
        }

        totals.checkDetails[fromPeak] = fromElapsed;

        return true;
    }

    /**
     * 有効な診断区間だけ単一の件数を加算する。
     */
    static void increment(ulong &fromCounter) {
        if (active) {
            fromCounter++;
        }
    }

    /** 計測有効時のみ集計する。 */
    static bool active;

    /** 現在の区間の内訳。 */
    static DrawWorkloadCounters totals;
};

bool DrawWorkload::active = false;
DrawWorkloadCounters DrawWorkload::totals;

#endif // MSTNG_DRAW_WORKLOAD_MQH

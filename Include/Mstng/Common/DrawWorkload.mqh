//+------------------------------------------------------------------+
//|                                                 DrawWorkload.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_WORKLOAD_MQH
#define MSTNG_DRAW_WORKLOAD_MQH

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
        markerApplyStarted = 0;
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
        }
    }

    /**
     * 計測を無効にした通常処理で行ごとの時刻取得を避ける。
     */
    static bool isActive() { return active; }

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
     * 分割再開だけのタイマーを保留描画まで含めて集計する。保存表示・再描画は全体の内数。
     */
    static void recordMarkerResume(const ulong fromElapsed, const ulong fromSaved, const ulong fromRedraw) {
        if (!active) {
            return;
        }

        totals.checkDetails[markerResumeCalls]++;
        totals.checkDetails[markerResumeUs] += fromElapsed;
        totals.checkDetails[markerResumeSavedUs] += fromSaved;
        totals.checkDetails[markerResumeRedrawUs] += fromRedraw;
        if (fromElapsed > totals.checkDetails[markerResumeMaxUs]) {
            totals.checkDetails[markerResumeMaxUs] = fromElapsed;
        }

        if (fromElapsed >= 100000) {
            totals.checkDetails[markerResumeAtLeast100]++;
        }
    }

    /**
     * 分割した座標変換の完了回数と待機込みの最長時間を記録し、最終反映の計測を開始する。
     */
    static void recordMarkerCompletion(const ulong fromElapsedMs) {
        if (!active) {
            return;
        }

        totals.checkDetails[markerProjectCompleted]++;
        if (fromElapsedMs > totals.checkDetails[markerProjectMaxMs]) {
            totals.checkDetails[markerProjectMaxMs] = fromElapsedMs;
        }

        markerApplyStarted = GetMicrosecondCount();
    }

    /**
     * 分割完了後にラベル反映と不要分の削除が成功した回だけを集計する。
     * 通常更新や画面変更での完了も含む。後続のパネル同期とチャート再描画は含めない。
     */
    static void finishMarkerApply(const bool fromSucceeded) {
        if (markerApplyStarted == 0) {
            return;
        }

        ulong started = markerApplyStarted;
        markerApplyStarted = 0;
        ulong ended = GetMicrosecondCount();
        if (!fromSucceeded || ended < started) {
            return;
        }

        ulong elapsed = ended - started;
        totals.checkDetails[markerApplyCalls]++;
        totals.checkDetails[markerApplyUs] += elapsed;
        if (elapsed > totals.checkDetails[markerApplyMaxUs]) {
            totals.checkDetails[markerApplyMaxUs] = elapsed;
        }
    }

    /**
     * マーカー読込時の取得行数とSQL時間を蓄積する。
     */
    static void recordQuery(const int fromRows, const ulong fromSqlUs, const bool fromVersionChanged,
            const bool fromSymbolHit) {
        if (!active) {
            return;
        }

        totals.reads++;
        totals.sqlRows += (ulong)fromRows;
        totals.sqlUs += fromSqlUs;
        if (fromVersionChanged) {
            totals.versionChanges++;
        }
        if (fromSymbolHit) {
            totals.symbolHits++;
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
    static void recordFront(const ENUM_DRAW_FRONT_REASON fromReason) {
        increment(totals.frontRequests[fromReason]);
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
     * 前回マーカーの座標を利用できなかった理由を記録する。
     */
    static void recordMarker(const bool fromSeries, const bool fromShape, const bool fromShift) {
        if (!active) {
            return;
        }

        if (!fromSeries) {
            totals.markerSeries++;
        } else if (!fromShape) {
            totals.markerShape++;
        } else if (!fromShift) {
            totals.markerShift++;
        }
    }

    /**
     * 新規足で前回の座標を引き継いだことを記録する。
     */
    static void recordAdvance() {
        increment(totals.markerAdvance);
    }

    /**
     * 同じ描画区間内でのマーカー表示範囲の再利用回数を集計する。
     */
    static void recordMarkerViewReuse() {
        increment(totals.markerViewReuse);
    }

    /**
     * 前回の座標配列のコピー省略回数を集計する。
     */
    static void recordMarkerCopySkip() {
        increment(totals.markerCopySkip);
    }

    /**
     * 専用接頭辞の保存マーカー新規登録で省略した存在確認数を記録する。
     */
    static void recordMarkerFindSkip() {
        increment(totals.markerFindSkip);
    }

    /**
     * 定期再取得の照合後に再利用したマーカー座標数を記録する。
     */
    static void recordMarkerProjectionSkip() {
        increment(totals.markerProjectionSkip);
    }

    /**
     * 既存の配置を維持した分析後のマーカー復元数を記録する。
     */
    static void recordMarkerRestoreSkip() {
        increment(totals.markerRestoreSkip);
    }

    /**
     * タイマー外の操作描画を同じ回の重複に数えない。
     */
    static void setMarkerTimer(const bool fromEnabled) {
        markerApplyStarted = 0;
        markerPasses = -1;
        if (fromEnabled) {
            markerPasses = 0;
        }
    }

    /**
     * 同一タイマーで実際にラベルの反映に進んだ回数と、2回目以降の回数を記録する。
     */
    static void recordMarkerPass() {
        if (active && markerPasses >= 0) {
            totals.checkDetails[markerDrawPass]++;
            if (markerPasses > 0) {
                totals.checkDetails[markerDrawRepeat]++;
            }

            markerPasses++;
        }
    }

    /**
     * 表示条件が連続して取得できなかった最大回数を記録する。
     */
    static void recordMarkerFailures(const int fromFailures) {
        if (active && fromFailures > 0 && (ulong)fromFailures > totals.checkDetails[markerViewFailMax]) {
            totals.checkDetails[markerViewFailMax] = (ulong)fromFailures;
        }
    }

    /**
     * 時間制限で次回へ繰り越すたびに、その時点で残る対象件数を加算する。
     */
    static void recordMarkerDeferred(const int fromRemaining) {
        if (active && fromRemaining > 0) {
            totals.checkDetails[markerProjectDeferred]++;
            totals.checkDetails[markerProjectRemaining] += (ulong)fromRemaining;
        }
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
     * 状態更新の各処理について累積時間と1回の最大時間を記録する。
     */
    static void recordStatus(const ENUM_DRAW_CHECK_DETAIL fromTotal, const ENUM_DRAW_CHECK_DETAIL fromPeak,
            const ulong fromElapsed) {
        if (!active) {
            return;
        }

        totals.checkDetails[fromTotal] += fromElapsed;
        if (fromElapsed > totals.checkDetails[fromPeak]) {
            totals.checkDetails[fromPeak] = fromElapsed;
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
        ZeroMemory(totals);

        return result;
    }

private:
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

    /** タイマー内で完了した座標準備の回数。タイマー外は-1。 */
    static int markerPasses;

    /** 分割した全座標の確定時刻。マーカーの最終反映を計測しないときは0。 */
    static ulong markerApplyStarted;

    /** 現在の区間の内訳。 */
    static DrawWorkloadCounters totals;
};

bool DrawWorkload::active = false;
int DrawWorkload::markerPasses = -1;
ulong DrawWorkload::markerApplyStarted = 0;
DrawWorkloadCounters DrawWorkload::totals;

#endif // MSTNG_DRAW_WORKLOAD_MQH

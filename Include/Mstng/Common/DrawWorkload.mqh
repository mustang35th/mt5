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
        ZeroMemory(totals);
    }

    /**
     * パネルの部品と従来のOtherに含まれていた補助表示の負荷を識別する。
     */
    static void recordFind(const int fromOwner, const string fromName, const ulong fromElapsed) {
        if (!active) {
            return;
        }

        int index = DrawWorkloadGroup::findGroup(fromOwner, fromName);
        if (index >= 0) {
            recordOperation((ENUM_DRAW_WORKLOAD_GROUP)index, fromElapsed);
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
     * 表示データとレイアウトの準備時間だけを計測する。
     */
    static void recordPanelBuild(const ulong fromStart) {
        if (active) {
            totals.panelDraw++;
            totals.panelBuildUs += GetMicrosecondCount() - fromStart;
        }
    }

    /**
     * パネルの最前面復元要求数。
     */
    static void recordPanelFront() {
        if (active) {
            totals.panelFront++;
        }
    }

    /**
     * 現行パネルの削除通知数。
     */
    static void recordPanelDeleted() {
        if (active) {
            totals.panelDeleted++;
        }
    }

    /**
     * パネルの世代作成または描画完了の失敗数。
     */
    static void recordPanelFail() {
        if (active) {
            totals.panelFail++;
        }
    }

    /**
     * 表示範囲が同じだったチャート変更通知の処理数。
     */
    static void recordViewSame() {
        if (active) {
            totals.viewSame++;
        }
    }

    /**
     * 表示範囲が変化したチャート変更通知の処理数。
     */
    static void recordViewMoved() {
        if (active) {
            totals.viewMoved++;
        }
    }

    /**
     * 新しい保存マーカー世代で省略した存在確認数を記録する。
     */
    static void recordMarkerFindSkip() {
        if (active) {
            totals.markerFindSkip++;
        }
    }

    /**
     * 定期再取得の照合後に再利用したマーカー座標数を記録する。
     */
    static void recordMarkerProjectionSkip() {
        if (active) {
            totals.markerProjectionSkip++;
        }
    }

    /**
     * 重なり順が変わらず省略したパネル前面復元数を記録する。
     */
    static void recordPanelFrontSkip() {
        if (active) {
            totals.panelFrontSkip++;
        }
    }

    /**
     * パネルの世代切替成功数を記録する。
     */
    static void recordPanelReplace() {
        if (active) {
            totals.panelReplace++;
        }
    }

    /**
     * 既存の配置を維持した分析後のマーカー復元数を記録する。
     */
    static void recordMarkerRestoreSkip() {
        if (active) {
            totals.markerRestoreSkip++;
        }
    }

    /**
     * 確認周期内のため省略した処理時間ラベル確認数を記録する。
     */
    static void recordTimerLabelSkip() {
        if (active) {
            totals.timerLabelSkip++;
        }
    }

    /**
     * 時刻の範囲から完全に画面外と判定した波動点数を記録する。
     */
    static void recordWaveTimeSkip() {
        if (active) {
            totals.waveTimeSkip++;
        }
    }

    /**
     * 同一表示の描画省略回数を集計する。
     */
    static void recordPanelSkip() {
        if (active) {
            totals.panelSkip++;
        }
    }

    /**
     * 波動パネルの押下状態の書込回数を集計する。
     */
    static void recordButtonWrites() {
        if (active) {
            totals.buttonWrites++;
        }
    }

    /**
     * 同じ描画区間内でのマーカー表示範囲の再利用回数を集計する。
     */
    static void recordMarkerViewReuse() {
        if (active) {
            totals.markerViewReuse++;
        }
    }

    /**
     * 前回の座標配列のコピー省略回数を集計する。
     */
    static void recordMarkerCopySkip() {
        if (active) {
            totals.markerCopySkip++;
        }
    }

    /**
     * 時間上限で延期した存在確認の回数を集計する。
     */
    static void recordAuditDeferred() {
        if (active) {
            totals.auditDeferred++;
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
        if (active) {
            totals.markerAdvance++;
        }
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
    /** 計測有効時のみ集計する。 */
    static bool active;

    /** 現在の区間の内訳。 */
    static DrawWorkloadCounters totals;
};

bool DrawWorkload::active = false;
DrawWorkloadCounters DrawWorkload::totals;

#endif // MSTNG_DRAW_WORKLOAD_MQH

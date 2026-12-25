//+------------------------------------------------------------------+
//|                                     DrawWorkloadLogFormatter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_WORKLOAD_LOG_FORMATTER_MQH
#define MSTNG_DRAW_WORKLOAD_LOG_FORMATTER_MQH

#include <Mstng\Common\DrawWorkloadGroup.mqh>

/**
 * 通常タイマーの診断区間で集計する件数と累積マイクロ秒。遅延ピークの集計とは独立させる。
 */
struct DrawWorkloadCounters {
    /** 観測DBから復元に渡した行数。 */
    ulong sqlRows;

    /** 観測DBの読込回数。 */
    ulong reads;

    /** 観測SQLの累積処理時間。 */
    ulong sqlUs;

    /** DB更新番号の変更検知数。 */
    ulong versionChanges;

    /** 表示銘柄に変更がないと確認できた回数。 */
    ulong symbolHits;

    /** 座標逆変換のAPI失敗数。 */
    ulong apiFailures;

    /** メイン以外への逆変換数。 */
    ulong otherWindows;

    /** 画面外の逆変換省略数。 */
    ulong outside;

    /** 系列または取得期間の不一致数。 */
    ulong markerSeries;

    /** 表示条件の不一致数。 */
    ulong markerShape;

    /** 横移動検証の失敗数。 */
    ulong markerShift;

    /** 新規足で座標を引き継いだ回数。 */
    ulong markerAdvance;

    /** パネル本体の描画試行回数。 */
    ulong panelDraw;

    /** 同一表示の描画省略回数。 */
    ulong panelSkip;

    /** 表示データ・注意・配置の組み立て時間（マイクロ秒）。 */
    ulong panelBuildUs;

    /** 波動パネルの押下状態の書込回数。 */
    ulong buttonWrites;

    /** 同じ描画区間内でのマーカー表示範囲の再利用回数。 */
    ulong markerViewReuse;

    /** 前回の座標配列のコピー省略回数。 */
    ulong markerCopySkip;

    /** 時間上限で延期した存在確認の回数。 */
    ulong auditDeferred;

    /** 部品別の存在確認回数。 */
    ulong calls[workloadGroupCount];

    /** 部品別の存在確認累積時間。 */
    ulong waitUs[workloadGroupCount];
};

/**
 * 診断区間の集計値を既存のTIMINGログ形式に変換する。
 */
class DrawWorkloadLogFormatter {
public:
    /**
     * 集計値を変更せずログを組み立てる。
     */
    static string format(const DrawWorkloadCounters &fromTotals) {
        string result = StringFormat(" buildTime=%I64d Work(reads=%I64u sqlRows=%I64u sqlUs=%I64u versionChanges=%I64u symbolHits=%I64u",
            (long)__DATETIME__, fromTotals.reads, fromTotals.sqlRows, fromTotals.sqlUs, fromTotals.versionChanges, fromTotals.symbolHits);
        result += StringFormat(" inverseApi=%I64u inverseWindow=%I64u outside=%I64u markerSeries=%I64u markerShape=%I64u markerShift=%I64u markerAdvance=%I64u",
            fromTotals.apiFailures, fromTotals.otherWindows, fromTotals.outside, fromTotals.markerSeries, fromTotals.markerShape,
            fromTotals.markerShift, fromTotals.markerAdvance);
        for (int i = 0; i < workloadGroupCount; i++) {
            if (fromTotals.calls[i] > 0) {
                string name = DrawWorkloadGroup::logName(i);
                result += StringFormat(" %sCalls=%I64u %sUs=%I64u", name, fromTotals.calls[i], name, fromTotals.waitUs[i]);
            }
        }

        result += StringFormat(" panelDraw=%I64u panelSkip=%I64u panelBuildUs=%I64u buttonWrites=%I64u",
            fromTotals.panelDraw, fromTotals.panelSkip, fromTotals.panelBuildUs, fromTotals.buttonWrites);
        result += StringFormat(" markerViewReuse=%I64u markerCopySkip=%I64u auditDeferred=%I64u",
            fromTotals.markerViewReuse, fromTotals.markerCopySkip, fromTotals.auditDeferred);

        return result + ")";
    }
};

#endif // MSTNG_DRAW_WORKLOAD_LOG_FORMATTER_MQH

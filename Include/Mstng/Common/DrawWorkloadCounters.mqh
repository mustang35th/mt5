//+------------------------------------------------------------------+
//|                                         DrawWorkloadCounters.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_WORKLOAD_COUNTERS_MQH
#define MSTNG_DRAW_WORKLOAD_COUNTERS_MQH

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

    /** パネルの最前面復元要求数。 */
    ulong panelFront;

    /** 現行パネルの削除通知数。 */
    ulong panelDeleted;

    /** パネルの世代作成または描画完了の失敗数。 */
    ulong panelFail;

    /** 表示範囲が同じだったチャート変更通知の処理数。 */
    ulong viewSame;

    /** 表示範囲が変化したチャート変更通知の処理数。 */
    ulong viewMoved;

    /** 部品別の存在確認回数。 */
    ulong calls[workloadGroupCount];

    /** 部品別の存在確認累積時間。 */
    ulong waitUs[workloadGroupCount];
};

#endif // MSTNG_DRAW_WORKLOAD_COUNTERS_MQH

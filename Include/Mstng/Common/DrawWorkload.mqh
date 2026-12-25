//+------------------------------------------------------------------+
//|                                                 DrawWorkload.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_WORKLOAD_MQH
#define MSTNG_DRAW_WORKLOAD_MQH

#include <Mstng\Common\DrawSyncStatistics.mqh>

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

    /** 部品別の存在確認回数。 */
    ulong calls[9];

    /** 部品別の存在確認累積時間。 */
    ulong waitUs[9];
};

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

        int index = findGroup(fromOwner, fromName);
        if (index >= 0) {
            totals.calls[index]++;
            totals.waitUs[index] += fromElapsed;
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

        string result = StringFormat(" buildTime=%I64d Work(reads=%I64u sqlRows=%I64u sqlUs=%I64u versionChanges=%I64u symbolHits=%I64u",
            (long)__DATETIME__, totals.reads, totals.sqlRows, totals.sqlUs, totals.versionChanges, totals.symbolHits);
        result += StringFormat(" inverseApi=%I64u inverseWindow=%I64u outside=%I64u markerSeries=%I64u markerShape=%I64u markerShift=%I64u markerAdvance=%I64u",
            totals.apiFailures, totals.otherWindows, totals.outside, totals.markerSeries, totals.markerShape,
            totals.markerShift, totals.markerAdvance);
        string names[9] = {"panelBack", "panelRow", "panelOther", "panelStats", "round", "timerLabel", "day", "info", "other"};
        for (int i = 0; i < ArraySize(names); i++) {
            if (totals.calls[i] > 0) {
                result += StringFormat(" %sCalls=%I64u %sUs=%I64u", names[i], totals.calls[i], names[i], totals.waitUs[i]);
            }
        }

        ZeroMemory(totals);

        return result + ")";
    }

private:
    /** 計測有効時のみ集計する。 */
    static bool active;

    /** 現在の区間の内訳。 */
    static DrawWorkloadCounters totals;

    /**
     * 既存の所有者区分を保ったまま内訳の添字を返す。
     */
    static int findGroup(const int fromOwner, const string fromName) {
        if (fromOwner == syncStatistics) {
            return 3;
        }

        if (fromOwner == syncPanel) {
            if (StringFind(fromName, "Row") >= 0) {
                return 1;
            }

            if (StringFind(fromName, "Background") >= 0) {
                return 0;
            }

            return 2;
        }

        if (fromOwner != syncOther) {
            return -1;
        }

        if (StringFind(fromName, "ZigZagElliotRound") >= 0) {
            return 4;
        }

        if (StringFind(fromName, "ProcessingTime") >= 0) {
            return 5;
        }

        if (StringFind(fromName, "InfoDayRange") >= 0) {
            return 6;
        }

        if (StringFind(fromName, "ZigZagElliotInfo") >= 0) {
            return 7;
        }

        return 8;
    }
};

bool DrawWorkload::active = false;
DrawWorkloadCounters DrawWorkload::totals;

#endif // MSTNG_DRAW_WORKLOAD_MQH

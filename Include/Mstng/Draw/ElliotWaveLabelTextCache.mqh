//+------------------------------------------------------------------+
//|                                     ElliotWaveLabelTextCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+
#ifndef MSTNG_DRAW_ELLIOT_WAVE_LABEL_TEXT_CACHE_MQH
#define MSTNG_DRAW_ELLIOT_WAVE_LABEL_TEXT_CACHE_MQH

#include <Mstng\Elliot\Wave.mqh>
#include <Mstng\Util\StringUtil.mqh>

/**
 * 波動ラベル本文の入力値と書式化結果。分析オブジェクトへの参照は保持しない。
 */
struct ElliotWaveLabelText {
    /** 配置と親区間を照合するポイント時刻。 */
    datetime barTime;

    /** 上下位置を決める高値・安値の区別。 */
    bool peak;

    /** 親区間を区切る波番号。 */
    int elliotIndex;

    /** 上位足の時間足名を表示する場合true。 */
    bool upper;

    /** 表示する時間足名。 */
    string timeFrameLabel;

    /** 価格の小数桁数。 */
    int digits;

    /** 補完点の星印を付ける場合true。 */
    bool added;

    /** Waveの方向記号。 */
    string trendLabel;

    /** 主波の表示名。 */
    string elliotLabel;

    /** 副次波名が未設定でない場合true。区切り文字の有無に使用する。 */
    bool hasSubLabel;

    /** 副次波の表示名。 */
    string subElliotLabel;

    /** 再カウント前の主波名。 */
    string orgElliotLabel;

    /** FとFEを切り替える再カウント前の番号。 */
    int orgElliotIndex;

    /** リトレースメント率。 */
    double fibonacciPercent;

    /** エクスパンション率。 */
    double fibonacciExpansionPercent;

    /** 値幅（pips）。 */
    double pipsDiff;

    /** 表示価格。 */
    double rate;

    /** 親情報と未確定記号を追加する前の本文。 */
    string text;
};

/**
 * 同じ描画順のポイントで本文の入力値を比較し、数値書式化と文字列連結を省く。
 * キャッシュ外のポイントとメモリ確保失敗時は通常の書式化に戻す。
 */
class ElliotWaveLabelTextCache {
public:
    /**
     * 初回の描画位置を設定する。
     */
    ElliotWaveLabelTextCache() {
        this.begin();
    }

    /**
     * 全時間足の描画開始時に照合位置を先頭へ戻す。
     */
    void begin() {
        this.nextIndex = 0;
    }

    /**
     * 終了時や価格履歴の再取得時に本文を破棄する。
     */
    void clear() {
        ArrayFree(this.entries);
        this.begin();
    }

    /**
     * 時間足単位の照合を始める本文位置を返す。
     */
    int position() const { return this.nextIndex; }

    /**
     * 一括で登録済みの本文を読み飛ばす。
     */
    void skip(const int fromCount) {
        this.nextIndex += fromCount;
    }

    /**
     * 本文に加え、配置・親区間に使用するポイント情報を照合する。
     */
    bool matchesPoint(const int fromIndex, ZigZagPoint *fromPoint, const bool fromUpper) {
        if (fromIndex >= ArraySize(this.entries) || fromPoint == NULL
                || this.entries[fromIndex].barTime != fromPoint.barTime
                || this.entries[fromIndex].peak != fromPoint.isPeak
                || this.entries[fromIndex].elliotIndex != fromPoint.elliotIndex) {
            return false;
        }

        string trend = "";
        if (fromPoint.parentWave != NULL) {
            trend = fromPoint.parentWave.trendLabel;
        }

        return matches(this.entries[fromIndex], fromPoint, fromUpper, trend);
    }

    /**
     * 表示に使う値がすべて同じ場合だけ、以前の本文を使用する。
     */
    string resolve(ZigZagPoint *fromPoint, const bool fromUpper) {
        int index = this.nextIndex++;
        if (index >= 512) {
            return format(fromPoint, fromUpper);
        }

        string trend = "";
        if (fromPoint.parentWave != NULL) {
            trend = fromPoint.parentWave.trendLabel;
        }

        int count = ArraySize(this.entries);
        if (index > count || (index == count && ArrayResize(this.entries, index + 1, 31) != index + 1)) {
            // 確保失敗後は未設定の要素を作らず、次回の描画で再試行する。
            return format(fromPoint, fromUpper);
        }

        this.entries[index].barTime = fromPoint.barTime;
        this.entries[index].peak = fromPoint.isPeak;
        this.entries[index].elliotIndex = fromPoint.elliotIndex;
        if (index < count && matches(this.entries[index], fromPoint, fromUpper, trend)) {
            return this.entries[index].text;
        }

        this.entries[index].upper = fromUpper;
        this.entries[index].timeFrameLabel = fromPoint.marketContext.timeFrameLabel;
        this.entries[index].digits = fromPoint.marketContext.digits;
        this.entries[index].added = fromPoint.isAddedPoint;
        this.entries[index].trendLabel = trend;
        this.entries[index].elliotLabel = fromPoint.elliotLabel;
        this.entries[index].hasSubLabel = fromPoint.subElliotLabel != NULL;
        this.entries[index].subElliotLabel = fromPoint.subElliotLabel;
        this.entries[index].orgElliotLabel = fromPoint.orgElliotLabel;
        this.entries[index].orgElliotIndex = fromPoint.orgElliotIndex;
        this.entries[index].fibonacciPercent = fromPoint.fibonacciPercent;
        this.entries[index].fibonacciExpansionPercent = fromPoint.fibonacciExpansionPercent;
        this.entries[index].pipsDiff = fromPoint.pipsDiff;
        this.entries[index].rate = fromPoint.rate;
        this.entries[index].text = format(fromPoint, fromUpper);

        return this.entries[index].text;
    }

    /**
     * チャート用に再カウント前の主波ラベルを含むポイント情報を取得する。
     *
     * @param fromPoint 表示対象ポイント
     * @param fromUpper 上位足の時間足名を付ける場合true
     * @return 主波ラベルが変わった場合だけ元ラベルを併記した表示文字列
     */
    static string format(ZigZagPoint *fromPoint, const bool fromUpper) {
        string text = "";
        if (fromUpper) {
            text = fromPoint.marketContext.timeFrameLabel + " ";
        }

        text += fromPoint.getTextSimple();

        if (!StringUtil::isEmpty(fromPoint.orgElliotLabel)
                && fromPoint.orgElliotLabel != fromPoint.elliotLabel) {
            text += "[" + fromPoint.orgElliotLabel + "]";
        }
        text += fromPoint.getTextFibonacci();
        text += fromPoint.getTextPipsDiff();
        text += fromPoint.getTextRate();

        return text;
    }

private:
    /** 描画順に保存した本文とその入力値。 */
    ElliotWaveLabelText entries[];

    /** 次のラベルの照合位置。 */
    int nextIndex;

    /**
     * ポイントの簡易表示・再カウント前の波番号・F／FE・値幅・価格の入力を照合する。
     */
    static bool matches(const ElliotWaveLabelText &fromEntry, ZigZagPoint *fromPoint,
            const bool fromUpper, const string fromTrend) {
        return fromEntry.rate == fromPoint.rate && fromEntry.pipsDiff == fromPoint.pipsDiff
            && fromEntry.digits == fromPoint.marketContext.digits
            && fromEntry.orgElliotIndex == fromPoint.orgElliotIndex
            && fromEntry.fibonacciPercent == fromPoint.fibonacciPercent
            && fromEntry.fibonacciExpansionPercent == fromPoint.fibonacciExpansionPercent
            && fromEntry.upper == fromUpper && (!fromUpper || fromEntry.timeFrameLabel == fromPoint.marketContext.timeFrameLabel)
            && fromEntry.added == fromPoint.isAddedPoint && fromEntry.trendLabel == fromTrend
            && fromEntry.elliotLabel == fromPoint.elliotLabel && fromEntry.orgElliotLabel == fromPoint.orgElliotLabel
            && fromEntry.hasSubLabel == (fromPoint.subElliotLabel != NULL)
            && fromEntry.subElliotLabel == fromPoint.subElliotLabel;
    }
};

#endif // MSTNG_DRAW_ELLIOT_WAVE_LABEL_TEXT_CACHE_MQH

//+------------------------------------------------------------------+
//|                                             BidAskDrawTiming.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_BID_ASK_DRAW_TIMING_MQH
#define MSTNG_BID_ASK_DRAW_TIMING_MQH

/**
 * 通常チャートの単独気配描画を計測する。遅延区間の最大値を更新した回だけ文字列にする。
 */
class BidAskDrawTiming {
public:
    /** 気配取得の所要マイクロ秒。 */
    ulong tickUs;

    /** 数値から文字列への変換時間。 */
    ulong textUs;

    /** ラベルの存在確認時間。 */
    ulong findUs;

    /** ラベルの新規作成時間。 */
    ulong createUs;

    /** 固定属性・色・文字の反映時間。 */
    ulong setUs;

    /** 存在確認の試行回数。 */
    int finds;

    /** 作成の試行回数。 */
    int creates;

    /** 文字列の再利用件数。 */
    int textHits;

    /** 反映済みで書き込みを省いたラベル数。 */
    int skipped;

    /**
     * 未出力の最大値を残して今回分を初期化する。
     */
    void begin() {
        this.tickUs = 0;
        this.textUs = 0;
        this.findUs = 0;
        this.createUs = 0;
        this.setUs = 0;
        this.finds = 0;
        this.creates = 0;
        this.textHits = 0;
        this.skipped = 0;
        this.started = GetMicrosecondCount();
    }

    /**
     * 入口から気配描画完了までの経過マイクロ秒を返す。
     */
    ulong total() {
        return GetMicrosecondCount() - this.started;
    }

    /**
     * BidAskの最大時間に対応する区間内訳を保存する。時間の単位はマイクロ秒。
     */
    void keepPeak() {
        this.peak = StringFormat(" BidAskDetail(tickUs=%I64u textUs=%I64u findUs=%I64u createUs=%I64u setUs=%I64u finds=%d creates=%d textHits=%d skipped=%d)",
            this.tickUs, this.textUs, this.findUs, this.createUs, this.setUs,
            this.finds, this.creates, this.textHits, this.skipped);
    }

    /**
     * 直前の集計区間の詳細を一度だけ返す。
     */
    string takeLog() {
        string detail = this.peak;
        this.reset();

        return detail;
    }

    /**
     * 未出力の内訳を破棄する。
     */
    void reset() {
        this.peak = "";
    }

private:
    /** 今回の描画開始時刻。 */
    ulong started;

    /** 現在の遅延集計内の最大値に対応する内訳。 */
    string peak;
};

#endif // MSTNG_BID_ASK_DRAW_TIMING_MQH

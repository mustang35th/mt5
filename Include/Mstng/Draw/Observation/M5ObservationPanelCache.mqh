//+------------------------------------------------------------------+
//|                                      M5ObservationPanelCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_M5_OBSERVATION_PANEL_CACHE_MQH
#define MSTNG_DRAW_M5_OBSERVATION_PANEL_CACHE_MQH

#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>
#include <Mstng\Draw\Panel\Adapter\ElliotPanelSavedAdapter.mqh>
#include <Mstng\Draw\Panel\ElliotPanelData.mqh>

/**
 * 保存観測から組み立てたパネルデータと再構築条件を一緒に保持する。
 * 無効化しても表示値は残し、表示範囲外の選択を現在値に置き換えない。
 */
class M5ObservationPanelCache {
public:
    /** 表示データ。表示先に直接渡し、全体の複製を避ける。 */
    ElliotPanelData data;

    /**
     * 組み立て前の状態で初期化する。
     */
    M5ObservationPanelCache() {
        this.detailSource = NULL;
        this.detailPending = false;
        this.savedPanelReady = false;
        this.savedPanelSymbol = "";
        this.savedPanelPeriod = PERIOD_CURRENT;
        this.savedPanelDigits = 0;
    }

    /**
     * 詳細取得元が変わった場合は次回に再構築する。
     */
    void setDetailSource(M5ObservationDetailSource *fromSource) {
        this.detailSource = fromSource;
        this.savedPanelReady = false;
        this.detailPending = false;
    }

    /**
     * 詳細を照合できず一覧の情報だけを表示しているか返す。
     */
    bool isDetailPending() {
        return this.detailPending;
    }

    /**
     * 選択した観測または表示条件が変わった場合だけ表示データを組み立てる。
     * 同じ観測の内容変更は呼出側のinvalidateで通知する。
     * @return 表示データを再構築した場合true。
     */
    bool prepare(const M5ObservationHistoryRecord &fromRecord, const string fromSymbol,
            const ENUM_TIMEFRAMES fromPeriod, const int fromDigits) {
        if (this.savedPanelReady && this.data.savedTime == fromRecord.barTime
                && this.savedPanelSymbol == fromSymbol && this.savedPanelPeriod == fromPeriod
                && this.savedPanelDigits == fromDigits) {
            return false;
        }

        this.detailPending = false;
        if (this.detailSource != NULL && fromRecord.id > 0) {
            M5ObservationHistoryRecord detail;
            if (this.detailSource.loadDetail(fromRecord, detail)) {
                ElliotPanelSavedAdapter::build(detail, fromSymbol, fromDigits, this.data);
            } else {
                // 別の時刻や更新前の詳細を残さず、次の描画で再照合する。
                this.detailPending = true;
                ElliotPanelSavedAdapter::build(fromRecord, fromSymbol, fromDigits, this.data);
            }
        } else {
            ElliotPanelSavedAdapter::build(fromRecord, fromSymbol, fromDigits, this.data);
        }

        if (fromPeriod > PERIOD_M5) {
            ElliotPanelSavedAdapter::setDisplayBar(this.data, fromPeriod);
        }

        this.savedPanelSymbol = fromSymbol;
        this.savedPanelPeriod = fromPeriod;
        this.savedPanelDigits = fromDigits;
        this.savedPanelReady = !this.detailPending;

        return true;
    }

    /**
     * 前後ボタンと案内文を反映し、直前の状態から変わった場合trueを返す。
     * 選択が範囲外でも観測本体は保持し、案内は毎回元の文から組み立てる。
     */
    bool updateNavigation(const bool fromCanPrevious, const bool fromCanNext,
            const string fromHint, const bool fromOutside) {
        string hint = fromHint;
        if (this.isDetailPending()) {
            hint = "詳細取得待ち / " + hint;
        }
        if (fromOutside) {
            hint += " / 選択時刻は表示範囲外、または読込待ち";
        }

        if (this.data.canPrevious == fromCanPrevious && this.data.canNext == fromCanNext
                && this.data.hint == hint) {
            return false;
        }

        this.data.canPrevious = fromCanPrevious;
        this.data.canNext = fromCanNext;
        this.data.hint = hint;

        return true;
    }

    /**
     * 選択時刻を含む更新区間なら再構築を予約し、現在の表示データは保持する。
     * @param fromStart 更新区間の開始。省略時は全件対象。
     * @param fromEnd 更新区間の終了。この時刻は含めない。0なら終了制限なし。
     */
    void invalidate(const datetime fromStart = 0, const datetime fromEnd = 0) {
        if (this.data.savedTime >= fromStart
                && (fromEnd <= 0 || this.data.savedTime < fromEnd)) {
            this.savedPanelReady = false;
        }
    }

private:
    /** 一覧取得と同じ接続を使う詳細取得元。完全な観測を渡す場合は未設定。 */
    M5ObservationDetailSource *detailSource;

    /** 次の描画で詳細の取得を再試行する場合true。 */
    bool detailPending;

    /** 選択観測と表示条件に対応する組み立て結果が有効な場合true。 */
    bool savedPanelReady;

    /** 組み立て時のチャート銘柄。 */
    string savedPanelSymbol;

    /** 組み立て時のチャート時間足。 */
    ENUM_TIMEFRAMES savedPanelPeriod;

    /** 組み立て時の価格桁数。 */
    int savedPanelDigits;
};

#endif // MSTNG_DRAW_M5_OBSERVATION_PANEL_CACHE_MQH

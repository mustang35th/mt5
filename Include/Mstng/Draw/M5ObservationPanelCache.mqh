//+------------------------------------------------------------------+
//|                                      M5ObservationPanelCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_M5_OBSERVATION_PANEL_CACHE_MQH
#define MSTNG_DRAW_M5_OBSERVATION_PANEL_CACHE_MQH

#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>
#include <Mstng\Draw\ElliotPanelData.mqh>
#include <Mstng\Draw\ElliotPanelSavedAdapter.mqh>

/**
 * 保存観測から組み立てたパネルデータと再構築条件を一緒に保持する。
 * 無効化しても表示値は残し、表示範囲外の選択を現在値に置き換えない。
 */
class M5ObservationPanelCache {
public:
    /** 表示データ。呼出側は前後ボタンと案内文のみ更新し、全体の複製を避ける。 */
    ElliotPanelData data;

    /**
     * 組み立て前の状態で初期化する。
     */
    M5ObservationPanelCache() {
        this.savedPanelReady = false;
        this.savedPanelSymbol = "";
        this.savedPanelPeriod = PERIOD_CURRENT;
        this.savedPanelDigits = 0;
    }

    /**
     * 選択した観測または表示条件が変わった場合だけ表示データを組み立てる。
     * 同じ観測の内容変更は呼出側のinvalidateで通知する。
     */
    void prepare(const M5ObservationHistoryRecord &fromRecord, const string fromSymbol,
            const ENUM_TIMEFRAMES fromPeriod, const int fromDigits) {
        if (this.savedPanelReady && this.data.savedTime == fromRecord.barTime
                && this.savedPanelSymbol == fromSymbol && this.savedPanelPeriod == fromPeriod
                && this.savedPanelDigits == fromDigits) {
            return;
        }

        ElliotPanelSavedAdapter::build(fromRecord, fromSymbol, fromDigits, this.data);
        if (fromPeriod == PERIOD_H1) {
            ElliotPanelSavedAdapter::keepH1(this.data);
        }

        this.savedPanelSymbol = fromSymbol;
        this.savedPanelPeriod = fromPeriod;
        this.savedPanelDigits = fromDigits;
        this.savedPanelReady = true;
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

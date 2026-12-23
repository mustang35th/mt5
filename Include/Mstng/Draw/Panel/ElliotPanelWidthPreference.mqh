//+------------------------------------------------------------------+
//|                                   ElliotPanelWidthPreference.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PANEL_WIDTH_PREFERENCE_MQH
#define MSTNG_ELLIOT_PANEL_WIDTH_PREFERENCE_MQH

/**
 * チャート単位のパネル幅を端末終了まで保持する。キーのない環境では保存しない。
 */
class ElliotPanelWidthPreference {
public:
    /**
     * 保存先を設定し、未選択の場合はコンパクト幅を返す。
     */
    bool loadCompact(const string fromKey) {
        this.key = fromKey;

        return this.key == "" || !GlobalVariableCheck(this.key) || GlobalVariableGet(this.key) == 0;
    }

    /**
     * 同じチャートで銘柄や時間足が変わっても通常幅の選択を引き継ぐ。
     */
    void save(const bool fromCompact) {
        if (this.key == "" || (!GlobalVariableCheck(this.key) && !GlobalVariableTemp(this.key))) {
            return;
        }

        double wide = 1.0;
        if (fromCompact) {
            wide = 0.0;
        }

        GlobalVariableSet(this.key, wide);
    }

private:
    /** チャートごとの一時変数名。 */
    string key;
};

#endif // MSTNG_ELLIOT_PANEL_WIDTH_PREFERENCE_MQH

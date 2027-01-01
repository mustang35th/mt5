//+------------------------------------------------------------------+
//|                                 CurrencyStrengthPanelCleanup.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_PANEL_CLEANUP_MQH
#define MSTNG_CURRENCY_STRENGTH_PANEL_CLEANUP_MQH

#include <Mstng\Draw\Chart\DrawChartRedrawBatch.mqh>

/**
 * 単独配置を確認したパネルの回収範囲。現在の採番は除外する。
 */
struct CurrencyStrengthPanelFamily {
    /** 回収対象の接頭辞。 */
    string prefix;

    /** 現在描画中の接頭辞。 */
    string active;

    /** 移行前の名称。空の場合は対象外。 */
    string legacy;
};

/**
 * 登録したパネルだけをメインウィンドウの1回の逆順走査で回収する。
 */
class CurrencyStrengthPanelCleanup {
public:
    /**
     * 描画中の名前が回収対象のどちらかに属する場合のみ登録する。
     */
    bool add(const string fromPrefix, const string fromActive, const string fromLegacy = "") {
        if (fromPrefix == "" || fromActive == ""
                || (StringFind(fromActive, fromPrefix) != 0
                && (fromLegacy == "" || StringFind(fromActive, fromLegacy) != 0))) {
            return false;
        }

        int index = ArraySize(this.families);
        if (ArrayResize(this.families, index + 1, 6) != index + 1) {
            return false;
        }

        this.families[index].prefix = fromPrefix;
        this.families[index].active = fromActive;
        this.families[index].legacy = fromLegacy;

        return true;
    }

    /**
     * 削除または列挙に失敗した場合は未完了を返し、次回の再試行を可能にする。
     */
    bool execute(const long fromChartId) {
        int total = ObjectsTotal(fromChartId, 0, -1);
        if (total < 0) {
            return false;
        }

        bool succeeded = true;
        bool changed = false;
        for (int i = total - 1; i >= 0; i--) {
            string objectName = ObjectName(fromChartId, i, 0, -1);
            if (objectName == "") {
                succeeded = false;
                continue;
            }

            if (!this.isObsolete(objectName)) {
                continue;
            }

            if (ObjectDelete(fromChartId, objectName)) {
                changed = true;
            } else {
                succeeded = false;
            }
        }

        if (changed) {
            DrawChartRedrawBatch::request(fromChartId);
        }

        return succeeded;
    }

private:
    /** このチャートで使用中の各パネルの名前。 */
    CurrencyStrengthPanelFamily families[];

    /**
     * 名前の先頭から一致した系統だけを対象とし、別の描画や現行の採番を保護する。
     */
    bool isObsolete(const string fromName) {
        int count = ArraySize(this.families);
        for (int i = 0; i < count; i++) {
            if (StringFind(fromName, this.families[i].prefix) == 0
                    || (this.families[i].legacy != "" && StringFind(fromName, this.families[i].legacy) == 0)) {
                return StringFind(fromName, this.families[i].active) != 0;
            }
        }

        return false;
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_PANEL_CLEANUP_MQH

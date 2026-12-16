//+------------------------------------------------------------------+
//|                                      ElliotWaveLabelRenderer.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_WAVE_LABEL_RENDERER_MQH
#define MSTNG_DRAW_ELLIOT_WAVE_LABEL_RENDERER_MQH

#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Draw\DrawUtil.mqh>
#include <Mstng\Draw\Wave\DrawWaveObjectCache.mqh>
#include <Mstng\Draw\Wave\Label\ElliotWaveLabelBuilder.mqh>
#include <Mstng\Util\StringUtil.mqh>

/**
 * 波動ラベルの差分登録と直接描画を切り替え、ツールチップも同じ名前で管理する。
 */
class ElliotWaveLabelRenderer {
public:
    /**
     * 配置済みの文字を登録する。キャッシュ未使用時は直ちにチャートへ反映する。
     */
    static void draw(DrawWaveObjectCache *fromCache, const string fromName, const string fromFont,
            const int fromSize, const ElliotWaveLabel &fromLabel, const datetime fromTime,
            const double fromPrice, const int fromRightWidth) {
        if (fromCache != NULL) {
            fromCache.addText(fromName, fromFont, fromLabel.fontColor, fromSize, fromLabel.text,
                fromTime, fromPrice, fromLabel.tooltip, fromRightWidth);
            return;
        }

        DrawUtil::setText(fromName, fromFont, fromLabel.fontColor, fromSize, fromLabel.text, fromTime, fromPrice);
        ObjectSetString(0, Constant::PREFIX + fromName, OBJPROP_TOOLTIP, fromLabel.tooltip);
    }

    /**
     * 直接描画時だけ範囲外のラベルを消す。差分描画ではフレーム終了時に回収する。
     * @param fromIndex 文字列生成前に対象外となった場合だけ、接頭辞に付ける点番号。
     */
    static void removeUncached(DrawWaveObjectCache *fromCache, const string fromName, const int fromIndex = -1) {
        if (fromCache != NULL) {
            return;
        }

        string name = Constant::PREFIX + fromName;
        if (fromIndex >= 0) {
            name += StringUtil::zeroPadding(fromIndex, 2);
        }

        ObjectDelete(0, name);
    }
};

#endif // MSTNG_DRAW_ELLIOT_WAVE_LABEL_RENDERER_MQH

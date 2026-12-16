//+------------------------------------------------------------------+
//|                                       ElliotWaveLabelBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_WAVE_LABEL_BUILDER_MQH
#define MSTNG_DRAW_ELLIOT_WAVE_LABEL_BUILDER_MQH

#include <Mstng\Draw\DrawProperties.mqh>
#include <Mstng\Draw\Wave\ElliotParentDisplayRange.mqh>
#include <Mstng\Draw\Wave\Label\ElliotChartParentLabel.mqh>
#include <Mstng\Draw\Wave\Label\ElliotWaveLabelTextCache.mqh>
#include <Mstng\Draw\Wave\WaveDrawTiming.mqh>

/**
 * 1つの波動ポイントに表示するラベルの内容と描画属性。
 */
struct ElliotWaveLabel {
    /** チャートの表示文字列。 */
    string text;

    /** 親区間の補足説明。 */
    string tooltip;

    /** 波動の確定状態と高値・安値に応じた文字色。 */
    color fontColor;

    /** 基準価格からの上下位置を表すレベル。 */
    double level;
};

/**
 * 波動ポイントから表示内容を作り、最新波動の確定状態に応じて配色する。
 */
class ElliotWaveLabelBuilder {
public:
    /**
     * 表示対象の副次波には親情報を追加し、未確定記号はラベル本体だけに付ける。
     */
    static void build(Wave &fromWave, ZigZagPoint *fromPoint, const int fromIndex,
            const bool fromLast, const bool fromUpper, const bool fromShowParent,
            const ElliotParentDisplayRange fromRange, const DrawProperties &fromProperties,
            const double fromUpLevel, const double fromDownLevel,
            WaveDrawTiming *fromTiming, ElliotWaveLabel &fromLabel, ElliotWaveLabelTextCache *fromTexts = NULL) {
        fromLabel.tooltip = "";
        if (fromTexts == NULL) {
            fromLabel.text = ElliotWaveLabelTextCache::format(fromPoint, fromUpper);
        } else {
            fromLabel.text = fromTexts.resolve(fromPoint, fromUpper);
        }

        if (fromShowParent) {
            WaveDrawTiming::markLabel(fromTiming, waveLabelText);
            string parentSuffix = "";
            string parentTooltip = "";
            if (ElliotChartParentLabel::build(GetPointer(fromWave), fromIndex, fromRange,
                    parentSuffix, parentTooltip)) {
                fromLabel.tooltip = fromLabel.text;
                if (parentTooltip != "") {
                    fromLabel.tooltip += "\n" + parentTooltip;
                }

                fromLabel.text += " " + parentSuffix;
            }

            WaveDrawTiming::markLabel(fromTiming, waveLabelParent);
        }

        bool latest = fromWave.index == 0;
        bool unconfirmed = latest && fromLast && !fromWave.isConfirmed;
        if (unconfirmed) {
            fromLabel.text = fromWave.getConfirmedLabel() + fromLabel.text;
        }

        fromLabel.fontColor = White;
        if (fromPoint.isPeak) {
            fromLabel.level = -fromUpLevel;
            if (unconfirmed) {
                fromLabel.fontColor = fromProperties.elliotMikakuteiUpColor;
            } else if (latest) {
                fromLabel.fontColor = fromProperties.elliotUpColor;
            }
        } else {
            fromLabel.level = fromDownLevel;
            if (unconfirmed) {
                fromLabel.fontColor = fromProperties.elliotMikakuteiDownColor;
            } else if (latest) {
                fromLabel.fontColor = fromProperties.elliotDownColor;
            }
        }
    }
};

#endif // MSTNG_DRAW_ELLIOT_WAVE_LABEL_BUILDER_MQH

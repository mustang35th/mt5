//+------------------------------------------------------------------+
//|                                        ElliotWaveLabelCaches.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_WAVE_LABEL_CACHES_MQH
#define MSTNG_ELLIOT_WAVE_LABEL_CACHES_MQH

#include <Mstng\Draw\Wave\DrawElliot.mqh>
#include <Mstng\Draw\Wave\Label\ElliotLabelPositionCache.mqh>
#include <Mstng\Draw\Wave\Label\ElliotWaveLabelFrameCache.mqh>
#include <Mstng\Draw\Wave\Label\ElliotWaveLabelTextCache.mqh>
#include <Mstng\Draw\Wave\WaveDrawTiming.mqh>

/**
 * 1チャート分の波動ラベルのキャッシュをまとめて準備・破棄する。
 */
class ElliotWaveLabelCaches {
public:
    /**
     * 表示範囲を確定してから波動の照合と本文の登録を開始する。
     */
    void prepare(DrawElliot &fromDrawElliot, WaveDrawTiming *fromTiming) {
        this.labelPositions.begin(fromTiming);
        fromDrawElliot.setLabelPositions(GetPointer(this.labelPositions));
        this.labelFrames.begin(this.labelPositions.getFrameView());
        fromDrawElliot.setLabelFrames(GetPointer(this.labelFrames));
        this.labelTexts.begin();
        fromDrawElliot.setLabelTexts(GetPointer(this.labelTexts));
    }

    /**
     * オブジェクト反映失敗時は配置の再利用だけを中止する。
     */
    void invalidateFrames() {
        this.labelFrames.clear();
    }

    /**
     * 履歴再取得・描画終了時には座標・本文も破棄する。
     */
    void clear() {
        this.labelPositions.clear();
        this.labelTexts.clear();
        this.invalidateFrames();
    }

    /**
     * 不正な表示価格範囲が続く場合だけラベル再描画を待機する。
     */
    bool waitForRange() { return this.labelPositions.waitForRange(GetTickCount64()); }

    /**
     * 前回の描画時と現在の価格系列が同じか照合する。
     */
    bool matchesDrawnSeries() { return this.labelPositions.matchesDrawnSeries(); }

    /**
     * 前回描画時の系列、縦横の表示範囲、縮尺、余白を照合する。
     */
    bool matchesDrawnView() { return this.labelPositions.matchesDrawnView(); }

private:
    /** 表示条件と分析点が変わらない波動ラベルの座標。 */
    ElliotLabelPositionCache labelPositions;

    /** 波動ラベルの書式化済み本文。 */
    ElliotWaveLabelTextCache labelTexts;

    /** 時間足ごとの波動ラベル要求の照合情報。 */
    ElliotWaveLabelFrameCache labelFrames;
};

#endif // MSTNG_ELLIOT_WAVE_LABEL_CACHES_MQH

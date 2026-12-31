//+------------------------------------------------------------------+
//|                                            ElliotDrawOptions.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_DRAW_OPTIONS_MQH
#define MSTNG_ELLIOT_DRAW_OPTIONS_MQH

#include <Mstng\Draw\Wave\ElliotParentDisplayRange.mqh>

/**
 * 波動の描画経路。通常分析と分析再利用の両方で上下FITを更新する。
 */
enum WaveDrawSource {
    waveSourceChart,
    waveSourceAnalysis,
    waveSourceReuse,
    waveSourceRepair
};

/**
 * チャートの再描画時点で確定した波動・背景の表示設定。
 */
struct ElliotDrawOptions {
    /** 波動情報の表示有無 */
    bool infoVisible;

    /** 波動ラベルをチャート上下端に収めるか */
    bool clampVertical;

    /** 波動情報の簡易表示有無 */
    bool simpleInfo;

    /** 波動ラベルを表示する上位時間足数 */
    int higherTimeFrameCount;

    /** 共通背景の描画有無 */
    bool drawBackground;

    /** 副次波への親波情報の表示有無 */
    bool parentInfoVisible;

    /** 親波情報の表示範囲 */
    ElliotParentDisplayRange parentDisplayRange;

    /**
     * 全体描画の既定値で初期化する。
     */
    ElliotDrawOptions() {
        this.infoVisible = true;
        this.clampVertical = false;
        this.simpleInfo = false;
        this.higherTimeFrameCount = 2;
        this.drawBackground = true;
        this.parentInfoVisible = false;
        this.parentDisplayRange = ELLIOT_PARENT_LATEST_POINT;
    }

    /**
     * 背景は毎回更新するため、波動の配置と内容に関わる設定だけを比較する。
     */
    bool matchesWaves(const ElliotDrawOptions &fromOther) const {
        return this.infoVisible == fromOther.infoVisible && this.clampVertical == fromOther.clampVertical
            && this.simpleInfo == fromOther.simpleInfo && this.higherTimeFrameCount == fromOther.higherTimeFrameCount
            && this.parentInfoVisible == fromOther.parentInfoVisible && this.parentDisplayRange == fromOther.parentDisplayRange;
    }
};

#endif // MSTNG_ELLIOT_DRAW_OPTIONS_MQH

//+------------------------------------------------------------------+
//|                              ZigZagElliotMonitorWaveSnapshot.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_MONITOR_WAVE_SNAPSHOT_MQH
#define MSTNG_ZIGZAG_ELLIOT_MONITOR_WAVE_SNAPSHOT_MQH

#include <Mstng\Common\AlertCorrectionTimeFrame.mqh>
#include <Mstng\Draw\Panel\Adapter\ElliotWaveSnapshot.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Policy\ZigZagElliotEntryText.mqh>

/**
 * 安定した判定で採用した上位足と監視足の波動を、分析解放後も表示できる値として保持する。
 * 分析未実施と、分析完了後に方向条件などで採用されなかった状態を区別する。
 */
struct ZigZagElliotMonitorWaveSnapshot {
    /** 安定した元分析と戦略の確認が完了した場合true。 */
    bool analyzed;

    /** 戦略がエントリー判定用の分析を採用した場合true。 */
    bool adopted;

    /** 今回の監視足の開始サーバー時刻。 */
    datetime targetBarTime;

    /** 採用分析で方向を補正した時間足。補正なし・未採用はPERIOD_CURRENT。 */
    ENUM_TIMEFRAMES correctionTimeFrame;

    /** 2足補正のうち下位の時間足。1足以下の場合はPERIOD_CURRENT。 */
    ENUM_TIMEFRAMES secondCorrectionTimeFrame;

    /** 採用分析の上位足の最新波動。 */
    ElliotWaveSnapshot upper;

    /** 採用分析の監視足の最新波動。 */
    ElliotWaveSnapshot current;

    /**
     * 未分析状態で生成する。
     */
    ZigZagElliotMonitorWaveSnapshot() {
        this.reset();
    }

    /**
     * 前回の採用状態と波動情報を破棄する。
     */
    void reset() {
        this.analyzed = false;
        this.adopted = false;
        this.targetBarTime = 0;
        this.correctionTimeFrame = PERIOD_CURRENT;
        this.secondCorrectionTimeFrame = PERIOD_CURRENT;
        this.upper.reset();
        this.current.reset();
    }

    /**
     * 戦略が採用した分析から上位足と監視足を保存する。追加分析は行わない。
     * 安定性と準備完了を確認した後だけ呼び出し、NULLは分析済み・未採用として保存する。
     *
     * @param fromAnalysis 戦略の採用分析。元分析や補正分析の所有権は移さない。
     * @param fromTargetBarTime 今回の監視足の開始サーバー時刻。
     * @param fromCorrectionTimeFrame 採用分析の方向補正時間足。
     * @param fromSecondCorrectionTimeFrame 採用した2足目の補正時間足。
     */
    void capture(ElliotAll *fromAnalysis, const datetime fromTargetBarTime,
            const ENUM_TIMEFRAMES fromCorrectionTimeFrame, const ENUM_TIMEFRAMES fromSecondCorrectionTimeFrame) {
        this.reset();
        this.analyzed = true;
        this.targetBarTime = fromTargetBarTime;
        if (fromAnalysis == NULL) {
            return;
        }

        this.adopted = true;
        if (AlertCorrectionTimeFrame::isAllowed(_Period, fromCorrectionTimeFrame)) {
            this.correctionTimeFrame = fromCorrectionTimeFrame;
            if (AlertCorrectionTimeFrame::isPair(_Period, fromCorrectionTimeFrame, fromSecondCorrectionTimeFrame)) {
                this.secondCorrectionTimeFrame = fromSecondCorrectionTimeFrame;
            }
        }

        ENUM_TIMEFRAMES upperFrame = ZigZagElliotEntryText::upperFrame(_Period);
        this.upper.capture(fromAnalysis.getElliot(upperFrame));
        this.current.capture(fromAnalysis.getElliot(_Period));
    }
};

#endif // MSTNG_ZIGZAG_ELLIOT_MONITOR_WAVE_SNAPSHOT_MQH

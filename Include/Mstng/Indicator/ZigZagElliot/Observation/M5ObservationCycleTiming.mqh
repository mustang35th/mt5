//+------------------------------------------------------------------+
//|                                     M5ObservationCycleTiming.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_CYCLE_TIMING_MQH
#define MSTNG_M5_OBSERVATION_CYCLE_TIMING_MQH

/**
 * M5巡回中の各処理をマイクロ秒で積算する。DBへの保存値は変更しない。
 */
class M5ObservationCycleTiming {
public:
    /** 履歴準備時間（μs）。 */
    ulong historyUs;

    /** 通常分析時間（μs）。 */
    ulong analysisUs;

    /** 観測固定時間（μs）。 */
    ulong snapshotUs;

    /** 補正分析・固定時間（μs）。 */
    ulong correctionUs;

    /** 観測保存時間（μs）。 */
    ulong saveUs;

    /** 元観測照合時間（μs）。 */
    ulong verifyUs;

    /** 補正保存時間（μs）。 */
    ulong correctionSaveUs;

    /** 通常分析の試行件数。 */
    int analyses;

    /** 観測保存の試行件数。 */
    int saves;

    /** 補正保存の試行件数。 */
    int correctionSaves;

    /**
     * 初期描画では計測しない。
     */
    M5ObservationCycleTiming() {
        this.active = false;
        this.lastLog = 0;
    }

    /**
     * 銘柄巡回の開始時に区間値を初期化する。
     */
    void begin() {
        this.started = GetMicrosecondCount();
        this.active = true;
        this.historyUs = 0;
        this.analysisUs = 0;
        this.snapshotUs = 0;
        this.correctionUs = 0;
        this.saveUs = 0;
        this.verifyUs = 0;
        this.correctionSaveUs = 0;
        this.analyses = 0;
        this.saves = 0;
        this.correctionSaves = 0;
    }

    /**
     * 処理のあるLIVE巡回と遅い巡回を記録し、テスターでは通常出力を間引く。
     */
    string finish(const ulong fromDisplayStart, const bool fromTester) {
        if (!this.active) {
            return "";
        }

        this.active = false;
        ulong now = GetMicrosecondCount();
        ulong elapsed = now - this.started;
        bool idle = this.analyses + this.saves + this.correctionSaves == 0;
        if (elapsed < 500000 && (idle || (fromTester && this.lastLog > 0 && now - this.lastLog < 60000000))) {
            return "";
        }

        this.lastLog = now;

        return StringFormat("M5_OBS_CYCLE analyses=%d saves=%d correctionSaves=%d "
            "historyMs=%.3f analysisMs=%.3f snapshotMs=%.3f correctionMs=%.3f saveMs=%.3f "
            "verifyMs=%.3f correctionSaveMs=%.3f displayMs=%.3f totalMs=%.3f",
            this.analyses, this.saves, this.correctionSaves, this.historyUs / 1000.0,
            this.analysisUs / 1000.0, this.snapshotUs / 1000.0, this.correctionUs / 1000.0,
            this.saveUs / 1000.0, this.verifyUs / 1000.0, this.correctionSaveUs / 1000.0,
            (now - fromDisplayStart) / 1000.0, elapsed / 1000.0);
    }

private:
    /** 巡回の計測中。 */
    bool active;

    /** 巡回開始時刻（μs）。 */
    ulong started;

    /** 直近出力時刻（μs）。 */
    ulong lastLog;
};

#endif // MSTNG_M5_OBSERVATION_CYCLE_TIMING_MQH

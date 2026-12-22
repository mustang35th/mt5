//+------------------------------------------------------------------+
//|                                      M5ObservationPeakTiming.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_PEAK_TIMING_MQH
#define MSTNG_M5_OBSERVATION_PEAK_TIMING_MQH

/**
 * 保存観測の更新時間を60秒単位で集計し、100ms以上の最長回だけを報告する。
 */
class M5ObservationPeakTiming {
public:
    /**
     * 初回の更新終了時に集計を開始する。
     */
    M5ObservationPeakTiming() {
        this.windowReady = false;
    }

    /**
     * 時計の巻き戻りを確認し、今回の内訳を保存する必要があるか返す。
     */
    bool shouldReplace(const ulong fromTick, const ulong fromDuration) {
        if (!this.windowReady || fromTick < this.previousTick) {
            this.resetWindow(fromTick);
        }

        this.previousTick = fromTick;

        return fromDuration >= 100000 && fromDuration > this.peakDuration;
    }

    /**
     * 最長時間と同じ更新の終了時刻・内訳を保持する。
     */
    void replacePeak(const ulong fromDuration, const string &fromDetail) {
        this.peakDuration = fromDuration;
        this.peakTick = this.previousTick;
        this.peakDetail = fromDetail;
    }

    /**
     * 集計区間の末尾に達した更新を含めて報告し、次の区間を開始する。
     */
    string takeLog(const ulong fromTick) {
        if (fromTick - this.windowStart < 60000) {
            return "";
        }

        string result = this.peakDetail;
        if (this.peakDuration > 0) {
            result += StringFormat(" peakAgeMs=%I64u", fromTick - this.peakTick);
        }

        this.resetWindow(fromTick);

        return result;
    }

private:
    /** 集計開始済みの場合true。 */
    bool windowReady;

    /** 集計開始時刻（ミリ秒）。 */
    ulong windowStart;

    /** 時計の巻き戻りを検出する前回の更新終了時刻。 */
    ulong previousTick;

    /** 100ms以上の最長更新時間（マイクロ秒）。 */
    ulong peakDuration;

    /** 最長回の終了時刻（ミリ秒）。 */
    ulong peakTick;

    /** 各区間を同じ更新から取得した内訳。 */
    string peakDetail;

    /**
     * 新しい集計区間を開始し、前回の最長値を破棄する。
     */
    void resetWindow(const ulong fromTick) {
        this.windowReady = true;
        this.windowStart = fromTick;
        this.peakDuration = 0;
        this.peakDetail = "";
    }
};

#endif // MSTNG_M5_OBSERVATION_PEAK_TIMING_MQH

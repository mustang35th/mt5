//+------------------------------------------------------------------+
//|                                              AlertSaveTiming.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ALERT_SAVE_TIMING_MQH
#define MSTNG_ALERT_SAVE_TIMING_MQH

/** アラートの組み立て・保存の計測区間。 */
enum ENUM_ALERT_SAVE_PART {
    alertSaveBuild,
    alertSaveJpy,
    alertSaveLookup,
    alertSaveInsert,
    alertSaveExtra,
    alertSaveFrames,
    alertSavePoints,
    alertSaveCorrection,
    alertSaveCorrectedFrames,
    alertSaveCorrectedPoints,
    alertSaveCommit,
    alertSaveOriginalRows,
    alertSaveCorrectedRows,
    alertSaveBuildPoints,
    alertSaveAnalysisText,
    alertSaveBuildCsv,
    alertSaveSnapshotHash,
    alertSaveComparisonHash,
    alertSavePartCount
};

/**
 * アラート保存の各処理を、早期終了を含めてスコープ単位で集計する。
 * 集計区間の開始・終了は診断ログの出力側が管理する。
 */
class AlertSaveTiming {
public:
    /**
     * 診断区間の切替時に前回の計測値を破棄する。
     */
    static void reset(const bool fromActive) {
        active = fromActive;
        ArrayInitialize(calls, 0);
        ArrayInitialize(elapsed, 0);
    }

    /**
     * 保存処理の計測を開始する。
     */
    AlertSaveTiming(const ENUM_ALERT_SAVE_PART fromPart, const bool fromCorrected = false) {
        this.part = fromPart;
        if (fromCorrected && fromPart == alertSaveFrames) {
            this.part = alertSaveCorrectedFrames;
        } else if (fromCorrected && fromPart == alertSavePoints) {
            this.part = alertSaveCorrectedPoints;
        }

        this.started = 0;
        if (active) {
            this.started = GetMicrosecondCount();
        }
    }

    /**
     * 計測中の区間に件数と所要時間を加算する。
     */
    ~AlertSaveTiming() {
        if (active && this.started > 0) {
            calls[this.part]++;
            elapsed[this.part] += GetMicrosecondCount() - this.started;
        }
    }

    /**
     * 実行した処理だけを既存のTIMINGログ形式で返す。
     */
    static string format() {
        string result = "";
        for (int i = 0; i < alertSavePartCount; i++) {
            if (calls[i] > 0) {
                string name = logName(i);
                result += StringFormat(" %sCalls=%I64u %sUs=%I64u", name, calls[i], name, elapsed[i]);
            }
        }

        return result;
    }

private:
    /**
     * 各処理のログ項目名を返す。
     */
    static string logName(const int fromPart) {
        switch (fromPart) {
            case alertSaveBuild: return "alertBuild";
            case alertSaveJpy: return "alertJpy";
            case alertSaveLookup: return "alertLookup";
            case alertSaveInsert: return "alertInsert";
            case alertSaveExtra: return "alertExtra";
            case alertSaveFrames: return "alertFrames";
            case alertSavePoints: return "alertPoints";
            case alertSaveCorrection: return "alertCorrection";
            case alertSaveCorrectedFrames: return "alertCorrectedFrames";
            case alertSaveCorrectedPoints: return "alertCorrectedPoints";
            case alertSaveCommit: return "alertCommit";
            case alertSaveOriginalRows: return "alertOriginalRows";
            case alertSaveCorrectedRows: return "alertCorrectedRows";
            case alertSaveBuildPoints: return "alertBuildPoints";
            case alertSaveAnalysisText: return "alertAnalysisText";
            case alertSaveBuildCsv: return "alertBuildCsv";
            case alertSaveSnapshotHash: return "alertSnapshotHash";
            case alertSaveComparisonHash: return "alertComparisonHash";
        }

        return "";
    }

    /** 集計を行う場合true。 */
    static bool active;

    /** 処理別の実行回数。 */
    static ulong calls[alertSavePartCount];

    /** 処理別の累積時間（マイクロ秒）。 */
    static ulong elapsed[alertSavePartCount];

    /** 計測対象。 */
    ENUM_ALERT_SAVE_PART part;

    /** 計測開始時刻（マイクロ秒）。 */
    ulong started;
};

bool AlertSaveTiming::active = false;
ulong AlertSaveTiming::calls[alertSavePartCount];
ulong AlertSaveTiming::elapsed[alertSavePartCount];

#endif // MSTNG_ALERT_SAVE_TIMING_MQH

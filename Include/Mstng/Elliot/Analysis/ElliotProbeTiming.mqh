//+------------------------------------------------------------------+
//|                                           ElliotProbeTiming.mqh |
//|                                            Copyright 2026, Mstng |
//+------------------------------------------------------------------+
#ifndef MSTNG_ELLIOT_PROBE_TIMING_MQH
#define MSTNG_ELLIOT_PROBE_TIMING_MQH

/**
 * 過去波動収集の処理時間を、既存の観測CSVとは別に記録するクラス。
 * FRAMEはOBSERVATIONの内訳であり、両者を足し合わせない。
 * 時刻にはテスター時刻ではなくGetMicrosecondCountを使用する。
 */
class ElliotProbeTiming {
private:
    /** 計測CSV。無効時は計測値を記録しない。 */
    int file;

    /** 観測開始時刻。0は観測対象外。 */
    ulong started;

    /** 時間足別の準備・分析・照合・書込時間。 */
    ulong frames[5][4];

    /** 時間足別の判定結果。 */
    string statuses[5];

    /** 時間足別の分析要求本数。 */
    int requested[5];

    /** 時間足別の価格照合本数。 */
    int minutes[5];

    /** 観測全体の書込・作成・flush・終了時間。 */
    ulong storage[4];

    /** 記録済み観測数。 */
    int count;

    /** 計測CSV自体の書込所要時間。観測時間には含めない。 */
    ulong diagnosticTime;

    /** 実行全体の準備・分析・照合・保存・その他時間。 */
    ulong totals[5];

    /** 計測CSVの書込失敗。正常な計測完了として扱わない。 */
    bool failed;

public:
    /**
     * ファイル未作成の状態で初期化する。
     */
    ElliotProbeTiming() {
        file = INVALID_HANDLE;
        started = 0;
        count = 0;
        diagnosticTime = 0;
        failed = false;
        ArrayInitialize(totals, 0);
    }

    /**
     * 1実行につき1つの計測ファイルを開く。
     */
    bool open(const string fromPrefix) {
        file = FileOpen(fromPrefix + "timing.csv",
            FILE_WRITE | FILE_CSV | FILE_ANSI | FILE_COMMON | FILE_SHARE_READ, ',', CP_UTF8);
        if (file == INVALID_HANDLE) {
            return false;
        }

        return FileWrite(file, "kind", "anchor_time", "frame", "status", "prepare_us",
            "analysis_us", "audit_us", "write_us", "open_us", "flush_us", "close_us",
            "other_us", "total_us", "requested_bars", "audit_minutes") > 0;
    }

    /**
     * 収集対象のH1観測のみ計測を開始する。ウォームアップは対象外。
     */
    void begin() {
        if (file == INVALID_HANDLE) {
            return;
        }

        ArrayInitialize(frames, 0);
        ArrayInitialize(storage, 0);
        ArrayInitialize(requested, 0);
        ArrayInitialize(minutes, 0);
        for (int i = 0; i < 5; i++) {
            statuses[i] = "NOT_RUN";
        }

        started = GetMicrosecondCount();
    }

    /**
     * 時間足別の区間時間を加算する。0準備・1分析・2照合・3書込。
     */
    void addFrame(const int fromIndex, const int fromStage, const ulong fromStarted) {
        if (started != 0) {
            frames[fromIndex][fromStage] += GetMicrosecondCount() - fromStarted;
        }
    }

    /**
     * 時間足全体の判定結果と処理本数を保持する。
     */
    void setFrame(const int fromIndex, const string fromStatus,
            const int fromRequested, const int fromMinutes) {
        if (started != 0) {
            statuses[fromIndex] = fromStatus;
            requested[fromIndex] = fromRequested;
            minutes[fromIndex] = fromMinutes;
        }
    }

    /**
     * 観測共通の保存時間を加算する。0書込・1作成・2flush・3終了。
     */
    void addStorage(const int fromStage, const ulong fromStarted) {
        if (started != 0) {
            storage[fromStage] += GetMicrosecondCount() - fromStarted;
        }
    }

    /**
     * 内訳と全体時間を記録する。ログは24観測ごとに集約する。
     * オブジェクト解放、ログ等は全体から計測区間を引いたotherへ含める。
     */
    void finish(const datetime fromAnchor, const string fromStatus, const ENUM_TIMEFRAMES &fromFrames[]) {
        if (started == 0) {
            return;
        }

        ulong total = GetMicrosecondCount() - started;
        started = 0;
        ulong diagnosticStarted = GetMicrosecondCount();
        ulong sums[4] = {};
        for (int i = 0; i < 5; i++) {
            ulong frameTotal = 0;
            for (int j = 0; j < 4; j++) {
                sums[j] += frames[i][j];
                frameTotal += frames[i][j];
            }

            if (FileWrite(file, "FRAME", (long)fromAnchor, (int)fromFrames[i], statuses[i],
                    frames[i][0], frames[i][1], frames[i][2], frames[i][3],
                    0, 0, 0, 0, frameTotal, requested[i], minutes[i]) == 0) {
                failed = true;
            }
        }

        ulong writeTime = sums[3] + storage[0];
        ulong saveTime = writeTime + storage[1] + storage[2] + storage[3];
        ulong measured = sums[0] + sums[1] + sums[2] + saveTime;
        ulong other = 0;
        if (measured <= total) {
            other = total - measured;
        } else {
            failed = true;
        }

        if (FileWrite(file, "OBSERVATION", (long)fromAnchor, 0, fromStatus,
                sums[0], sums[1], sums[2], writeTime, storage[1], storage[2], storage[3],
                other, total, 0, 0) == 0) {
            failed = true;
        }

        totals[0] += sums[0];
        totals[1] += sums[1];
        totals[2] += sums[2];
        totals[3] += saveTime;
        totals[4] += other;
        count++;
        if (count % 24 == 0) {
            FileFlush(file);
            printSummary("PROGRESS");
        }

        diagnosticTime += GetMicrosecondCount() - diagnosticStarted;
    }

    /**
     * 計測ファイルを閉じ、最終集計をログへ出力する。
     */
    void close() {
        if (file == INVALID_HANDLE) {
            return;
        }

        ulong diagnosticStarted = GetMicrosecondCount();
        FileClose(file);
        file = INVALID_HANDLE;
        diagnosticTime += GetMicrosecondCount() - diagnosticStarted;
        printSummary("END");
    }

private:
    /**
     * 各処理の累積実時間をミリ秒単位で出す。
     */
    void printSummary(const string fromPhase) {
        string level = "INFO";
        if (failed) {
            level = "ERROR";
        }

        PrintFormat("%s ElliotAsOfProbe TIMING %s observations=%d prepareMs=%.3f analysisMs=%.3f auditMs=%.3f saveMs=%.3f otherMs=%.3f diagnosticMs=%.3f valid=%s",
            level, fromPhase, count, totals[0] / 1000.0, totals[1] / 1000.0,
            totals[2] / 1000.0, totals[3] / 1000.0, totals[4] / 1000.0,
            diagnosticTime / 1000.0, (string)!failed);
    }
};

#endif

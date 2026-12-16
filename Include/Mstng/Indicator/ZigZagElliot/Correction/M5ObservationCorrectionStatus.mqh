//+------------------------------------------------------------------+
//|                                M5ObservationCorrectionStatus.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_CORRECTION_STATUS_MQH
#define MSTNG_M5_OBSERVATION_CORRECTION_STATUS_MQH

/**
 * 補正専用FIFOの現在状態と起動後の累計を表示する。分析失敗と保存失敗を区別する。
 */
class M5ObservationCorrectionStatus {
public:
    /** 補正収集の有効状態。 */
    bool enabled;

    /** 現在の補正保存待ち件数。 */
    int queued;

    /** 補正FIFO容量。 */
    int capacity;

    /** 状態のみの記録を含む補正DB保存済み件数。 */
    int saved;

    /** 補正DB保存失敗の累計試行回数。同じ記録の再試行も加算する。 */
    int saveFailures;

    /** 元観測の読込照合失敗の累計試行回数。 */
    int verificationFailures;

    /** キュー満杯・追加失敗で新規補正を破棄した累計件数。 */
    int dropped;

    /** 別Run・保存内容不一致のため関連付けなかった累計件数。 */
    int skipped;

    /** 補正記録を確保・取得できなかった累計件数。 */
    int captureFailures;

    /** 現在の待機理由。復旧時は空文字へ戻す。 */
    string waitReason;

    /**
     * 起動時の空状態で初期化する。
     */
    M5ObservationCorrectionStatus() { this.reset(); }

    /**
     * 起動後の累計と現在状態を初期化する。
     */
    void reset() {
        this.enabled = false;
        this.queued = 0;
        this.capacity = 0;
        this.saved = 0;
        this.saveFailures = 0;
        this.verificationFailures = 0;
        this.dropped = 0;
        this.skipped = 0;
        this.captureFailures = 0;
        this.waitReason = "";
    }

    /**
     * 過去の失敗回数ではなく、現在の待機状態を返す。
     */
    string getStateText() {
        if (!this.enabled) {
            return "OFF";
        }

        if (this.queued == 0) {
            return "待ちなし";
        }

        if (this.waitReason != "") {
            return this.waitReason;
        }

        return "保存待ち";
    }

    /**
     * 現在待ち件数と累計を区別した補正専用の表示行を返す。
     */
    string getSummaryText(const int fromRow) {
        if (!this.enabled) {
            if (fromRow == 0) {
                return "補正収集 OFF";
            }

            return "補正件数：有効化した起動内の累計（待ちは現在件数）";
        }

        if (fromRow == 0) {
            return StringFormat("補正 待ち %d/%d | 保存済 %d | 保存失敗 %d回 | 破棄 %d",
                this.queued, this.capacity, this.saved, this.saveFailures, this.dropped);
        }

        return StringFormat("補正 照合失敗 %d回 | 非関連 %d | 取得失敗 %d | %s",
            this.verificationFailures, this.skipped, this.captureFailures, this.getStateText());
    }

    /**
     * 進捗ログ用の現在状態と累計を返す。
     */
    string getLogText() {
        return StringFormat("queued=%d capacity=%d saved=%d saveFailed=%d verifyFailed=%d dropped=%d skipped=%d captureFailed=%d state=%s",
            this.queued, this.capacity, this.saved, this.saveFailures, this.verificationFailures,
            this.dropped, this.skipped, this.captureFailures, this.getStateText());
    }
};

#endif // MSTNG_M5_OBSERVATION_CORRECTION_STATUS_MQH

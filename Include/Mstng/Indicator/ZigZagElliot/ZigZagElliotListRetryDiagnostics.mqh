//+------------------------------------------------------------------+
//|                              ZigZagElliotListRetryDiagnostics.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+
#ifndef MSTNG_ZIGZAG_ELLIOT_LIST_RETRY_DIAGNOSTICS_MQH
#define MSTNG_ZIGZAG_ELLIOT_LIST_RETRY_DIAGNOSTICS_MQH

/**
 * 同じ更新基準足の再試行について、復帰または上限到達を一度だけ記録する。
 * 再試行の実行可否・回数・間隔は変更しない。
 */
class ZigZagElliotListRetryDiagnostics {
public:
    /**
     * 未観測状態で初期化する。
     */
    ZigZagElliotListRetryDiagnostics() {
        this.reset();
    }

    /**
     * 再初期化・終了時に前回の未完了状態を破棄する。
     */
    void reset() {
        this.barTime = 0;
        this.hadPending = false;
        this.outcomeLogged = false;
        this.pendingDetails = "";
    }

    /**
     * 処理結果を受け取り、復帰または上限到達時だけ診断文を返す。
     * 新しい足・時刻巻戻りでは前の足の未完了を復帰扱いにしない。
     */
    string record(const datetime fromBarTime, const int fromRetryCount,
            const int fromRetryLimit, const bool fromPending, const string fromDetails) {
        if (this.barTime != fromBarTime) {
            this.reset();
            this.barTime = fromBarTime;
        }

        if (this.outcomeLogged) {
            return "";
        }

        string outcome = "";
        if (fromPending) {
            this.hadPending = true;
            this.pendingDetails = fromDetails;
            if (fromRetryCount < fromRetryLimit) {
                return "";
            }

            outcome = "LIST_RETRY_EXHAUSTED";
        } else {
            if (!this.hadPending) {
                return "";
            }

            outcome = "LIST_RETRY_RECOVERED";
        }

        this.outcomeLogged = true;

        return outcome + " barServer=" + TimeToString(fromBarTime, TIME_DATE | TIME_SECONDS)
            + " retries=" + IntegerToString(fromRetryCount)
            + "/" + IntegerToString(fromRetryLimit)
            + " lastPending={" + this.pendingDetails + "}";
    }

private:
    /** 診断対象の更新基準足のサーバー時刻。 */
    datetime barTime;

    /** この足で未完了を一度でも観測した場合true。 */
    bool hadPending;

    /** この足の復帰または上限到達を出力済みの場合true。 */
    bool outcomeLogged;

    /** 最後の未完了理由と対象通貨。 */
    string pendingDetails;
};

#endif

//+------------------------------------------------------------------+
//|                                       H1EaAnalysisRetryState.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGH1EA_RUNTIME_H1EAANALYSISRETRYSTATE_MQH
#define MSTNGH1EA_RUNTIME_H1EAANALYSISRETRYSTATE_MQH

#include <MstngH1Ea\Runtime\H1EaOperationLogger.mqh>
#include <MstngH1Ea\Strategy\H1EaStrategy.mqh>

/**
 * H1のエントリー再試行期限と、分析・履歴待ちのログ抑制を銘柄ごとに保持する。
 */
class H1EaAnalysisRetryState {
public:
    /**
     * 待機記録のない状態で開始する。
     */
    H1EaAnalysisRetryState() {
        this.lastAnalysisLogText = "";
        this.lastAnalysisLogTime = 0;
        this.lastAnalysisErrorBar = 0;
        this.clearRetry();
    }

    /**
     * テスターの同一バーだけを対象に、期限到達時は再試行を許可する。
     */
    bool isWaiting(const bool fromTester, const datetime fromBar) const {
        return fromTester && this.analysisRetryBar == fromBar && TimeCurrent() < this.nextAnalysisRetryTime;
    }

    /**
     * 許可された分析の直前に前回の予約を消す。
     */
    void clearRetry() {
        this.analysisRetryBar = 0;
        this.nextAnalysisRetryTime = 0;
    }

    /**
     * テスターで失敗した足だけ、サーバー時刻の1秒後に再試行する。
     */
    void scheduleRetry(const datetime fromBar) {
        this.analysisRetryBar = fromBar;
        this.nextAnalysisRetryTime = TimeCurrent() + 1;
    }

    /**
     * 監視表示用の直近の待機理由を返す。
     */
    string getMessage() const { return this.lastAnalysisLogText; }

    /**
     * 期限切れになった判定足の通貨強弱待ちを識別する。
     */
    bool wasWaitingForStrength(const datetime fromBar) const {
        return this.lastAnalysisErrorBar == fromBar && this.lastAnalysisLogText == "CURRENCY_STRENGTH_WAITING";
    }

    /**
     * 履歴待機はINFOで最大1時間に1回、変化がない場合は1日に1回だけ出力する。
     * その他の分析エラーも同一理由・同一H1バーで重複出力しない。
     */
    void logAnalysisWait(H1EaStrategy &fromStrategy, H1EaOperationLogger &fromLogger,
            const datetime fromBar) {
        string reason = fromStrategy.getLastError();
        string message = reason;
        datetime now = TimeCurrent();
        if (reason == "ANALYSIS_HISTORY_UNAVAILABLE") {
            message += " " + fromStrategy.getHistoryStatusText();
            long elapsedSeconds = (long)(now - this.lastAnalysisLogTime);
            if (this.lastAnalysisLogText != "" && elapsedSeconds >= 0
                    && elapsedSeconds < 86400
                    && (message == this.lastAnalysisLogText || elapsedSeconds < 3600)) {
                return;
            }

            fromLogger.info("H1EaController.logAnalysisWait", "H1=" + IntegerToString(fromBar)
                + " " + message);
        } else {
            if (message == this.lastAnalysisLogText && fromBar == this.lastAnalysisErrorBar) {
                return;
            }

            this.lastAnalysisErrorBar = fromBar;
            fromLogger.error("H1EaController.logAnalysisWait", "H1=" + IntegerToString(fromBar)
                + " " + message);
        }

        this.lastAnalysisLogText = message;
        this.lastAnalysisLogTime = now;
    }

    /**
     * 分析再開を1回だけ通知し、次の障害を初回から記録できるようにする。
     */
    void clearAnalysisWait(H1EaStrategy &fromStrategy, H1EaOperationLogger &fromLogger,
            const bool fromHistoryOnly = false) {
        if (this.lastAnalysisLogText != "") {
            string readyCode = "ANALYSIS_READY";
            if (fromHistoryOnly) {
                readyCode = "HISTORY_READY";
            }
            fromLogger.info("H1EaController.clearAnalysisWait", readyCode + " "
                + fromStrategy.getHistoryStatusText());
        }

        this.lastAnalysisLogText = "";
        this.lastAnalysisLogTime = 0;
        this.lastAnalysisErrorBar = 0;
    }

private:
    /** 最後に出力した分析待機理由。毎Tickの同一ログを抑制する。 */
    string lastAnalysisLogText;

    /** 最後に分析待機理由を出力したサーバー時刻。 */
    datetime lastAnalysisLogTime;

    /** 履歴待機以外の分析エラーを最後に出力したH1バー。 */
    datetime lastAnalysisErrorBar;

    /** TesterのEntry分析に失敗したH1バー。トレイルやLIVEと共有しない。 */
    datetime analysisRetryBar;

    /** Tester内時刻での次回Entry分析時刻。成功時・H1切替時に解除する。 */
    datetime nextAnalysisRetryTime;
};

#endif

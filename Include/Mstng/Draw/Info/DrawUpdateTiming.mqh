//+------------------------------------------------------------------+
//|                                             DrawUpdateTiming.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_UPDATE_TIMING_MQH
#define MSTNG_DRAW_UPDATE_TIMING_MQH

#include <Mstng\Common\UpdateTimingStats.mqh>
#include <Mstng\Draw\Info\DrawInfoLabels.mqh>
#include <Mstng\Draw\Info\DrawZigZagElliotInfoLayout.mqh>

/**
 * 分析結果の寿命に依存せず、実行時間と更新状況の表示を保持する。
 */
class DrawUpdateTiming {
public:
    /**
     * 更新診断と実行時間の保持値を初期化する。
     */
    void reset() {
        this.timingEnabled = false;
        this.timingTooltipReady = false;
        this.timingRevision = 0;
        this.timingAttemptRevision = 0;
        this.timingIntervalSeconds = 0;
        this.timingTooltip = "";
        this.timingAttemptTooltip = "";
        this.timingAgeText = "更新--";
        this.timingExecTimeReady = false;
        this.timingExecTime = 0;
    }

    /**
     * 次の分析まで表示する実行時間を保持する。
     */
    void capture(const uint fromExecTime) {
        this.timingExecTime = fromExecTime;
        this.timingExecTimeReady = true;
    }

    /**
     * 更新診断と成功からの経過を、保持済みの実行時間ラベルへ反映する。
     * 分析結果を参照せず、全体描画やChartRedrawは行わない。
     *
     * @param fromLabels 情報欄の描画先
     * @param fromStats 更新間隔・遅延・試行結果の計測値
     * @param fromIntervalSeconds 設定された分析間隔秒
     * @param fromCurrentTick 経過秒の計算に使用する単調増加時刻
     */
    void update(DrawInfoLabels &fromLabels, UpdateTimingStats &fromStats,
            int fromIntervalSeconds, ulong fromCurrentTick) {
        this.timingEnabled = true;

        if (!this.timingTooltipReady
                || this.timingRevision != fromStats.getRevision()
                || this.timingIntervalSeconds != fromIntervalSeconds) {
            if (!this.timingTooltipReady
                    || this.timingAttemptRevision != fromStats.getAttemptRevision()
                    || this.timingIntervalSeconds != fromIntervalSeconds) {
                this.timingAttemptTooltip = this.getAttemptTimingTooltip(fromStats, fromIntervalSeconds);
                this.timingAttemptRevision = fromStats.getAttemptRevision();
            }

            this.timingTooltip = this.getUpdateTimingTooltip(fromStats);
            this.timingRevision = fromStats.getRevision();
            this.timingIntervalSeconds = fromIntervalSeconds;
            this.timingTooltipReady = true;
        }

        this.timingAgeText = "更新--";

        if (fromStats.hasSuccess()) {
            ulong elapsedSeconds = fromStats.getElapsedSinceSuccessMilliseconds(fromCurrentTick) / 1000;
            this.timingAgeText = StringFormat("更新%I64ds前", (long)elapsedSeconds);
        }

        this.draw(fromLabels, fromIntervalSeconds);
    }

    /**
     * 保持した実行時間と任意の更新診断を1ラベルだけへ反映する。
     * 診断を使用しない呼び出し元では既存の実行時間表示を維持する。
     *
     * @param fromLabels 情報欄の描画先
     * @param fromIntervalSeconds 設定された分析間隔秒
     */
    void draw(DrawInfoLabels &fromLabels, int fromIntervalSeconds) {
        string executionText = "[--ms]";

        if (this.timingExecTimeReady) {
            executionText = StringFormat("[%dms]", this.timingExecTime);
        }

        string text = StringFormat("%s<%ds>", executionText, fromIntervalSeconds);
        string tooltip = "";

        if (this.timingEnabled) {
            text += " " + this.timingAgeText;
            tooltip = this.timingTooltip;
        }

        fromLabels.update(infoExecTime, "execTime", clrWhite,
            DrawZigZagElliotInfoLayout::getTimeFontSize(), text, 0,
            DrawZigZagElliotInfoLayout::getExecutionTop(), tooltip, ANCHOR_LEFT_UPPER, this.timingEnabled);
    }

private:
    /** 更新診断の明示経路が使用されている場合true。 */
    bool timingEnabled;

    /** 計測値の説明文を生成済みの場合true。 */
    bool timingTooltipReady;

    /** 説明文を生成した計測値の更新番号。 */
    ulong timingRevision;

    /** 分析部分の説明文を生成した分析試行の更新番号。 */
    ulong timingAttemptRevision;

    /** 説明文を生成した設定間隔秒。 */
    int timingIntervalSeconds;

    /** 計測値または設定間隔の変更時だけ再生成する説明文。 */
    string timingTooltip;

    /** 分析試行または設定間隔の変更時だけ再生成する説明文の後半2行。 */
    string timingAttemptTooltip;

    /** 最後に計算した成功からの経過表示。 */
    string timingAgeText;

    /** 分析結果から実行時間を取得済みの場合true。 */
    bool timingExecTimeReady;

    /** 待機中に分析結果を参照しないため保持する実行時間。単位: ミリ秒。 */
    uint timingExecTime;

    /**
     * 更新間隔・前段処理・最終試行の説明文2行を先頭改行付きで生成する。
     * 初回で比較対象がない間隔と遅延は未計測として表示する。
     *
     * @param fromStats 更新間隔・遅延・試行結果の計測値
     * @param fromIntervalSeconds 設定された分析間隔秒
     * @return 分析試行の変更まで再利用する説明文の後半2行
     */
    string getAttemptTimingTooltip(UpdateTimingStats &fromStats, int fromIntervalSeconds) {
        string attemptInterval = "--";
        string successInterval = "--";
        string timerDelay = "--";
        string startDelay = "--";
        string auxiliary = "--";
        string lastAttempt = "未試行 --";

        if (fromStats.hasAttemptInterval()) {
            attemptInterval = StringFormat("%.1fs", (double)fromStats.getAttemptIntervalMilliseconds() / 1000.0);
            timerDelay = StringFormat("%I64dms", (long)fromStats.getTimerDelayMilliseconds());
            startDelay = StringFormat("%I64dms", (long)fromStats.getStartDelayMilliseconds());
        }

        if (fromStats.hasSuccessInterval()) {
            successInterval = StringFormat("%.1fs", (double)fromStats.getSuccessIntervalMilliseconds() / 1000.0);
        }

        if (fromStats.hasAttempt()) {
            auxiliary = StringFormat("%.1fms", fromStats.getAuxiliaryMilliseconds());
            string result = "失敗";

            if (fromStats.isLastSucceeded()) {
                result = "成功";
            }

            lastAttempt = StringFormat("%s %s %.1fms", result,
                fromStats.getLastState(), fromStats.getLastAttemptMilliseconds());
        }

        string tooltip = StringFormat("\n設定%ds 試行%s 成功%s / 予定超過%s 開始遅延%s",
            fromIntervalSeconds, attemptInterval, successInterval, timerDelay, startDelay);
        tooltip += "\n前段 " + auxiliary + " / 最終 " + lastAttempt;

        return tooltip;
    }

    /**
     * 前回Timerの計測値に、保持した分析診断2行を連結する。
     *
     * @param fromStats 前回完了Timerの計測値
     * @return 実行時間ラベルの説明文
     */
    string getUpdateTimingTooltip(UpdateTimingStats &fromStats) {
        string timer = "前回Timer未計測";
        if (fromStats.hasTimer()) {
            string mode = "待機";
            if (fromStats.wasTimerAnalysisExecuted()) {
                mode = "分析";
            }

            timer = StringFormat("前回Timer(%s) 全体%.1f / ラベル%.1fms",
                mode, fromStats.getTimerMilliseconds(), fromStats.getTimerLabelMilliseconds());
        }

        return timer + this.timingAttemptTooltip;
    }
};

#endif // MSTNG_DRAW_UPDATE_TIMING_MQH

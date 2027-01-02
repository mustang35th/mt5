//+------------------------------------------------------------------+
//|                              ZigZagElliotMonitorEntryDetails.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_MONITOR_ENTRY_DETAILS_MQH
#define MSTNG_ZIGZAG_ELLIOT_MONITOR_ENTRY_DETAILS_MQH

#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\ExpertAdvisor\Alert\Mtf3In3AlertResult.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorFrame.mqh>
#include <Mstng\Strength\CurrencyStrengthExecutionInfo.mqh>

/**
 * 監視足で実際に評価した条件と値を保持する。停止位置で未評価と未達を区別する。
 */
struct ZigZagElliotMonitorEntryDetails {
    /** 詳細表示用の最初の未達理由。空なら今回の判定・待機状態を表示する。 */
    string reason;

    /** 事前判定で長中期の逆行1を許容した場合true。 */
    bool longMediumPullback;

    /** 安定した監視足の判定で確定した同一シグナルの回数。未評価の場合0。 */
    int signalCount;

    /** 共通戦略のシグナル条件が止まった位置。 */
    Mtf3In3JudgeStep judgeStep;

    /** 採用した分析のスプレッド（pips）。 */
    double spreadPips;

    /** 採用した監視足のGMMAトレンド判定に使ったカウント。 */
    int gmmaTrendCount;

    /** 採用した監視足のGMMAクロス判定に使ったカウント。 */
    int gmmaCrossCount;

    /**
     * 未評価状態で生成する。
     */
    ZigZagElliotMonitorEntryDetails() {
        this.reset();
    }

    /**
     * 前回の評価結果を破棄する。
     */
    void reset() {
        this.reason = "";
        this.longMediumPullback = false;
        this.signalCount = 0;
        this.judgeStep = MTF3IN3_JUDGE_NOT_EVALUATED;
        this.spreadPips = 0.0;
        this.gmmaTrendCount = 0;
        this.gmmaCrossCount = 0;
    }

    /**
     * 元分析前に、対象M5の中短期順位を確認し、M5監視では長中期の方向一致も求める。
     * 順位方向が一致すれば候補方向は一意になる。
     */
    bool checkStrength(const CurrencyStrengthExecutionInfo &fromInfo) {
        this.reason = "";
        this.longMediumPullback = false;
        if (_Period == PERIOD_M5) {
            if (!fromInfo.isExactM5Bar()) {
                this.reason = "対象M5の長中期・中短期順位が未取得・不正";

                return false;
            }

            if (!fromInfo.isDirectionAligned(true) && !fromInfo.isDirectionAligned(false)) {
                this.reason = "長中期・中短期の方向不一致または同順位";

                return false;
            }

            return true;
        }

        if (!fromInfo.isExactMediumShortM5Bar()) {
            this.reason = "対象M5の通貨順位が未取得・不正";

            return false;
        }

        if (!fromInfo.isMediumShortDirectionAligned(true) && !fromInfo.isMediumShortDirectionAligned(false)) {
            this.reason = "中短期順位差0";

            return false;
        }

        return true;
    }

    /**
     * 同じ足の安定した戦略結果から、到達した条件の値だけをコピーする。
     *
     * @param fromAdopted 戦略が実際に採用した元または補正分析。未採用ならNULL。
     * @param fromStep 共通戦略の停止位置。
     * @param fromDirectionMatched 通貨強弱の候補方向と監視足の方向が一致する場合true。
     */
    void capture(ElliotAll *fromAdopted, const Mtf3In3JudgeStep fromStep,
            const bool fromDirectionMatched) {
        if (fromAdopted == NULL) {
            this.judgeStep = MTF3IN3_JUDGE_NOT_EVALUATED;
            this.reason = "方向・補正未採用";
            return;
        }

        this.judgeStep = fromStep;
        if (this.spreadEvaluated()) {
            this.spreadPips = fromAdopted.todayRate.spread;
        }

        if (this.gmmaTrendEvaluated()) {
            this.gmmaTrendCount = fromAdopted.elliotCurrent.oscillator.gmmaTrendCount;
        }

        if (this.gmmaCrossEvaluated()) {
            this.gmmaCrossCount = fromAdopted.elliotCurrent.oscillator.gmmaCrossCount;
        }

        if (fromStep == MTF3IN3_JUDGE_NOT_EVALUATED && !fromDirectionMatched) {
            this.reason = "強弱と" + MonitorFrame::label() + "方向が逆";
            return;
        }

        this.reason = this.getJudgeReason();
    }

    /**
     * スプレッドの条件に到達したか返す。
     */
    bool spreadEvaluated() const {
        return this.judgeStep >= MTF3IN3_JUDGE_SPREAD;
    }

    /**
     * スプレッドを判定して通過したか返す。
     */
    bool spreadMatched() const {
        return this.judgeStep > MTF3IN3_JUDGE_SPREAD;
    }

    /**
     * 監視足 ZigZagの条件に到達したか返す。
     */
    bool zigZagEvaluated() const {
        return this.judgeStep >= MTF3IN3_JUDGE_ZIGZAG;
    }

    /**
     * 監視足 ZigZagを判定して通過したか返す。
     */
    bool zigZagMatched() const {
        return this.judgeStep > MTF3IN3_JUDGE_ZIGZAG;
    }

    /**
     * 監視足 GMMAトレンドの条件に到達したか返す。
     */
    bool gmmaTrendEvaluated() const {
        return this.judgeStep >= MTF3IN3_JUDGE_GMMA_TREND;
    }

    /**
     * 監視足 GMMAトレンドを判定して通過したか返す。
     */
    bool gmmaTrendMatched() const {
        return this.judgeStep > MTF3IN3_JUDGE_GMMA_TREND;
    }

    /**
     * 監視足 GMMAクロスの条件に到達したか返す。
     */
    bool gmmaCrossEvaluated() const {
        return this.judgeStep >= MTF3IN3_JUDGE_GMMA_CROSS;
    }

    /**
     * 監視足 GMMAクロスを判定して通過したか返す。
     */
    bool gmmaCrossMatched() const {
        return this.judgeStep > MTF3IN3_JUDGE_GMMA_CROSS;
    }

private:
    /**
     * 監視足で最初に未達となったシグナル条件の表示名を返す。
     */
    string getJudgeReason() const {
        switch (this.judgeStep) {
            case MTF3IN3_JUDGE_SPREAD:
                return "スプレッド超過";
            case MTF3IN3_JUDGE_WAVE_DIRECTION:
                return MonitorFrame::label() + "波方向不一致";
            case MTF3IN3_JUDGE_ANALYSIS_DIRECTION:
            case MTF3IN3_JUDGE_DIRECTION_ALIGNMENT:
                return "時間足の方向不一致";
            case MTF3IN3_JUDGE_ZIGZAG:
                return MonitorFrame::label() + " ZigZag追加中";
            case MTF3IN3_JUDGE_WAVE:
                return "D1方向・" + MonitorFrame::waves() + "波動未達";
            case MTF3IN3_JUDGE_GMMA_TREND:
                return MonitorFrame::label() + " GMMAトレンド未達";
            case MTF3IN3_JUDGE_GMMA_CROSS:
                return MonitorFrame::label() + " GMMAクロス未達";
            case MTF3IN3_JUDGE_EMA200:
                return "H1 EMA200方向未達・取得不可";
            case MTF3IN3_JUDGE_NOT_EVALUATED:
                return MonitorFrame::label() + "判定未実行";
            default:
                return "";
        }
    }
};

#endif // MSTNG_ZIGZAG_ELLIOT_MONITOR_ENTRY_DETAILS_MQH

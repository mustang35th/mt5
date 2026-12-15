//+------------------------------------------------------------------+
//|                                   ZigZagElliotTesterProgress.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_TESTER_PROGRESS_MQH
#define MSTNG_ZIGZAG_ELLIOT_TESTER_PROGRESS_MQH

#include <Arrays\ArrayLong.mqh>
#include <Mstng\Util\TimeUtil.mqh>

/**
 * テスターの実時間に基づく進捗ログと、この実行で保存した一意なAlert件数を管理する。
 * DB照会・分析・タイマー登録を行わず、呼び出し元から受け取った状態だけを表示する。
 */
class ZigZagElliotTesterProgress {
public:
    /**
     * 通常チャートでは出力しない初期状態を作る。
     */
    ZigZagElliotTesterProgress() {
        this.reset(false, 0, 0, false);
    }

    /**
     * 再初期化時に実時間・出力状態・保存件数をリセットする。
     */
    void reset(const bool fromEnabled, const ulong fromTick, const datetime fromSaveStart,
            const bool fromSaveEnabled) {
        this.enabled = fromEnabled;
        this.startTick = fromTick;
        this.lastLogTick = fromTick;
        this.saveStart = fromSaveStart;
        this.saveEnabled = fromSaveEnabled;
        this.lastState = "";
        this.entryCount = 0;
        this.savedIds.Clear();
    }

    /**
     * 保存成功後のAlert IDを記録する。重複確認だけの成功は再加算しない。
     *
     * @return 新規IDの保持に失敗した場合false。
     */
    bool recordSavedAlert(const long fromAlertId, const bool fromIsEntry) {
        if (!this.enabled || !this.saveEnabled || fromAlertId <= 0
                || this.savedIds.SearchLinear(fromAlertId) >= 0) {
            return true;
        }

        if (!this.savedIds.Add(fromAlertId)) {
            return false;
        }

        if (fromIsEntry) {
            this.entryCount++;
        }

        return true;
    }

    /**
     * 履歴準備や分析終了理由を優先し、判定済みの足だけ順位状態を確認する。
     */
    static bool needsRankStatus(const string fromReason, const bool fromWarmingUp,
            const bool fromStrengthEnabled, const bool fromFilterEnabled) {
        return !fromWarmingUp && fromReason == "" && fromStrengthEnabled && fromFilterEnabled;
    }

    /**
     * 確認対象の順位が未取得なら進捗に理由を添える。足の処理状態は変更しない。
     */
    static string resolveReason(const string fromReason, const bool fromRanksMissing) {
        if (fromRanksMissing) {
            return "通貨強弱未取得・対象時刻不一致（当該足は判定済み）";
        }

        return fromReason;
    }

    /**
     * 初回・状態変更・実時間60秒経過時だけ1行のログを返す。
     * 処理日時や準備率の変化だけでは間隔を短縮しない。
     *
     * @param fromReason 空文字列は通常進行。それ以外はデータ待ちの理由。
     * @return 今回出力しない場合は空文字列。
     */
    string update(const ulong fromTick, const datetime fromCurrentTime,
            const datetime fromCompletedBarTime, const bool fromWarmingUp,
            const string fromReason, const string fromWarmUpDetails) {
        if (!this.enabled) {
            return "";
        }

        string state = this.resolvePhase(fromCurrentTime, fromWarmingUp, fromReason);
        if (!this.shouldReport(fromTick, state)) {
            return "";
        }

        this.lastState = state;
        this.lastLogTick = fromTick;

        string message = this.buildProgressText(state, fromTick, fromCurrentTime, fromCompletedBarTime);
        if (fromWarmingUp) {
            message += " | " + fromWarmUpDetails;
        }

        return message + this.buildSaveText();
    }

private:
    /** テスターの通常版で有効な場合true。 */
    bool enabled;

    /** 初期化時の実経過ミリ秒。 */
    ulong startTick;

    /** 最終出力時の実経過ミリ秒。 */
    ulong lastLogTick;

    /** 保存対象の開始日時。0は制限なし。 */
    datetime saveStart;

    /** Alert DB保存の設定。 */
    bool saveEnabled;

    /** 最後に出力した段階と待機理由。 */
    string lastState;

    /** 今回の初期化以降に保存成功を確認したAlert ID。 */
    CArrayLong savedIds;

    /** 保存成功した一意なENTRYの件数。 */
    int entryCount;

    /**
     * 履歴準備を優先し、準備完了後だけ待機理由を出力状態に含める。
     */
    string resolvePhase(const datetime fromCurrentTime, const bool fromWarmingUp, const string fromReason) {
        string phase = "検証期間";
        if (fromWarmingUp) {
            phase = "履歴準備中";
        } else if (this.saveStart > 0 && fromCurrentTime < this.saveStart) {
            phase = "保存開始前の分析";
        }

        if (!fromWarmingUp && fromReason != "") {
            phase += " / データ待ち: " + fromReason;
        }

        return phase;
    }

    /**
     * 状態変更と実時間の巻き戻しは即時、同じ状態は60秒ごとに通知する。
     */
    bool shouldReport(const ulong fromTick, const string fromState) {
        return fromState != this.lastState || fromTick < this.lastLogTick
            || fromTick - this.lastLogTick >= 60000;
    }

    /**
     * テスター内のサーバー日時と起動後の実経過時間を整形する。
     */
    string buildProgressText(const string fromState, const ulong fromTick,
            const datetime fromCurrentTime, const datetime fromCompletedBarTime) {
        ulong elapsedSeconds = 0;
        if (fromTick >= this.startTick) {
            elapsedSeconds = (fromTick - this.startTick) / 1000;
        }

        return "[進捗] " + fromState + " | 処理日時=" + this.timeText(fromCurrentTime)
            + " SRV | 最終処理済=" + this.timeText(fromCompletedBarTime) + " SRV"
            + StringFormat(" | 実経過=%I64u:%02d:%02d", elapsedSeconds / 3600,
                (int)(elapsedSeconds % 3600 / 60), (int)(elapsedSeconds % 60));
    }

    /**
     * 保存開始日時と保存成功件数、または保存無効の表示を返す。
     */
    string buildSaveText() {
        if (!this.saveEnabled) {
            return " | DB保存=OFF";
        }

        string saveStartText = "制限なし";
        if (this.saveStart > 0) {
            saveStartText = this.timeText(this.saveStart) + " SRV";
        }

        return " | 保存開始=" + saveStartText
            + StringFormat(" | 保存Alert=%d | 保存ENTRY=%d", this.savedIds.Total(), this.entryCount);
    }

    /**
     * 時刻未取得を1970年として表示しない。
     */
    string timeText(const datetime fromTime) {
        if (fromTime <= 0) {
            return "未取得";
        }

        return TimeUtil::formatYyyymmddhhmiss(fromTime);
    }
};

#endif

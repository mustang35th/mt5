//+------------------------------------------------------------------+
//|                                          ElliotPanelControls.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PANEL_CONTROLS_MQH
#define MSTNG_ELLIOT_PANEL_CONTROLS_MQH

#include <Mstng\Draw\Panel\ElliotPanelCorrectionFilter.mqh>
#include <Mstng\Draw\Panel\ElliotPanelData.mqh>

/**
 * パネル内で完結する操作と、保存履歴側へ渡す移動操作を区別する。
 */
enum ENUM_ELLIOT_PANEL_ACTION {
    ELLIOT_PANEL_ACTION_NONE,
    ELLIOT_PANEL_ACTION_HANDLED,
    ELLIOT_PANEL_ACTION_PREVIOUS,
    ELLIOT_PANEL_ACTION_NEXT,
    ELLIOT_PANEL_ACTION_CLOSED,
    ELLIOT_PANEL_ACTION_ALTERNATE,
    ELLIOT_PANEL_ACTION_UNCHANGED
};

/**
 * 現在パネルで表示する分析結果。保存観測の補正選択とは独立する。
 */
enum ENUM_ELLIOT_PANEL_ANALYSIS_MODE {
    ELLIOT_PANEL_ANALYSIS_CURRENT,
    ELLIOT_PANEL_ANALYSIS_ORIGINAL,
    ELLIOT_PANEL_ANALYSIS_CORRECTED
};

/**
 * 波動パネルの選択状態とボタン操作を管理する。
 * 描画やチャート操作は呼び出し側で行い、履歴移動は操作結果として返す。
 */
class ElliotPanelControls {
public:
    /** 表示中の場合true。 */
    bool visible;

    /** 通常版の自動復帰秒数。0は復帰なし、-1はボタン対象外。 */
    int autoReturnSeconds;

    /** 保存アラートの表示対象を変更できる場合true。 */
    bool alertFilterEnabled;

    /** 保存アラートの表示を停止している場合true。 */
    bool alertHidden;

    /** 全件表示を使わないM1の場合true。 */
    bool alertEntryFixed;

    /** 同じ足の保存アラート件数。-1は保存波動への切替、0はボタンなし。 */
    int alertSourceCount;

    /** 保存アラートをENTRY成立分に絞る場合true。 */
    bool alertEntryOnly;

    /** 通常版で幅の切り替えを許可する。 */
    bool widthSwitch;

    /** 波動・親波・統計の表示項目を絞る。 */
    bool compact;

    /** 詳細を展開する場合true。 */
    bool expanded;

    /** 行番号ではなく時間足で保持する選択状態。 */
    int selectedTimeFrame;

    /** 保存データを表示する場合true。 */
    bool savedMode;

    /** 保存観測の補正後を選択している場合true。 */
    bool savedCorrected;

    /** 保存観測の下位足をM5まで展開する。詳細の開閉とは独立する。 */
    bool savedToM5;

    /** 保存観測の移動条件。前後移動とローソク足の再選択では維持する。 */
    int savedFilterIndex;

    /** 保存観測の見出しに移動条件の選択肢を表示中の場合true。 */
    bool savedFilterOpen;

    /** 最新、判定時の元、判定時の補正後のいずれか。 */
    ENUM_ELLIOT_PANEL_ANALYSIS_MODE liveAnalysisMode;

    /** 初期は開き、現在・保存の切替時にも維持する統計の開閉状態。 */
    bool statisticsExpanded;

    /** 統計欄のH1・H4選択。一覧の時間足選択とは独立する。 */
    ENUM_TIMEFRAMES statisticsTimeFrame;

    /** 副次波の親番号。-1は全体、1・3・5は親番号別。 */
    int statisticsParent;

    /**
     * 現在表示・一覧・H1全体の統計を初期値とする。
     */
    ElliotPanelControls() {
        this.visible = true;
        this.autoReturnSeconds = -1;
        this.alertFilterEnabled = false;
        this.alertHidden = false;
        this.alertEntryFixed = false;
        this.alertSourceCount = 0;
        this.alertEntryOnly = false;
        this.widthSwitch = false;
        this.compact = false;
        this.expanded = false;
        this.selectedTimeFrame = PERIOD_M5;
        this.savedMode = false;
        this.savedCorrected = false;
        this.savedToM5 = false;
        this.savedFilterIndex = 0;
        this.savedFilterOpen = false;
        this.liveAnalysisMode = ELLIOT_PANEL_ANALYSIS_CURRENT;
        this.statisticsExpanded = true;
        this.statisticsTimeFrame = PERIOD_H1;
        this.statisticsParent = -1;
    }

    /**
     * 「元」「補正後」の手動選択中だけ最新への復帰操作を有効にする。
     */
    bool isManualComparison() const {
        return this.liveAnalysisMode != ELLIOT_PANEL_ANALYSIS_CURRENT;
    }

    /**
     * 自動表示と手動の補正後は表示値が同じでも、自動復帰の対象が異なる。
     */
    bool selectLiveMode(const ENUM_ELLIOT_PANEL_ANALYSIS_MODE fromMode) {
        if (this.liveAnalysisMode == fromMode) {
            return false;
        }

        this.liveAnalysisMode = fromMode;

        return true;
    }

    /**
     * 保存観測の初期選択と手動切替を反映し、表示が変わる場合だけtrueを返す。
     */
    bool selectSavedCorrection(const bool fromCorrected) {
        if (this.savedCorrected == fromCorrected) {
            return false;
        }

        this.savedCorrected = fromCorrected;

        return true;
    }

    /**
     * 保存パネルでは取得済みの補正のうち、表示していない側だけを選択できる。
     */
    bool canSelectSavedCorrection(const bool fromCorrected, const bool fromAvailable) const {
        return this.savedMode && fromAvailable && this.savedCorrected != fromCorrected;
    }

    /**
     * 現在パネルでは比較可能な時だけ手動選択でき、手動選択中だけ最新へ戻れる。
     */
    bool canSelectLiveMode(const ENUM_ELLIOT_PANEL_ANALYSIS_MODE fromMode, const bool fromAvailable) const {
        if (this.savedMode) {
            return false;
        }

        if (fromMode == ELLIOT_PANEL_ANALYSIS_CURRENT) {
            return this.isManualComparison();
        }

        return fromAvailable;
    }

    /**
     * 保存表示を開始する。前後移動中は展開状態と移動条件を保持する。
     */
    void showSaved(const ElliotPanelData &fromData) {
        if (!this.savedMode) {
            this.savedToM5 = false;
            this.expanded = true;
        }
        if (!fromData.allowLive || fromData.savedAlertId > 0) {
            this.savedFilterIndex = 0;
        }

        this.savedFilterOpen = false;
        this.selectSavedCorrection(false);
        this.savedMode = true;
        this.visible = true;
    }

    /**
     * 現在表示へ戻り、保存観測の移動条件と比較選択を初期化する。
     */
    void showLive() {
        this.savedMode = false;
        this.savedFilterIndex = 0;
        this.savedFilterOpen = false;
        this.selectLiveMode(ELLIOT_PANEL_ANALYSIS_CURRENT);
        this.visible = true;
    }

    /**
     * 上位足で開いた保存観測だけ、チャート足までの行数を返す。
     * 比較や統計に使う元データは7行のまま維持する。
     */
    int savedChartRows(const ElliotPanelData &fromData) const {
        if (!this.savedMode || !fromData.allowLive || fromData.savedAlertId != 0
                || fromData.observationPeriod <= PERIOD_M5 || fromData.rowCount != 7) {
            return fromData.rowCount;
        }

        for (int i = 0; i < fromData.rowCount; i++) {
            if (fromData.frames[i].timeFrame == fromData.observationPeriod) {
                return i + 1;
            }
        }

        return fromData.rowCount;
    }

    /**
     * 現在の一覧と詳細で選択できる行数を返す。
     */
    int visibleRows(const ElliotPanelData &fromData) const {
        if (this.savedToM5) {
            return fromData.rowCount;
        }

        return this.savedChartRows(fromData);
    }

    /**
     * 保存観測の前後移動条件を返す。0は全件、-1は補正成功、正数は補正対象足。
     */
    int getSavedCorrectionFilter() {
        return ElliotPanelCorrectionFilter::valueAt(this.savedFilterIndex);
    }

    /**
     * 接頭辞を除いたボタン名で状態を更新する。
     *
     * @param fromRedraw 操作後にパネルの再描画が必要な場合true。
     * @return ボタン以外はNONEを返し、呼び出し側で時間足の行選択を判定する。
     */
    ENUM_ELLIOT_PANEL_ACTION onButton(const string fromKey, const int fromPanelWidth,
            const ElliotPanelData &fromSavedData, const bool fromHasSavedComparison,
            const bool fromSavedAvailable, const bool fromLiveEnabled, const bool fromLiveAvailable,
            bool &fromRedraw) {
        fromRedraw = false;
        bool filterWasOpen = this.savedFilterOpen;
        ENUM_ELLIOT_PANEL_ACTION action = this.handleSavedFilter(fromKey, fromPanelWidth,
            fromHasSavedComparison, fromRedraw);
        if (action != ELLIOT_PANEL_ACTION_NONE) {
            return action;
        }

        action = this.handleDisplayMode(fromKey, fromSavedData, fromRedraw);
        if (action != ELLIOT_PANEL_ACTION_NONE) {
            return action;
        }

        action = this.handleSavedComparison(fromKey, fromHasSavedComparison, fromSavedAvailable, fromRedraw);
        if (action == ELLIOT_PANEL_ACTION_NONE) {
            action = this.handleLiveComparison(fromKey, fromLiveEnabled, fromLiveAvailable, fromRedraw);
        }

        if (action != ELLIOT_PANEL_ACTION_NONE) {
            // 同じ選択でも移動条件のメニューを閉じた時は見出しを戻す。
            fromRedraw = fromRedraw || filterWasOpen;
            if (!fromRedraw) {
                return ELLIOT_PANEL_ACTION_UNCHANGED;
            }

            return action;
        }

        action = this.handleStatistics(fromKey, fromRedraw);
        if (action != ELLIOT_PANEL_ACTION_NONE) {
            return action;
        }

        return this.handleNavigation(fromKey, fromSavedData);
    }

private:

    /**
     * 保存フィルターの選択と、他の操作に移る際のメニュー閉鎖を先に処理する。
     */
    ENUM_ELLIOT_PANEL_ACTION handleSavedFilter(const string fromKey,
            const int fromPanelWidth, const bool fromHasSavedComparison, bool &fromRedraw) {
        if (fromHasSavedComparison && fromKey == "SavedFilter") {
            if (ElliotPanelCorrectionFilter::isCompact(fromPanelWidth)) {
                this.savedFilterIndex = (this.savedFilterIndex + 1) % ElliotPanelCorrectionFilter::count();
            } else {
                this.savedFilterOpen = !this.savedFilterOpen;
            }
            fromRedraw = true;

            return ELLIOT_PANEL_ACTION_HANDLED;
        }

        if (this.savedFilterOpen) {
            this.savedFilterOpen = false;
            if (fromHasSavedComparison) {
                for (int i = 0; i < ElliotPanelCorrectionFilter::count(); i++) {
                    if (fromKey == "SavedFilterOption" + IntegerToString(i)) {
                        this.savedFilterIndex = i;
                        fromRedraw = true;

                        return ELLIOT_PANEL_ACTION_HANDLED;
                    }
                }
            }
        }

        return ELLIOT_PANEL_ACTION_NONE;
    }

    /**
     * 閉じる・現在への復帰・代替表示・詳細の開閉を処理する。
     */
    ENUM_ELLIOT_PANEL_ACTION handleDisplayMode(const string fromKey,
            const ElliotPanelData &fromSavedData, bool &fromRedraw) {
        if (fromKey == "AutoReturn" && this.autoReturnSeconds >= 0 && (this.savedMode || this.isManualComparison())) {
            if (this.autoReturnSeconds == 60) {
                this.autoReturnSeconds = 120;
            } else if (this.autoReturnSeconds == 120) {
                this.autoReturnSeconds = 300;
            } else if (this.autoReturnSeconds == 300) {
                this.autoReturnSeconds = 0;
            } else {
                this.autoReturnSeconds = 60;
            }

            fromRedraw = true;

            return ELLIOT_PANEL_ACTION_HANDLED;
        }

        if (fromKey == "SavedSource" && this.savedMode && this.alertSourceCount != 0) {
            return ELLIOT_PANEL_ACTION_ALTERNATE;
        }

        if (fromKey == "AlertFilter" && this.alertFilterEnabled) {
            if (this.alertHidden) {
                this.alertHidden = false;
                this.alertEntryOnly = true;
            } else if (this.alertEntryOnly && !this.alertEntryFixed) {
                this.alertEntryOnly = false;
            } else {
                this.alertHidden = true;
            }

            if (this.savedMode && fromSavedData.savedAlertId > 0) {
                this.showLive();
            }

            fromRedraw = true;

            return ELLIOT_PANEL_ACTION_HANDLED;
        }

        if (fromKey == "Close") {
            this.selectLiveMode(ELLIOT_PANEL_ANALYSIS_CURRENT);
            this.visible = false;

            return ELLIOT_PANEL_ACTION_CLOSED;
        }

        if (fromKey == "Live") {
            if (this.savedMode && !fromSavedData.allowLive) {
                if (fromSavedData.alternateLabel != "") {
                    return ELLIOT_PANEL_ACTION_ALTERNATE;
                }

                return ELLIOT_PANEL_ACTION_HANDLED;
            }

            this.showLive();
            fromRedraw = true;

            return ELLIOT_PANEL_ACTION_HANDLED;
        }

        if (fromKey == "SavedRows" && this.savedChartRows(fromSavedData) < fromSavedData.rowCount) {
            this.savedToM5 = !this.savedToM5;
            fromRedraw = true;

            return ELLIOT_PANEL_ACTION_HANDLED;
        }

        if (fromKey == "Width" && this.widthSwitch) {
            this.compact = !this.compact;
            fromRedraw = true;

            return ELLIOT_PANEL_ACTION_HANDLED;
        }

        if (fromKey == "Expand") {
            this.expanded = !this.expanded;
            fromRedraw = true;

            return ELLIOT_PANEL_ACTION_HANDLED;
        }

        return ELLIOT_PANEL_ACTION_NONE;
    }

    /**
     * 保存データの補正前後を切り替える。
     */
    ENUM_ELLIOT_PANEL_ACTION handleSavedComparison(const string fromKey,
            const bool fromHasSavedComparison, const bool fromSavedAvailable, bool &fromRedraw) {
        if (fromKey != "SavedOriginal" && fromKey != "SavedComparison") {
            return ELLIOT_PANEL_ACTION_NONE;
        }

        bool corrected = fromKey == "SavedComparison";
        if (fromHasSavedComparison && this.canSelectSavedCorrection(corrected, fromSavedAvailable)) {
            fromRedraw = this.selectSavedCorrection(corrected);
        }

        return ELLIOT_PANEL_ACTION_HANDLED;
    }

    /**
     * 現在パネルの最新・元分析・補正後を切り替える。
     */
    ENUM_ELLIOT_PANEL_ACTION handleLiveComparison(const string fromKey,
            const bool fromLiveEnabled, const bool fromLiveAvailable, bool &fromRedraw) {
        ENUM_ELLIOT_PANEL_ANALYSIS_MODE mode = ELLIOT_PANEL_ANALYSIS_CURRENT;
        if (fromKey == "ComparisonOriginal") {
            mode = ELLIOT_PANEL_ANALYSIS_ORIGINAL;
        } else if (fromKey == "ComparisonCorrected") {
            mode = ELLIOT_PANEL_ANALYSIS_CORRECTED;
        } else if (fromKey != "ComparisonLatest") {
            return ELLIOT_PANEL_ACTION_NONE;
        }

        if (fromLiveEnabled && this.canSelectLiveMode(mode, fromLiveAvailable)) {
            fromRedraw = this.selectLiveMode(mode);
        }

        return ELLIOT_PANEL_ACTION_HANDLED;
    }

    /**
     * 値幅統計の開閉・時間足・親波選択を処理する。
     */
    ENUM_ELLIOT_PANEL_ACTION handleStatistics(const string fromKey,
            bool &fromRedraw) {
        if (fromKey == "StatisticsToggle") {
            this.statisticsExpanded = !this.statisticsExpanded;
            fromRedraw = true;

            return ELLIOT_PANEL_ACTION_HANDLED;
        }

        if (fromKey == "StatisticsFrameH1"
                || fromKey == "StatisticsFrameH4") {
            this.statisticsTimeFrame = PERIOD_H1;
            if (fromKey == "StatisticsFrameH4") {
                this.statisticsTimeFrame = PERIOD_H4;
            }

            fromRedraw = true;

            return ELLIOT_PANEL_ACTION_HANDLED;
        }

        int statisticsParents[] = {-1, 1, 3, 5};
        for (int i = 0; i < 4; i++) {
            if (fromKey == "StatisticsParent" + IntegerToString(i)) {
                this.statisticsParent = statisticsParents[i];
                fromRedraw = true;

                return ELLIOT_PANEL_ACTION_HANDLED;
            }
        }

        return ELLIOT_PANEL_ACTION_NONE;
    }

    /**
     * 保存データで移動可能な場合だけ前後の移動要求を返す。
     */
    ENUM_ELLIOT_PANEL_ACTION handleNavigation(const string fromKey,
            const ElliotPanelData &fromSavedData) {
        if (fromKey == "Previous" || fromKey == "Next") {
            if (this.savedMode && fromKey == "Previous" && fromSavedData.canPrevious) {
                return ELLIOT_PANEL_ACTION_PREVIOUS;
            }

            if (this.savedMode && fromKey == "Next" && fromSavedData.canNext) {
                return ELLIOT_PANEL_ACTION_NEXT;
            }

            return ELLIOT_PANEL_ACTION_HANDLED;
        }

        return ELLIOT_PANEL_ACTION_NONE;
    }
};

#endif // MSTNG_ELLIOT_PANEL_CONTROLS_MQH

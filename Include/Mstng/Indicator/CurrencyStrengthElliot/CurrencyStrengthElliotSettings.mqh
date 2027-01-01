//+------------------------------------------------------------------+
//|                               CurrencyStrengthElliotSettings.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_ELLIOT_SETTINGS_MQH
#define MSTNG_CURRENCY_STRENGTH_ELLIOT_SETTINGS_MQH

#include <Mstng\Indicator\CurrencyStrengthElliot\CurrencyStrengthElliotContext.mqh>

/**
 * 表示設定の保存と復元。
 */
class CurrencyStrengthElliotSettings {
public:
    /**
     * Controllerが所有するオブジェクトを参照する。
     */
    void bind(CurrencyStrengthElliotContext &fromState) {
        this.state = GetPointer(fromState);
    }

    /**
     * 初回描画前に、ユーザーが操作した候補一覧の表示設定を復元する。
     * 未保存・不正な保存値・テスターでは既定値を維持する。
     */
    void loadEntryDisplaySettings() {
        if (Util::isStrategyTester() || state.drawEntryCandidateList == NULL) {
            return;
        }

        int settings = 0;
        if (!CurrencyStrengthDisplaySettings::load(getEntryDisplaySettingsKey(), 0, 63, settings)
                || (settings & 7) > 3) {
            return;
        }

        state.drawEntryCandidateList.restoreDisplaySettings(settings);
        state.drawEntryCandidateList.setContinuationMode((settings & 16) != 0);
        state.readyHighlightRequested = (settings & 32) != 0;
    }

    /**
     * ユーザー操作後の表示設定を端末へ保存する。
     * 取得待ちによる一時的な強調OFFは使わず、ユーザーの要求値を保持する。
     * 通常更新・終了処理では呼び出さず、同じ保存値なら書き込みを省く。
     */
    void saveEntryDisplaySettings() {
        if (Util::isStrategyTester() || state.drawEntryCandidateList == NULL) {
            return;
        }

        int settings = state.drawEntryCandidateList.getFilterSettings();
        if (state.readyHighlightRequested) {
            settings |= 32;
        }

        if (state.drawEntryCandidateList.isContinuationMode()) {
            settings += 16;
        }

        CurrencyStrengthDisplaySettings::save(getEntryDisplaySettingsKey(), settings, state.logger,
            __FUNCTION__, "entry candidate display settings save failed. error=%d");
    }

    /**
     * 初回描画前にスコアの開閉状態を復元する。
     * 未保存・不正値・テスターでは初期の展開状態を維持する。
     */
    void loadScoreDisplaySettings() {
        if (Util::isStrategyTester() || state.drawList == NULL) {
            return;
        }

        int settings = 0;
        if (!CurrencyStrengthDisplaySettings::load(getScoreDisplaySettingsKey(), 0, 1, settings)) {
            return;
        }

        state.drawList.setCollapsed(settings == 1);
    }

    /**
     * 見出しクリックで変更した開閉状態だけを保存する。
     * 通常更新・取得失敗・終了処理からは書き込まない。
     */
    void saveScoreDisplaySettings() {
        if (Util::isStrategyTester() || state.drawList == NULL) {
            return;
        }

        int settings = 0;
        if (state.drawList.isCollapsed()) {
            settings = 1;
        }

        CurrencyStrengthDisplaySettings::save(getScoreDisplaySettingsKey(), settings, state.logger,
            __FUNCTION__, "currency strength score display settings save failed. error=%d");
    }

    /**
     * 初回描画前にソート列・方向を復元する。
     * 未保存・不正値・テスターではinput指定列の降順を維持する。
     */
    void loadScoreSortSettings() {
        if (Util::isStrategyTester() || state.drawList == NULL) {
            return;
        }

        int settings = 0;
        if (!CurrencyStrengthDisplaySettings::load(getScoreSortSettingsKey(), 4, 29, settings)) {
            return;
        }

        state.drawList.setSortSelection(settings / 2, settings % 2 == 1);
    }

    /**
     * 列見出しクリックで変更したソート列・方向を保存する。
     * 開閉状態とは分離し、通常更新・取得失敗・終了処理からは書き込まない。
     */
    void saveScoreSortSettings() {
        if (Util::isStrategyTester() || state.drawList == NULL) {
            return;
        }

        int settings = state.drawList.getSortColumn() * 2;
        if (state.drawList.isSortAscending()) {
            settings++;
        }

        CurrencyStrengthDisplaySettings::save(getScoreSortSettingsKey(), settings, state.logger,
            __FUNCTION__, "currency strength score sort settings save failed. error=%d");
    }

    /**
     * 通常チャートで保存済みの日足値幅一覧の表示設定を復元する。
     */
    void loadDailyRangeDisplaySettings() {
        if (Util::isStrategyTester() || state.drawDailyRangeList == NULL) {
            return;
        }

        int settings = 0;
        if (!CurrencyStrengthDisplaySettings::load(getDailyRangeDisplaySettingsKey(), 0, 7, settings)) {
            return;
        }

        state.drawDailyRangeList.setCollapsed((settings & 1) != 0);
        state.drawDailyRangeList.setSortByJpy((settings & 2) != 0);
        state.drawDailyRangeList.setAverageMode((settings & 4) != 0);
    }

    /**
     * 日足値幅一覧のユーザー操作による開閉・並び順・当日/平均モードを保存する。
     * ページ移動だけで設定値が変わらない場合は保存しない。
     */
    void saveDailyRangeDisplaySettings() {
        if (Util::isStrategyTester() || state.drawDailyRangeList == NULL) {
            return;
        }

        int settings = 0;
        if (state.drawDailyRangeList.isCollapsed()) {
            settings += 1;
        }

        if (state.drawDailyRangeList.isSortByJpy()) {
            settings += 2;
        }

        if (state.drawDailyRangeList.isAverageMode()) {
            settings += 4;
        }

        CurrencyStrengthDisplaySettings::save(getDailyRangeDisplaySettingsKey(), settings, state.logger,
            __FUNCTION__, "currency strength daily range display settings save failed. error=%d");
    }

    /**
     * 通常チャートの経済指標パネルの表示設定を復元する。
     */
    void loadEconomicCalendarDisplaySettings() {
        if (Util::isStrategyTester() || state.drawEconomicCalendarSchedule == NULL) {
            return;
        }

        int settings = 0;
        if (!CurrencyStrengthDisplaySettings::load(getEconomicCalendarDisplaySettingsKey(), 0, 7, settings)) {
            return;
        }

        state.drawEconomicCalendarSchedule.setCollapsed((settings & 1) != 0);
        state.drawEconomicCalendarSchedule.setIncludeModerate((settings & 2) != 0);
        // 祝日OFFを保存するため、従来の保存値0～3は祝日ONとして復元する。
        state.drawEconomicCalendarSchedule.setIncludeHolidays((settings & 4) == 0);
    }

    /**
     * 経済指標パネルの開閉・重要度・祝日設定が変わった場合だけ保存する。
     */
    void saveEconomicCalendarDisplaySettings() {
        if (Util::isStrategyTester() || state.drawEconomicCalendarSchedule == NULL) {
            return;
        }

        int settings = 0;
        if (state.drawEconomicCalendarSchedule.isCollapsed()) {
            settings += 1;
        }

        if (state.drawEconomicCalendarSchedule.isIncludeModerate()) {
            settings += 2;
        }

        if (!state.drawEconomicCalendarSchedule.isIncludeHolidays()) {
            settings += 4;
        }

        CurrencyStrengthDisplaySettings::save(getEconomicCalendarDisplaySettingsKey(), settings, state.logger,
            __FUNCTION__, "economic calendar display settings save failed. error=%d");
    }

private:
    /** イベント間で共有する状態とリソース。 */
    CurrencyStrengthElliotContext *state;

    /**
     * チャートと計算方式ごとの表示設定保存キーを取得する。
     * 銘柄・時間足の変更後も同じチャートの設定を引き継ぐ。
     *
     * @return 端末グローバル変数名。同一チャート・同一計算方式では共通。
     */
    string getEntryDisplaySettingsKey() {
        return CurrencyStrengthDisplaySettings::key("Mstng.CSE.Ui.v3.", (int)state.config.voteWeightMode);
    }

    /**
     * スコア開閉専用の保存キーを取得する。候補一覧の設定とは分離する。
     *
     * @return チャートIDと計算方式で区別した端末グローバル変数名。
     */
    string getScoreDisplaySettingsKey() {
        return CurrencyStrengthDisplaySettings::key("Mstng.CSE.ScoreUi.v1.", (int)state.config.voteWeightMode);
    }

    /**
     * スコアのソート列・方向専用の保存キーを取得する。
     *
     * @return チャートIDと計算方式で区別した端末グローバル変数名。
     */
    string getScoreSortSettingsKey() {
        return CurrencyStrengthDisplaySettings::key("Mstng.CSE.ScoreSort.v1.", (int)state.config.voteWeightMode);
    }

    /**
     * 日足値幅一覧だけの開閉・並び順設定キーを取得する。
     *
     * @return チャートと計算方式ごとに独立した保存キー。
     */
    string getDailyRangeDisplaySettingsKey() {
        return CurrencyStrengthDisplaySettings::key("Mstng.CSE.RangeUi.v1.", (int)state.config.voteWeightMode);
    }

    /**
     * 経済指標パネルの開閉・重要度・祝日設定の保存キーを取得する。
     *
     * @return チャートと計算方式ごとの保存キー。
     */
    string getEconomicCalendarDisplaySettingsKey() {
        return CurrencyStrengthDisplaySettings::key("Mstng.CSE.CalendarUi.v1.", (int)state.config.voteWeightMode);
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_ELLIOT_SETTINGS_MQH

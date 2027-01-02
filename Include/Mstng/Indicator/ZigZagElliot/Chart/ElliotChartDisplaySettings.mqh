//+------------------------------------------------------------------+
//|                                   ElliotChartDisplaySettings.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_ELLIOT_CHART_DISPLAY_SETTINGS_MQH
#define MSTNG_ZZE_ELLIOT_CHART_DISPLAY_SETTINGS_MQH

#include <Mstng\Draw\Info\DrawZigZagElliotInfoLayout.mqh>
#include <Mstng\Draw\Strength\CurrencyStrengthDisplaySettings.mqh>
#include <Mstng\Draw\Summary\DrawElliotButtons.mqh>
#include <Mstng\Draw\Wave\ElliotDrawOptions.mqh>
#include <Mstng\Draw\Wave\ElliotParentDisplayRange.mqh>
#include <Mstng\Indicator\ZigZagElliot\Panel\ElliotPanelDisplayState.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * チャートの描画設定と操作ボタンで同じ右余白を使用する。
 */
class ElliotChartDisplaySettings {
public:
    /** 右側情報欄に共用するチャート右端からの余白。 */
    int infoRightDistance;

    /** 波動ラベルを表示する上位時間足数。 */
    int elliotHigherTimeFrameDisplayCount;

    /** 現在足・上位足の副次波に各時間足の親波情報を添える場合true。 */
    bool elliotParentInfoVisible;

    /** 親情報を表示する波動の範囲。 */
    ElliotParentDisplayRange elliotParentDisplayRange;

    /**
     * 初回設定前の表示条件を用意する。
     */
    ElliotChartDisplaySettings() {
        this.elliotHigherTimeFrameDisplayCount = 2;
        this.elliotParentInfoVisible = false;
        this.elliotParentDisplayRange = ELLIOT_PARENT_LATEST_POINT;
        this.infoRightDistance = DrawZigZagElliotInfoLayout::getMinimumRightDistance();
    }

    /**
     * チャート単位で情報欄の幅を復元する。未設定・不正値・テスターでは狭い表示から開始する。
     */
    static void restoreInfoWidth() {
        int width = 0;
        bool standard = !Util::isStrategyTester()
            && CurrencyStrengthDisplaySettings::load(infoWidthKey(), 240, 280, width) && width == 280;
        DrawZigZagElliotInfoLayout::configure(!standard);
    }

    /**
     * 端末に保存した復帰秒数を読み込む。テスターと未設定・不正値では60秒から開始する。
     */
    static int loadAutoReturnSeconds() {
        int seconds = 0;
        if (!Util::isStrategyTester()
                && CurrencyStrengthDisplaySettings::load(panelKey("AutoReturn"), 0, 300, seconds)
                && (seconds == 0 || seconds == 60 || seconds == 120 || seconds == 300)) {
            return seconds;
        }

        return 60;
    }

    /**
     * 保存アラートの表示を復元する。0は非表示、1はENTRY、2は全件。
     * テスターと未設定のチャートはENTRYから開始する。
     */
    static int loadAlertMode() {
        int mode = 0;
        if (!Util::isStrategyTester()
                && CurrencyStrengthDisplaySettings::load(panelKey("AlertMode"), 0, 2, mode)) {
            return mode;
        }

        return 1;
    }

    /**
     * 保存アラートの絞り込みを復元する。M1の強制条件は読込側で独立して適用する。
     */
    static bool loadAlertEntryOnly() {
        return loadAlertMode() != 2;
    }

    /**
     * 変更したボタンの状態だけを保存し、テスターの操作は端末へ書き込まない。
     */
    static void savePanelOption(const string fromOption, const int fromValue, Logger &fromLogger) {
        if (!Util::isStrategyTester()) {
            CurrencyStrengthDisplaySettings::save(panelKey(fromOption), fromValue, fromLogger,
                __FUNCTION__, "panel option save failed error=%d");
        }
    }

    /**
     * 波動パネルの幅とは独立して右側情報欄の幅を切り替える。
     */
    void toggleInfoWidth(Logger &fromLogger) {
        DrawZigZagElliotInfoLayout::configure(!DrawZigZagElliotInfoLayout::isCompact());
        if (!Util::isStrategyTester()) {
            CurrencyStrengthDisplaySettings::save(infoWidthKey(), DrawZigZagElliotInfoLayout::getWidth(),
                fromLogger, __FUNCTION__, "info width save failed error=%d");
        }
    }

    /**
     * 上位足と親波の表示条件を保持し、右余白の下限を適用する。
     */
    void initialize(const int fromElliotHigherTimeFrameDisplayCount, const int fromInfoRightDistance,
            const bool fromParentInfoVisible, const ElliotParentDisplayRange fromParentDisplayRange) {
        this.elliotHigherTimeFrameDisplayCount =
            fromElliotHigherTimeFrameDisplayCount;
        this.infoRightDistance = fromInfoRightDistance;
        if (this.infoRightDistance < DrawZigZagElliotInfoLayout::getMinimumRightDistance()) {
            this.infoRightDistance = DrawZigZagElliotInfoLayout::getMinimumRightDistance();
        }

        this.elliotParentInfoVisible = fromParentInfoVisible;
        this.elliotParentDisplayRange = fromParentDisplayRange;
    }

    /**
     * 分析後とチャート操作後の両方で、描画直前の表示状態から設定を組み立てる。
     */
    void buildDrawOptions(ElliotDrawOptions &fromOptions, ElliotPanelDisplayState &fromPanel,
            const bool fromClampVertical, const bool fromEntryBackgroundEnabled) {
        fromOptions.infoVisible = fromPanel.shouldDrawTable();
        fromOptions.clampVertical = fromClampVertical;
        fromOptions.simpleInfo = fromPanel.isElliotInfoSimple();
        fromOptions.higherTimeFrameCount = this.elliotHigherTimeFrameDisplayCount;
        fromOptions.drawBackground = !fromEntryBackgroundEnabled;
        fromOptions.parentInfoVisible = this.elliotParentInfoVisible;
        fromOptions.parentDisplayRange = this.elliotParentDisplayRange;
    }

    /**
     * 表示設定と上下FITの初期状態を操作ボタンへ反映する。
     */
    void initializeButtons(DrawElliotButtons &fromButtons, ElliotPanelDisplayState &fromPanel, bool fromFit) {
        fromButtons.createElliotInfoButton(this.infoRightDistance, fromPanel.isElliotInfoVisible());
        fromButtons.createElliotInfoModeButton(this.infoRightDistance, fromPanel.isElliotInfoSimple());
        fromButtons.createElliotVerticalFitButton(
            this.infoRightDistance, fromFit);
        fromButtons.createWaveRedrawButton(this.infoRightDistance);
        fromButtons.createInfoWidthButton(this.infoRightDistance);
    }

private:
    /**
     * 時間足の変更後も同じチャート内で選択を引き継ぐ。
     */
    static string panelKey(const string fromOption) {
        return "Mstng.ZZE." + fromOption + "." + IntegerToString(ChartID());
    }

    /**
     * 時間足を変更しても同一チャートでは同じ設定を使用する。
     */
    static string infoWidthKey() {
        return "Mstng.ZigZagElliot.InfoWidth." + IntegerToString(ChartID());
    }
};

#endif // MSTNG_ZZE_ELLIOT_CHART_DISPLAY_SETTINGS_MQH

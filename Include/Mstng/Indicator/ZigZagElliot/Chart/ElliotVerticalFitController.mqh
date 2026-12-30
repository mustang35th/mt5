//+------------------------------------------------------------------+
//|                                  ElliotVerticalFitController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_ZIGZAG_ELLIOT_VERTICAL_FIT_CONTROLLER_MQH
#define MSTNG_INDICATOR_ZIGZAG_ELLIOT_VERTICAL_FIT_CONTROLLER_MQH

#include <Mstng\Common\DrawSyncPolicy.mqh>
#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Draw\Cache\DrawChartActivity.mqh>
#include <Mstng\Draw\Cache\DrawChartViewCache.mqh>
#include <Mstng\Draw\Chart\DrawElliotVerticalFit.mqh>
#include <Mstng\Draw\Chart\ElliotFitChartRange.mqh>
#include <Mstng\Draw\Summary\DrawElliotButtons.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * Elliott上下FITの初回適用・表示範囲の更新・ボタン同期を管理する。
 * 価格軸の計算と復元はDrawElliotVerticalFit、全体の再描画は呼び出し側が行う。
 */
class ElliotVerticalFitController {
public:
    /**
     * 価格軸を変更せずに初期化する。
     */
    ElliotVerticalFitController() {
        this.fit = NULL;
        this.initialPending = true;
        this.analysisFitChecked = false;
        this.idleRevision = -1;
        this.idleTick = 0;
        this.stableChecks = 0;
    }

    /**
     * 解放時に価格軸を復元する。
     */
    ~ElliotVerticalFitController() {
        this.destroy();
    }

    /**
     * ラベル表示対象の上位足数を設定し、最初の分析成功を待つ。
     */
    bool initialize(const int fromHigherTimeFrameDisplayCount) {
        this.destroy();
        this.initialPending = true;
        this.fit = new DrawElliotVerticalFit(this.isLabelClampMode(), fromHigherTimeFrameDisplayCount);

        return this.fit != NULL;
    }

    /**
     * ボタンに反映する上下FITの現在状態を返す。
     */
    bool isEnabled() {
        return this.fit != NULL && this.fit.isEnabled();
    }

    /**
     * ビジュアルテスターで上下FITが有効な場合にラベルを画面内へ収める。
     */
    bool isLabelClampEnabled() {
        return this.isLabelClampMode() && this.isEnabled();
    }

    /**
     * 新規分析では波動の範囲を再計算し、画面と足の高安値が同じ間は上下限の照合を省く。
     * 初回適用を継続し、再利用中の表示条件と価格履歴の有効期限は描画側で確認する。
     * @param fromReused 価格と履歴が一致する通常分析の再利用時にtrue。
     */
    void updateAfterAnalysis(ElliotAll *fromElliotAll, DrawElliotButtons &fromButtons, Logger &fromLogger,
            const bool fromReused = false) {
        if (this.fit == NULL || fromElliotAll == NULL) {
            return;
        }

        bool live = !Util::isStrategyTester();
        bool verified = live && this.analysisFitChecked && this.fit.hasUnchangedView()
            && fromElliotAll.elliotCurrent != NULL && this.verifiedBar > 0
            && this.verifiedBar == fromElliotAll.elliotCurrent.currentOhlcBarTime;
        bool sameBar = verified
            && this.verifiedHigh == fromElliotAll.elliotCurrent.currentOhlcInfo.high
            && this.verifiedLow == fromElliotAll.elliotCurrent.currentOhlcInfo.low;
        // 同じ足の高安更新では極値を計算し直し、照合済みの固定価格軸だけを共有する。
        bool reusePrice = verified && this.canShareView(GetTickCount64());
        if (reusePrice) {
            DrawWorkload::recordCheck(fitViewReuse);
        }

        // 新しい分析では画面が同じでも波動の極値を再計算する。
        this.fit.update(fromElliotAll, !fromReused || !sameBar, fromReused, reusePrice);
        this.analysisFitChecked = live && this.fit.hasUnchangedView() && fromElliotAll.elliotCurrent != NULL;
        // 分析が続いて待機処理に入らない間も、実際に画面を再照合した回だけ安定回数に含める。
        bool resetChecks = !this.analysisFitChecked || !sameBar || this.idleRevision != DrawChartViewCache::getViewRevision()
            || GetTickCount64() < this.idleTick;
        this.recordStableCheck(resetChecks, !reusePrice);

        if (this.analysisFitChecked) {
            this.verifiedBar = fromElliotAll.elliotCurrent.currentOhlcBarTime;
            this.verifiedHigh = fromElliotAll.elliotCurrent.currentOhlcInfo.high;
            this.verifiedLow = fromElliotAll.elliotCurrent.currentOhlcInfo.low;
            if (!reusePrice) {
                this.idleRevision = DrawChartViewCache::getViewRevision();
                this.idleTick = GetTickCount64();
            }
        }

        this.applyInitialVerticalFit(fromElliotAll, fromButtons, fromLogger);
    }

    /**
     * 価格履歴の再計算を上下FITへ伝える。
     */
    void invalidateRates() {
        this.analysisFitChecked = false;
        this.idleRevision = -1;
        this.stableChecks = 0;
        if (this.fit != NULL) {
            this.fit.invalidateRates();
        }
    }

    /**
     * タイマー待機中は初回適用を優先し、適用済みなら表示範囲の変更を確認する。
     *
     * @return 全体を再描画する場合true。
     */
    bool updateIdle(ElliotAll *fromElliotAll, DrawElliotButtons &fromButtons, Logger &fromLogger) {
        if (this.applyInitialVerticalFit(fromElliotAll, fromButtons, fromLogger)) {
            return true;
        }

        if (!this.isEnabled() || fromElliotAll == NULL) {
            return false;
        }

        // 画面変更・履歴再取得を優先し、変更通知のない通常チャートだけ補完確認を間引く。
        if (!Util::isStrategyTester()) {
            long revision = DrawChartViewCache::getViewRevision();
            ulong now = GetTickCount64();
            bool unchanged = this.fit.hasUnchangedView();
            if (this.idleRevision != revision || !unchanged || now < this.idleTick) {
                this.stableChecks = 0;
            }

            if (this.canShareView(now)) {
                if (this.analysisFitChecked) {
                    DrawWorkload::recordCheck(fitSharedChecks);
                }

                DrawWorkload::recordCheck(fitIdleSkipped);

                return false;
            }

            this.idleRevision = revision;
            this.idleTick = now;
        }

        DrawWorkload::recordCheck(fitIdleChecked);
        bool changed = this.updateView(fromElliotAll);
        if (changed) {
            DrawWorkload::recordCheck(fitIdleChanged);
        }

        this.recordStableCheck(changed, !changed && this.fit.hasUnchangedView());

        return changed;
    }

    /**
     * 表示範囲変更時は初回適用を行わず、既存の上下FITだけを更新する。
     */
    bool updateView(ElliotAll *fromElliotAll) {
        return this.fit != NULL && fromElliotAll != NULL && this.fit.update(fromElliotAll, false);
    }

    /**
     * ボタンの押下状態と上下FITが異なる場合だけ切り替える。
     *
     * @return 切り替えに成功し全体の再描画が必要な場合true。
     */
    bool syncVerticalFitButtonState(ElliotAll *fromElliotAll,
            DrawElliotButtons &fromButtons, Logger &fromLogger) {
        if (this.fit == NULL || fromElliotAll == NULL) {
            return false;
        }

        bool buttonState = false;
        if (!this.readButtonState(fromButtons, fromLogger, __FUNCTION__, buttonState)) {
            return false;
        }

        bool fitState = this.fit.isEnabled();

        if (buttonState == fitState) {
            return false;
        }

        fromLogger.info(
            __FUNCTION__,
            StringFormat(
                "buttonState=%s fitState=%s",
                (string)buttonState,
                (string)fitState
            )
        );

        return this.toggleVerticalFit(fromElliotAll, fromButtons, fromLogger);
    }

    /**
     * 変更前の価格軸を復元して描画用インスタンスを解放する。
     */
    void destroy() {
        ElliotFitChartRange::clear();
        this.analysisFitChecked = false;
        this.idleRevision = -1;
        if (this.fit != NULL) {
            this.fit.restore();
            delete this.fit;
            this.fit = NULL;
        }
    }

private:
    /** このチャートの価格軸調整を担当する描画用インスタンス。 */
    DrawElliotVerticalFit *fit;

    /** 初回の分析成功後に上下FITを適用するまでtrue。 */
    bool initialPending;

    /** 分析後の更新で価格範囲と固定モードを正常照合済みの場合true。 */
    bool analysisFitChecked;

    /** 上下限を確認した分析足の開始時刻。 */
    long verifiedBar;

    /** 確認済みの分析足の高値。 */
    double verifiedHigh;

    /** 確認済みの分析足の安値。 */
    double verifiedLow;

    /** 分析時と待機時で共有する画面変更の通し番号。 */
    long idleRevision;

    /** 分析時と待機時で共有する表示範囲の最終確認時刻（ミリ秒）。 */
    ulong idleTick;

    /** 画面変更のない連続確認回数。 */
    int stableChecks;

    /**
     * 表示範囲が変われば安定回数を戻し、実際に照合した回だけ加算する。
     */
    void recordStableCheck(const bool fromReset, const bool fromChecked) {
        if (fromReset) {
            this.stableChecks = 0;
        } else if (fromChecked && this.stableChecks < DrawSyncPolicy::idleFitCheckLimit()) {
            this.stableChecks++;
        }
    }

    /**
     * 画面変更または定期確認期限まで、直近の上下限確認を共有する。
     * 再利用した場合は確認時刻を進めない。
     */
    bool canShareView(ulong fromNow) {
        return this.idleRevision == DrawChartViewCache::getViewRevision()
            && !DrawSyncPolicy::idleFitDue(fromNow, this.idleTick, this.fit.hasUnchangedView(),
                this.stableChecks, DrawChartActivity::minimized(), DrawChartActivity::behind());
    }

    /**
     * ビジュアルテスターでは価格軸の固定を避けてラベル位置を補正する。
     */
    bool isLabelClampMode() {
        return Util::isStrategyTester() && MQLInfoInteger(MQL_VISUAL_MODE);
    }

    /**
     * 初回の分析成功後に上下FITを有効化し、準備中なら次回も試行する。
     */
    bool applyInitialVerticalFit(ElliotAll *fromElliotAll,
            DrawElliotButtons &fromButtons, Logger &fromLogger) {
        if (!this.initialPending
                || this.fit == NULL
                || fromElliotAll == NULL
                || !fromElliotAll.isAnalysisSucceeded) {
            return false;
        }

        // 価格取得の失敗・復帰は取得側で記録し、再試行の待機中はログを重ねない。
        if (!this.fit.isEnabled() && !this.fit.enable(fromElliotAll)) {
            return false;
        }

        this.initialPending = false;
        fromButtons.updateElliotVerticalFitButton(this.isEnabled());

        return true;
    }

    /**
     * ボタンが存在し、押下状態を取得できた場合だけ結果を返す。
     *
     * @param fromMethod 読取失敗を記録する呼び出し元のメソッド名
     * @param fromButtonState 取得した押下状態
     */
    bool readButtonState(DrawElliotButtons &fromButtons, Logger &fromLogger,
            const string fromMethod, bool &fromButtonState) {
        string objectName = fromButtons.getElliotVerticalFitButtonName();
        if (ObjectFind(0, objectName) < 0) {
            return false;
        }

        long buttonStateValue = 0;
        ResetLastError();
        if (!ObjectGetInteger(
                0,
                objectName,
                OBJPROP_STATE,
                0,
                buttonStateValue)) {
            fromLogger.error(
                fromMethod,
                StringFormat(
                    "ObjectGetInteger OBJPROP_STATE failed. error=%d",
                    GetLastError()
                )
            );

            return false;
        }

        fromButtonState = (bool)buttonStateValue;

        return true;
    }

    /**
     * ボタン操作で上下FITを切り替え、失敗時も実際の状態をボタンへ反映する。
     */
    bool toggleVerticalFit(ElliotAll *fromElliotAll,
            DrawElliotButtons &fromButtons, Logger &fromLogger) {
        if (this.fit.isEnabled()) {
            if (!this.fit.restore()) {
                fromLogger.error(
                    __FUNCTION__,
                    "Elliott vertical fit restore failed"
                );
                fromButtons.updateElliotVerticalFitButton(this.isEnabled());

                return false;
            }

            ElliotFitChartRange::clear();
        } else {
            this.fit.invalidateRates();
            if (!this.fit.enable(fromElliotAll)) {
                // 上限外の価格待ちは次の更新で自動的に有効化する。
                if (ElliotFitChartRange::isPending()) {
                    this.initialPending = true;
                    fromButtons.updateElliotVerticalFitButton(false);

                    return false;
                }

                fromLogger.error(
                    __FUNCTION__,
                    "Elliott vertical fit enable failed"
                );
                fromButtons.updateElliotVerticalFitButton(this.isEnabled());

                return false;
            }
        }

        fromButtons.updateElliotVerticalFitButton(this.isEnabled());
        fromLogger.info(
            __FUNCTION__,
            StringFormat(
                "enabled=%s labelClampMode=%s",
                (string)this.fit.isEnabled(),
                (string)this.isLabelClampMode()
            )
        );

        return true;
    }
};

#endif // MSTNG_INDICATOR_ZIGZAG_ELLIOT_VERTICAL_FIT_CONTROLLER_MQH

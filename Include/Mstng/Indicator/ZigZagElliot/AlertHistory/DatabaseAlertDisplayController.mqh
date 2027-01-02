//+------------------------------------------------------------------+
//|                               DatabaseAlertDisplayController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_ALERT_DISPLAY_CONTROLLER_MQH
#define MSTNG_DATABASE_ALERT_DISPLAY_CONTROLLER_MQH

#include <Mstng\Common\AlertDisplayTiming.mqh>
#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Database\Query\ZigZagElliotAlertHistoryReader.mqh>
#include <Mstng\Draw\Alert\DrawZigZagElliotAlertMarkers.mqh>
#include <Mstng\Draw\Alert\ElliotAlertObjectName.mqh>
#include <Mstng\Draw\Chart\DrawChartRedrawBatch.mqh>
#include <Mstng\Draw\Observation\M5ObservationBarSelection.mqh>
#include <Mstng\Draw\Observation\M5ObservationSelectionLine.mqh>
#include <Mstng\Draw\Observation\M5ObservationSelectionTime.mqh>
#include <Mstng\Draw\Panel\DrawElliotPanel.mqh>
#include <Mstng\Indicator\ZigZagElliot\AlertHistory\DatabaseAlertMarkerLoader.mqh>
#include <Mstng\Indicator\ZigZagElliot\AlertHistory\DatabaseAlertMarkerUpdater.mqh>
#include <Mstng\Indicator\ZigZagElliot\AlertHistory\DatabaseAlertPanel.mqh>
#include <Mstng\Indicator\ZigZagElliot\AlertHistory\DatabaseAlertReaderSession.mqh>
#include <Mstng\Indicator\ZigZagElliot\AlertHistory\DatabaseAlertReadState.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotObjectCleanup.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Display\M5ObservationDisplayRange.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Indicator\ZigZagElliotAlertHistory\ZigZagElliotAlertHistoryConfig.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 通常版M1・M5・M15・H1の保存アラート表示を管理する。分析・判定・DB書込は行わない。
 * 新バー・表示条件・可視範囲の変化に応じて一覧を更新し、選択時だけ詳細を読む。
 */
class DatabaseAlertDisplayController {
public:
    /**
     * 未接続・未読込の状態を初期化する。
     */
    DatabaseAlertDisplayController() {
        this.drawer = NULL;
        this.panel = NULL;
        this.objectPrefix = "";
        this.entryVerticalLineEnabled = false;
        this.sourceBar = 0;
        this.observationsEnabled = false;
        this.viewBar = 0;
        this.viewStart = 0;
        this.viewEnd = 0;
    }

    /**
     * 自分の表示と読取接続を解放する。
     */
    ~DatabaseAlertDisplayController() {
        this.selectionLine.sync(this.objectPrefix, this.marketContext.timeFrame, 0);
        this.selectionTime.sync(this.objectPrefix, 0);
        this.closeReader();

        if (this.drawer != NULL) {
            this.drawer.clear();
            delete this.drawer;
            this.drawer = NULL;
        }
    }

    /**
     * 単独稼働の初回表示時、または全インスタンス終了後に旧世代のDB描画を回収する。
     * 一覧取得に失敗した場合は削除せず、複数表示中は他の稼働中表示を保護する。
     *
     * @param fromActiveInstance 稼働中の表示イベントから呼ぶ場合true。終了処理ではfalse。
     * @param fromKeepPrefix 保護する現在のインスタンスの接頭辞。
     * @return 回収完了または他インスタンス保護の場合true。準備中・取得失敗・削除失敗はfalse。
     */
    static bool cleanupOrphanedObjects(const bool fromActiveInstance, const string fromKeepPrefix = "") {
        return ZigZagElliotObjectCleanup::clearOrphanedAlerts(fromActiveInstance, fromKeepPrefix);
    }

    /**
     * 旧世代の回収から保護する、自分のDB描画の接頭辞を返す。
     */
    string getObjectPrefix() {
        return this.objectPrefix;
    }

    /**
     * 検索条件だけを確認する。ウォームアップ前にDBや履歴を要求しない。
     */
    bool initialize(MarketContext &fromMarketContext, ZigZagElliotConfig &fromConfig) {
        this.closeReader();
        this.marketContext = fromMarketContext;
        this.markerReadState.configureSlot(fromMarketContext.symbolName, (int)fromMarketContext.timeFrame);
        this.entryVerticalLineEnabled = fromConfig.entryVerticalLineEnabled;

        this.logger.setLevel(LOG_INFO);
        this.logger.setMarketContext(this.marketContext);

        string error = "";
        if (!this.search.configureSearch(this.marketContext.timeFrame, fromConfig, error)) {
            this.reportError(error);

            return false;
        }

        this.search.config.firstYear = fromConfig.alertFirstYear;
        this.session.pinnedYear = -1;
        this.session.rangeYear = -1;
        this.objectPrefix = ElliotAlertObjectName::DB_PREFIX + IntegerToString((long)GetMicrosecondCount()) + "-";
        this.drawer = new DrawZigZagElliotAlertMarkers(ChartID(), this.objectPrefix);

        return this.drawer != NULL;
    }

    /**
     * 保存詳細の共通パネルを接続する。所有権は受け取らない。
     */
    void setPanel(DrawElliotPanel *fromPanel, const bool fromObservations = false) {
        this.panel = fromPanel;
        this.observationsEnabled = fromObservations;
    }

    /**
     * 前の条件の印が読込失敗時にも残らないよう、表示用の配列を空にしてから再取得する。
     */
    void setEntryOnly(const bool fromEntryOnly) {
        if (this.marketContext.timeFrame == PERIOD_M1 || this.search.config.entryOnly == fromEntryOnly) {
            return;
        }

        this.search.config.entryOnly = fromEntryOnly;
        this.viewBar = 0;
        this.markerReadState.restartFilteredRead();
        ArrayFree(this.markers);
        if (this.drawer != NULL) {
            this.drawer.clear();
        }

        this.syncSelection();
    }

    /**
     * 自分の選択線・時刻の削除を復旧し、保存ENTRY線の削除を描画側へ伝える。
     */
    void noticeEntryDeletion(const string fromName) {
        if (this.selectionLine.noticeDeletion(this.objectPrefix, fromName)
                || this.selectionTime.noticeDeletion(this.objectPrefix, fromName)) {
            this.syncSelection();
        }

        if (this.drawer != NULL && this.entryVerticalLineEnabled
                && StringFind(fromName, this.objectPrefix + ElliotAlertObjectName::ENTRY) == 0) {
            this.drawer.noticeEntryDeletion(fromName);
        }
    }

    /**
     * 通常チャートの保存アラート読込を予約する。即時処理が必要な場合はfalseを返す。
     */
    bool deferUpdate(const datetime fromBarTime, const datetime fromKnownTime, const string fromSourceServer) {
        return this.markerReadState.requestUpdate(fromBarTime, fromKnownTime, fromSourceServer, GetTickCount64());
    }

    /**
     * 今回のタイマーで読み込む足を取り出す。
     */
    datetime takePendingBar(const ulong fromNow, const bool fromBusy) {
        return this.markerReadState.takePendingBar(fromNow, fromBusy);
    }

    /**
     * パネル上のクリックを除き、対象チャートの足開始時刻を返す。
     */
    datetime clickedBar(const int fromX, const int fromY) {
        if (this.panel == NULL || this.panel.containsPoint(fromX, fromY)) {
            return 0;
        }

        return M5ObservationBarSelection::clickedBar(this.marketContext.timeFrame, fromX, fromY);
    }

    /**
     * 可視範囲内で指定足に保存された最後の有効なアラートを開く。
     */
    bool showBar(const datetime fromBar = 0) {
        datetime bar = fromBar;
        if (bar == 0) {
            bar = this.sourceBar;
        }

        int latest = -1;
        if (this.panel == NULL || bar <= 0 || this.savedPanel.countAt(this.markers, bar, latest) == 0) {
            return false;
        }

        return this.showMarker(latest);
    }

    /**
     * 手動移動・表示切替・画面変更に合わせて選択線と同じ足の切替ボタンを更新する。
     */
    void syncSelection(const datetime fromClickedBar = 0) {
        if (this.panel == NULL) {
            return;
        }

        datetime selected = 0;
        int count = 0;
        if (this.panel.isVisible() && this.panel.isSavedAlertMode()) {
            selected = this.panel.getSavedTime();
            this.sourceBar = selected;
            if (this.observationsEnabled) {
                count = -1;
            }
        } else if (this.panel.isVisible() && this.panel.isSavedObservationMode()) {
            datetime saved = this.panel.getSavedTime();
            if (fromClickedBar > 0) {
                this.sourceBar = fromClickedBar;
            } else if (this.marketContext.timeFrame != PERIOD_M1 || this.sourceBar < saved
                    || this.sourceBar >= saved + PeriodSeconds(PERIOD_M5)) {
                this.sourceBar = saved;
            }

            int latest = -1;
            count = this.savedPanel.countAt(this.markers, this.sourceBar, latest);
        } else {
            this.sourceBar = 0;
        }

        this.panel.setAlertSource(count);
        bool moved = this.selectionLine.sync(this.objectPrefix, this.marketContext.timeFrame, selected);
        bool placed = this.selectionTime.sync(this.objectPrefix, this.selectionLine.getDrawnBar());
        if (moved || placed) {
            DrawChartRedrawBatch::request(0);
        }
    }

    /**
     * 表示中の保存ラベル・縦線をクリックした場合、保存時の分析を表示する。
     * 通常ラベル・縦線に統合された場合も、同じ足の保存値を選ぶ。
     */
    bool onObjectClick(const string fromName) {
        if (this.panel == NULL) {
            return false;
        }

        int index = this.savedPanel.findClickedMarkerIndex(this.markers, this.marketContext.timeFrame,
            fromName, this.objectPrefix);
        if (index < 0) {
            return false;
        }

        // 詳細読込に失敗しても対象マーカーのクリックは処理済みにする。
        this.showMarker(index);

        return true;
    }

    /**
     * 可視範囲内で読み取った保存アラートの前後へ移動する。
     */
    bool navigatePanel(const int fromDirection) {
        if (this.panel == NULL) {
            return false;
        }

        int targetIndex = this.savedPanel.findNavigationTarget(this.markers, this.panel.getSavedAlertId(), fromDirection);

        return targetIndex >= 0 && this.showMarker(targetIndex);
    }

    /**
     * 準備済み表示足バーで一覧の末尾を更新する。同じバーの重複読込は行わない。
     * 実行モード・接続先・既知の判定時刻を、Run自動選択より先に絞り込む。
     */
    void update(const datetime fromBarTime, const datetime fromKnownTime, const string fromSourceServer,
            AlertDisplayTiming *fromTiming = NULL) {
        if (!this.prepareMarkerRead(fromBarTime, fromKnownTime, fromSourceServer, fromTiming)) {
            return;
        }

        // 前回の足から読込範囲を決め、失敗時も同じ足では再読込しない。
        ulong nowTick = GetTickCount64();
        datetime refreshTime = this.getMarkerRefreshTime(nowTick);
        datetime previousKnownTime = this.markerReadState.beginRead(fromBarTime, fromKnownTime, fromSourceServer);

        AlertMarkerReadRequest request;
        DatabaseAlertMarkerLoader::buildMarkerReadRequest(this.marketContext, this.search, this.markerReadState,
            refreshTime, previousKnownTime, request);

        request.startTime = this.viewStart;
        request.endTime = this.viewEnd;
        AlertMarkerReadResult result;
        if (DatabaseAlertMarkerLoader::load(this.session, this.search.config, this.markerReadState, request,
                this.markers, result, fromTiming)) {
            this.acceptMarkerRead(result, nowTick, __FUNCTION__);
        } else {
            this.reportError(result.error);
        }

        this.drawMarkers(fromKnownTime, fromTiming, result.markersUnchanged);
    }

    /**
     * 画面の左右端が変わったときだけ保存一覧を更新する。
     */
    void redraw(const datetime fromKnownTime, AlertDisplayTiming *fromTiming = NULL,
            const bool fromSameMarkers = true) {
        datetime bar = DrawChartViewCache::barTime(this.marketContext.symbolName, this.marketContext.timeFrame, 0);
        this.updateVisible(bar, fromKnownTime, AccountInfoString(ACCOUNT_SERVER), fromTiming, true, fromSameMarkers);
    }

    /**
     * 入力日付とチャートの可視足が重なる範囲だけを対象にする。
     */
    void updateVisible(const datetime fromBar, const datetime fromKnown, const string fromServer,
            AlertDisplayTiming *fromTiming, const bool fromScroll = false, const bool fromSameMarkers = true) {
        datetime start = 0;
        datetime end = 0;
        if (!M5ObservationDisplayRange::visibleBars(this.marketContext, start, end)) {
            return;
        }

        start = MathMax(start, this.search.startTime);
        if (this.search.endTime > 0) {
            end = MathMin(end, this.search.endTime);
        }

        bool changed = start != this.viewStart || end != this.viewEnd;
        bool sameSource = fromServer != "" && fromServer == this.markerReadState.getSourceServer()
            && fromKnown >= this.markerReadState.getKnownTime() && fromBar > 0 && this.viewBar > 0;
        // 新バーの保存前に画面変更が届いても、分析後の読込予約を消費しない。
        if (fromScroll && sameSource && (fromBar > this.viewBar || (!changed && fromBar == this.viewBar))) {
            this.drawMarkers(fromKnown, fromTiming, fromSameMarkers);

            return;
        }

        if (start >= end || start > fromKnown) {
            if (this.viewBar != 0 || ArraySize(this.markers) > 0) {
                this.viewBar = 0;
                this.markerReadState.restartFilteredRead();
                ArrayFree(this.markers);
                this.drawMarkers(fromKnown, fromTiming, false);
            }

            return;
        }

        if (changed && sameSource && this.viewBar == fromBar && this.search.allRuns && !this.session.hasError()
                && this.scrollMarkers(start, end, fromTiming)) {
            this.viewStart = start;
            this.viewEnd = end;
            this.drawMarkers(fromKnown, fromTiming, false);

            return;
        }

        if (changed || this.viewBar == 0 || fromKnown < this.markerReadState.getKnownTime()) {
            this.markerReadState.restartFilteredRead();
            this.markerReadState.setResolvedRunId(0);
            ArrayFree(this.markers);
        }

        this.viewStart = start;
        this.viewEnd = end;
        this.viewBar = fromBar;
        this.update(fromBar, fromKnown, fromServer, fromTiming);
    }

    /**
     * 同じ時刻・文字・色のラベルを再利用して配置する。
     */
    void drawMarkers(const datetime fromKnownTime, AlertDisplayTiming *fromTiming,
            const bool fromSameMarkers) {
        if (this.drawer == NULL) {
            return;
        }

        if (fromKnownTime <= 0) {
            this.drawer.clear();
            return;
        }

        AlertDisplayTiming::mark(fromTiming, alertDisplayOther);
        this.drawer.draw(this.markers, Constant::PREFIX_FIXED + ElliotAlertObjectName::LIVE_TEXT, fromKnownTime,
            this.entryVerticalLineEnabled, true, fromTiming, fromSameMarkers);
        AlertDisplayTiming::mark(fromTiming, alertDisplayLabels);
        this.savedPanel.updatePanelNavigation(this.markers, this.panel);
        this.syncSelection();
        AlertDisplayTiming::mark(fromTiming, alertDisplayNavigation);
    }

    /**
     * 次の通常更新にまとめられる保存アラートの読込予約がある場合true。
     */
    bool hasPendingUpdate() {
        return this.markerReadState.hasPendingUpdate();
    }

    /**
     * 予約消化後に固定表示の前後関係を復元する必要があるか返す。
     */
    bool hasCreatedMarkers() {
        return this.drawer != NULL && this.drawer.hasCreatedMarkers();
    }

private:
    /** 現在の通貨と時間足。 */
    MarketContext marketContext;

    /** 表示用検索条件。 */
    DatabaseAlertMarkerSearch search;

    /** 一覧と詳細の読取接続と表示エラーの状態。 */
    DatabaseAlertReaderSession session;

    /** 保存ラベル描画。 */
    DrawZigZagElliotAlertMarkers *drawer;

    /** 通常表と共有する保存詳細パネル。所有しない。 */
    DrawElliotPanel *panel;

    /** 保存アラートの選択・詳細読込・パネル表示。 */
    DatabaseAlertPanel savedPanel;

    /** このインスタンスが所有するDB描画の接頭辞。 */
    string objectPrefix;

    /** DBに保存されたENTRY縦線を復元する場合true。 */
    bool entryVerticalLineEnabled;

    /** 保存ラベルのキャッシュ。 */
    ZigZagElliotAlertHistoryMarker markers[];

    /** 差分読込の可否・正常反映済みSnapshot情報・全体照合期限。 */
    DatabaseAlertReadState markerReadState;

    /** 表示用診断ログ。 */
    Logger logger;

    /** アラート選択足の黄色い縦線。 */
    M5ObservationSelectionLine selectionLine;

    /** 選択した足のJST・SVR表示。 */
    M5ObservationSelectionTime selectionTime;

    /** M1からM5観測へ移ったときも元のM1足を保持する。 */
    datetime sourceBar;

    /** 保存波動を参照できる設定の場合true。 */
    bool observationsEnabled;

    /** 最後に読み込んだチャートの最新足。 */
    datetime viewBar;

    /** 読込範囲の先頭。 */
    datetime viewStart;

    /** 読込範囲の末尾（含まない）。 */
    datetime viewEnd;

    /**
     * 同じ足での横移動は重複範囲を残し、追加された片端だけ取得する。
     * 両端の拡大、範囲の断絶、読込失敗時は通常の範囲読込に戻す。
     */
    bool scrollMarkers(const datetime fromStart, const datetime fromEnd, AlertDisplayTiming *fromTiming) {
        if (fromStart >= this.viewEnd || fromEnd <= this.viewStart
                || (fromStart < this.viewStart && fromEnd > this.viewEnd)) {
            return false;
        }

        ZigZagElliotAlertHistoryMarker edge[];
        bool prepend = fromStart < this.viewStart;
        if (prepend || fromEnd > this.viewEnd) {
            AlertMarkerReadRequest request;
            DatabaseAlertMarkerLoader::buildMarkerReadRequest(this.marketContext, this.search,
                this.markerReadState, 0, 0, request);
            request.startTime = this.viewEnd;
            request.endTime = fromEnd;
            if (prepend) {
                request.startTime = fromStart;
                request.endTime = this.viewStart;
            }

            AlertMarkerReadResult result;
            if (!DatabaseAlertMarkerLoader::load(this.session, this.search.config, this.markerReadState,
                    request, edge, result, fromTiming)) {
                return false;
            }
        }

        return DatabaseAlertMarkerUpdater::mergeVisible(this.markers, edge, fromStart, fromEnd, prepend);
    }

    /**
     * 更新対象の足か確認し、サーバー変更・時刻巻戻し時は前の表示キャッシュを破棄する。
     */
    bool prepareMarkerRead(const datetime fromBarTime, const datetime fromKnownTime, const string fromSourceServer,
            AlertDisplayTiming *fromTiming) {
        if (this.drawer == NULL) {
            return false;
        }

        this.drawer.resetCreatedMarkers();
        ENUM_DATABASE_ALERT_READ_ACTION action = this.markerReadState.prepare(fromBarTime, fromKnownTime, fromSourceServer);
        if (action == DATABASE_ALERT_READ_WAIT) {
            this.closeReader();
            ArrayFree(this.markers);
            this.drawer.clear();
            this.reportError("DBアラート表示はサーバー名・現在時刻の取得待ちです。");
            return false;
        }

        if (action == DATABASE_ALERT_READ_SKIP) {
            if (this.entryVerticalLineEnabled) {
                AlertDisplayTiming::mark(fromTiming, alertDisplayOther);
                this.drawer.removeLiveEntryDuplicates(this.marketContext.timeFrame, fromBarTime);
                AlertDisplayTiming::mark(fromTiming, alertDisplayEntry);
            }

            return false;
        }

        if (action == DATABASE_ALERT_READ_RESET) {
            this.closeReader();
            ArrayFree(this.markers);
        }

        return true;
    }

    /**
     * 前回成功時のRun・件数と比較してから、今回の差分位置と表示状態をまとめて確定する。
     */
    void acceptMarkerRead(const AlertMarkerReadResult &fromResult, const ulong fromNowTick, const string fromMethod) {
        int unavailableCount = this.markerReadState.getLastUnavailableCount();
        if (!fromResult.markersUnchanged || unavailableCount < 0) {
            unavailableCount = DatabaseAlertMarkerUpdater::countUnavailableMarkers(this.markers);
        }
        if (this.markerReadState.shouldLogRead(fromResult.resolvedRunId, unavailableCount, this.session.hasError())) {
            this.logger.info(fromMethod, StringFormat("DB alert display run=%I64d allRuns=%d frame=%s count=%d unavailable=%d mode=%s server=%s",
                fromResult.resolvedRunId, (int)this.search.allRuns, EnumToString(this.marketContext.timeFrame),
                ArraySize(this.markers), unavailableCount, this.search.sourceMode, this.markerReadState.getSourceServer()));
        }

        this.markerReadState.accept(fromResult.resolvedRunId, fromResult.maxId, fromResult.schemaVersion,
            fromResult.readStart, fromNowTick, unavailableCount);
        this.session.clearError();
    }

    /**
     * 接続と列情報を解放し、次の一覧取得を全体照合へ戻す。表示キャッシュは変更しない。
     */
    void closeReader() {
        DatabaseAlertMarkerLoader::closeReader(this.session, this.markerReadState);
    }

    /**
     * 通常は前回表示足の一つ前から読み直す。初回の定期照合を分散し、その後は10分経過で全体照合する。
     * 初回・失敗後・時計巻戻し・テスター・Run未確定では全体読込にする。
     */
    datetime getMarkerRefreshTime(const ulong fromNowTick) {
        return this.markerReadState.getRefreshTime(fromNowTick, this.search.sourceMode,
            this.search.allRuns, this.marketContext.timeFrame);
    }

    /**
     * 接続を準備し、詳細表示の成功後だけエラー状態を解除する。
     */
    bool showMarker(const int fromIndex) {
        string error = "";
        long localId = this.markers[fromIndex].alertId;
        bool connected = false;
        if (this.search.config.firstYear > 0 && this.search.sourceMode == "LIVE") {
            connected = DatabaseAlertYearReader::openDetail(this.session, this.search.config, localId, error);
            localId = DatabaseAlertYearReader::localId(localId);
        } else {
            connected = this.session.ensureReader(this.search.config, error);
        }

        if (!connected || !this.savedPanel.loadAndShow(this.markers, fromIndex, this.session.getReader(),
                this.panel, this.marketContext, error, localId)) {
            this.closeReader();
            this.reportError(error);

            return false;
        }

        this.session.clearError();

        return true;
    }

    /**
     * 同じ表示エラーを毎バー記録しない。通常の分析は止めない。
     */
    void reportError(const string fromError) {
        this.session.reportError(this.logger, __FUNCTION__, fromError);
    }
};

#endif

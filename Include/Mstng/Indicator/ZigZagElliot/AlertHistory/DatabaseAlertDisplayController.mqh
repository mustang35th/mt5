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
#include <Mstng\Draw\Panel\DrawElliotPanel.mqh>
#include <Mstng\Indicator\ZigZagElliot\AlertHistory\DatabaseAlertMarkerLoader.mqh>
#include <Mstng\Indicator\ZigZagElliot\AlertHistory\DatabaseAlertMarkerUpdater.mqh>
#include <Mstng\Indicator\ZigZagElliot\AlertHistory\DatabaseAlertPanel.mqh>
#include <Mstng\Indicator\ZigZagElliot\AlertHistory\DatabaseAlertReaderSession.mqh>
#include <Mstng\Indicator\ZigZagElliot\AlertHistory\DatabaseAlertReadState.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotObjectCleanup.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Indicator\ZigZagElliotAlertHistory\ZigZagElliotAlertHistoryConfig.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 通常版M1・M5・M15・H1の保存アラート表示を管理する。分析・判定・DB書込は行わない。
 * 準備完了後の新バーでのみ読み取り、表示変更では保存済みキャッシュを使う。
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
    }

    /**
     * 自分の表示と読取接続を解放する。
     */
    ~DatabaseAlertDisplayController() {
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
    void setPanel(DrawElliotPanel *fromPanel) {
        this.panel = fromPanel;
    }

    /**
     * 前の条件の印が読込失敗時にも残らないよう、表示用の配列を空にしてから再取得する。
     */
    void setEntryOnly(const bool fromEntryOnly) {
        if (this.marketContext.timeFrame == PERIOD_M1 || this.search.config.entryOnly == fromEntryOnly) {
            return;
        }

        this.search.config.entryOnly = fromEntryOnly;
        this.markerReadState.restartFilteredRead();
        ArrayFree(this.markers);
    }

    /**
     * この表示が所有する保存ENTRY線の削除だけを描画側へ伝える。
     */
    void noticeEntryDeletion(const string fromName) {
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
     * M1の保存ラベル・縦線をクリックした場合、保存時の分析を表示する。
     * 通常ラベル・縦線に統合された場合も、同じ足の保存値を選ぶ。
     */
    bool onObjectClick(const string fromName) {
        if (this.panel == NULL || this.marketContext.timeFrame != PERIOD_M1) {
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
     * 表示対象として読み取ったM1エントリーの前後へ移動する。
     */
    bool navigatePanel(const int fromDirection) {
        if (this.panel == NULL || this.marketContext.timeFrame != PERIOD_M1) {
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

        AlertMarkerReadResult result;
        if (DatabaseAlertMarkerLoader::load(this.session, this.search.config, this.markerReadState, request,
                this.markers, result, fromTiming)) {
            this.acceptMarkerRead(result, nowTick, __FUNCTION__);
        } else {
            this.reportError(result.error);
        }

        this.redraw(fromKnownTime, fromTiming, result.markersUnchanged);
    }

    /**
     * キャッシュだけを再配置する。通常描画と同じ時刻・文字・色のラベルは省く。
     */
    void redraw(const datetime fromKnownTime, AlertDisplayTiming *fromTiming = NULL,
            const bool fromSameMarkers = true) {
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

//+------------------------------------------------------------------+
//|                               DatabaseAlertDisplayController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_ALERT_DISPLAY_CONTROLLER_MQH
#define MSTNG_DATABASE_ALERT_DISPLAY_CONTROLLER_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Database\Query\ZigZagElliotAlertHistoryReader.mqh>
#include <Mstng\Draw\DrawChartRedrawBatch.mqh>
#include <Mstng\Draw\DrawElliotPanel.mqh>
#include <Mstng\Draw\DrawZigZagElliotAlertMarkers.mqh>
#include <Mstng\Draw\ElliotAlertObjectName.mqh>
#include <Mstng\Indicator\ZigZagElliot\DatabaseAlertPanel.mqh>
#include <Mstng\Indicator\ZigZagElliot\DatabaseAlertReadState.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotDisplaySource.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotObjectCleanup.mqh>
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
        this.readerConnected = false;
        this.drawer = NULL;
        this.panel = NULL;
        this.objectPrefix = "";
        this.entryVerticalLineEnabled = false;
        this.lastUnavailableCount = -1;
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
        this.entryVerticalLineEnabled = fromConfig.entryVerticalLineEnabled;
        this.config.databaseFileName = fromConfig.mtf3In3AlertDatabaseFileName;
        this.config.useCommonFolder = fromConfig.mtf3In3AlertDatabaseUseCommonFolder;
        this.allRuns = fromConfig.databaseAlertDisplayRunScope == DATABASE_ALERT_RUN_ALL;
        this.config.runId = fromConfig.databaseAlertDisplayRunId;
        if (this.allRuns) {
            this.config.runId = 0;
        }
        this.config.startDate = fromConfig.databaseAlertDisplayStartDate;
        this.config.endDate = fromConfig.databaseAlertDisplayEndDate;
        this.config.entryOnly = fromConfig.databaseAlertDisplayEntryOnly;
        if (this.marketContext.timeFrame == PERIOD_M1) {
            this.config.entryOnly = true;
        }

        this.logger.setLevel(LOG_INFO);
        this.logger.setMarketContext(this.marketContext);

        string error = "";
        if (!ZigZagElliotConfig::supportsDatabaseAlertDisplay(this.marketContext.timeFrame)
                || (fromConfig.databaseAlertDisplayRunScope != DATABASE_ALERT_RUN_SELECTED
                    && fromConfig.databaseAlertDisplayRunScope != DATABASE_ALERT_RUN_ALL)) {
            this.reportError("DBアラート表示の時間足・Run対象を確認してください。");
            return false;
        }

        if (!this.config.getPeriod(this.startTime, this.endTime, error)) {
            this.reportError(error);
            return false;
        }

        this.sourceMode = ZigZagElliotDisplaySource::resolveMode(false);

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
     * M1の保存ラベル・縦線をクリックした場合、保存時の分析を表示する。
     * 通常ラベル・縦線に統合された場合も、同じ足の保存値を選ぶ。
     */
    bool onObjectClick(const string fromName) {
        if (this.panel == NULL || this.marketContext.timeFrame != PERIOD_M1) {
            return false;
        }

        string key = "";
        string kind = ElliotAlertObjectName::resolveClick(fromName, this.objectPrefix, Constant::PREFIX_FIXED, key);
        if (kind == "") {
            return false;
        }

        for (int i = ArraySize(this.markers) - 1; i >= 0; i--) {
            if (this.markers[i].available && this.matchesMarker(i, kind, key)) {
                this.showMarker(i);

                return true;
            }
        }

        return false;
    }

    /**
     * 表示対象として読み取ったM1エントリーの前後へ移動する。
     */
    bool navigatePanel(const int fromDirection) {
        if (this.panel == NULL || this.marketContext.timeFrame != PERIOD_M1
                || (fromDirection != -1 && fromDirection != 1)) {
            return false;
        }

        int index = this.savedPanel.findMarkerIndex(this.markers, this.panel.getSavedAlertId());
        if (index < 0) {
            return false;
        }

        int targetIndex = this.savedPanel.findAdjacentMarkerIndex(this.markers, index, fromDirection);

        return targetIndex >= 0 && this.showMarker(targetIndex);
    }

    /**
     * 準備済み表示足バーで一覧の末尾を更新する。同じバーの重複読込は行わない。
     * 実行モード・接続先・既知の判定時刻を、Run自動選択より先に絞り込む。
     */
    void update(const datetime fromBarTime, const datetime fromKnownTime, const string fromSourceServer) {
        if (!this.prepareMarkerRead(fromBarTime, fromKnownTime, fromSourceServer)) {
            return;
        }

        // 前回の足から読込範囲を決め、失敗時も同じ足では再読込しない。
        ulong nowTick = GetTickCount64();
        datetime refreshTime = this.getMarkerRefreshTime(nowTick);
        datetime previousKnownTime = this.markerReadState.beginRead(fromBarTime, fromKnownTime, fromSourceServer);

        AlertMarkerReadResult result;
        if (this.reloadMarkers(refreshTime, previousKnownTime, result)) {
            this.acceptMarkerRead(result, nowTick, __FUNCTION__);
        }

        this.redraw(fromKnownTime);
    }

    /**
     * キャッシュだけを再配置する。通常描画と同じ時刻・文字・色のラベルは省く。
     */
    void redraw(const datetime fromKnownTime) {
        if (this.drawer == NULL) {
            return;
        }

        if (fromKnownTime <= 0) {
            this.drawer.clear();
            return;
        }

        this.drawer.draw(this.markers, Constant::PREFIX_FIXED + ElliotAlertObjectName::LIVE_TEXT, fromKnownTime,
            this.entryVerticalLineEnabled, true);
        this.savedPanel.updatePanelNavigation(this.markers, this.panel);
    }

private:
    /** 現在の通貨と時間足。 */
    MarketContext marketContext;

    /** 表示用検索条件。 */
    ZigZagElliotAlertHistoryConfig config;

    /** 一覧・詳細で再利用する読取専用接続。トランザクションは各読込内で終了する。 */
    ZigZagElliotAlertHistoryReader reader;

    /** 読取接続の確立に成功し、まだ解放していない場合true。 */
    bool readerConnected;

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

    /** 表示開始日を含む時刻。 */
    datetime startTime;

    /** 表示終了日の翌日を含まない時刻。 */
    datetime endTime;

    /** 条件に一致する全Runを毎回読み取る場合true。 */
    bool allRuns;

    /** LIVEまたはTESTER。 */
    string sourceMode;

    /** 重複ログを抑える直前のエラー。 */
    string lastError;

    /** 直前の表示値不足件数。 */
    int lastUnavailableCount;

    /** 表示用診断ログ。 */
    Logger logger;

    /**
     * ラベル・引出線はID、通常ラベルは時刻、縦線は時間足・方向・時刻で照合する。
     */
    bool matchesMarker(const int fromIndex, const string fromKind, const string fromKey) {
        if (fromKind == ElliotAlertObjectName::MARKER) {
            return fromKey == IntegerToString(this.markers[fromIndex].alertId);
        }

        if (fromKind == ElliotAlertObjectName::LIVE_TEXT) {
            return fromKey == IntegerToString((long)this.markers[fromIndex].barTime);
        }

        return fromKey == ElliotAlertObjectName::lineKey(this.marketContext.timeFrame,
            this.markers[fromIndex].side, this.markers[fromIndex].barTime);
    }

    /**
     * 更新対象の足か確認し、サーバー変更・時刻巻戻し時は前の表示キャッシュを破棄する。
     */
    bool prepareMarkerRead(const datetime fromBarTime, const datetime fromKnownTime, const string fromSourceServer) {
        if (this.drawer == NULL) {
            return false;
        }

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
                this.drawer.removeLiveEntryDuplicates(this.marketContext.timeFrame, fromBarTime);
            }

            return false;
        }

        if (action == DATABASE_ALERT_READ_RESET) {
            this.closeReader();
            ArrayFree(this.markers);
            this.lastUnavailableCount = -1;
        }

        return true;
    }

    /**
     * 今回の検索設定と前回成功時の差分情報からマーカー読込条件を組み立てる。
     * 今回の既知時刻はbeginRead後の値を使い、前回の既知時刻とは区別する。
     */
    void buildMarkerReadRequest(const datetime fromRefreshTime, const datetime fromPreviousKnownTime,
            AlertMarkerReadRequest &fromRequest) {
        fromRequest.symbol = this.marketContext.symbolName;
        fromRequest.runId = this.markerReadState.getReadRunId(this.allRuns, this.config.runId);
        fromRequest.startTime = this.startTime;
        fromRequest.endTime = this.endTime;
        fromRequest.entryOnly = this.config.entryOnly;
        fromRequest.sourceMode = this.sourceMode;
        fromRequest.sourceServer = this.markerReadState.getSourceServer();
        fromRequest.knownTime = this.markerReadState.getKnownTime();
        fromRequest.timeFrame = this.marketContext.timeFrame;
        fromRequest.allRuns = this.allRuns;
        fromRequest.refreshTime = fromRefreshTime;
        fromRequest.previousKnownTime = fromPreviousKnownTime;
        fromRequest.previousMaxId = this.markerReadState.getMaxId();
        fromRequest.previousSchemaVersion = this.markerReadState.getSchemaVersion();
    }

    /**
     * 対象Runの差分を取得し、マーカー配列への反映まで成功した場合だけtrueを返す。
     * 読取失敗時は既存表示を残す。配列の確保に失敗した場合は不完全な配列を破棄する。
     */
    bool reloadMarkers(const datetime fromRefreshTime, const datetime fromPreviousKnownTime,
            AlertMarkerReadResult &fromResult) {
        AlertMarkerReadRequest request;
        this.buildMarkerReadRequest(fromRefreshTime, fromPreviousKnownTime, request);

        ZigZagElliotAlertHistoryMarker loadedMarkers[];
        if (!this.ensureReader(fromResult.error) || !this.reader.readMarkerChanges(request, fromResult, loadedMarkers)) {
            this.closeReader();
            this.reportError(fromResult.error);

            return false;
        }

        if (!this.mergeMarkerChanges(loadedMarkers, fromResult.readStart)) {
            this.markerReadState.invalidate();
            ArrayFree(this.markers);
            this.reportError("DBアラート表示のメモリを確保できません。");

            return false;
        }

        return true;
    }

    /**
     * 反映済みの配列から表示値不足の件数を求める。
     */
    int countUnavailableMarkers() {
        int unavailableCount = 0;
        for (int i = 0; i < ArraySize(this.markers); i++) {
            if (!this.markers[i].available) {
                unavailableCount++;
            }
        }

        return unavailableCount;
    }

    /**
     * 前回成功時のRun・件数と比較してから、今回の差分位置と表示状態をまとめて確定する。
     */
    void acceptMarkerRead(const AlertMarkerReadResult &fromResult, const ulong fromNowTick, const string fromMethod) {
        int unavailableCount = this.countUnavailableMarkers();
        if (this.lastError != "" || this.markerReadState.getResolvedRunId() != fromResult.resolvedRunId
                || this.lastUnavailableCount != unavailableCount) {
            this.logger.info(fromMethod, StringFormat("DB alert display run=%I64d allRuns=%d frame=%s count=%d unavailable=%d mode=%s server=%s",
                fromResult.resolvedRunId, (int)this.allRuns, EnumToString(this.marketContext.timeFrame),
                ArraySize(this.markers), unavailableCount, this.sourceMode, this.markerReadState.getSourceServer()));
        }

        this.markerReadState.accept(fromResult.maxId, fromResult.schemaVersion, fromResult.readStart, fromNowTick);
        this.markerReadState.setResolvedRunId(fromResult.resolvedRunId);
        this.lastUnavailableCount = unavailableCount;
        this.lastError = "";
    }

    /**
     * 初回・失敗後だけ接続を開く。設定変更はinitializeで接続を解放してから反映する。
     */
    bool ensureReader(string &fromError) {
        fromError = "";
        if (this.readerConnected) {
            return true;
        }

        this.readerConnected = this.reader.open(this.config.databaseFileName, this.config.useCommonFolder, fromError);

        return this.readerConnected;
    }

    /**
     * 接続と列情報を解放し、次の一覧取得を全体照合へ戻す。表示キャッシュは変更しない。
     */
    void closeReader() {
        this.reader.close();
        this.readerConnected = false;
        this.markerReadState.invalidate();
    }

    /**
     * 通常は前回表示足から一つ前の足まで読み直す。10分経過後の更新では全体を照合する。
     * 初回・失敗後・時計巻戻し・テスター・Run未確定では全体読込にする。
     */
    datetime getMarkerRefreshTime(const ulong fromNowTick) {
        return this.markerReadState.getRefreshTime(fromNowTick, this.sourceMode,
            this.allRuns, this.marketContext.timeFrame);
    }

    /**
     * 読み直す開始時刻より前だけを保持し、同時刻以降を取得結果で置き換える。
     * 入力は時刻・ID順。M1の同一シグナル置換と直近行の削除も反映する。
     */
    bool mergeMarkerChanges(const ZigZagElliotAlertHistoryMarker &fromMarkers[], const datetime fromReadStart) {
        int retainedCount = 0;
        if (fromReadStart > 0) {
            while (retainedCount < ArraySize(this.markers)
                    && this.markers[retainedCount].barTime < fromReadStart) {
                retainedCount++;
            }
        }

        int count = ArraySize(fromMarkers);
        if (ArrayResize(this.markers, retainedCount + count) != retainedCount + count) {
            return false;
        }

        for (int i = 0; i < count; i++) {
            this.markers[retainedCount + i] = fromMarkers[i];
        }

        return true;
    }

    /**
     * 接続を準備し、詳細表示の成功後だけエラー状態を解除する。
     */
    bool showMarker(const int fromIndex) {
        string error = "";
        if (!this.ensureReader(error)
                || !this.savedPanel.loadAndShow(this.markers, fromIndex, this.reader,
                    this.panel, this.marketContext, error)) {
            this.closeReader();
            this.reportError(error);

            return false;
        }

        this.lastError = "";

        return true;
    }

    /**
     * 同じ表示エラーを毎バー記録しない。通常の分析は止めない。
     */
    void reportError(const string fromError) {
        if (this.lastError != fromError) {
            this.logger.info(__FUNCTION__, fromError);
            this.lastError = fromError;
        }
    }
};

#endif

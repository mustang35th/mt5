#ifndef MSTNG_DATABASE_ALERT_DISPLAY_CONTROLLER_MQH
#define MSTNG_DATABASE_ALERT_DISPLAY_CONTROLLER_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Database\Query\ZigZagElliotAlertHistoryReader.mqh>
#include <Mstng\Draw\DrawChartRedrawBatch.mqh>
#include <Mstng\Draw\DrawElliotPanel.mqh>
#include <Mstng\Draw\DrawZigZagElliotAlertMarkers.mqh>
#include <Mstng\Indicator\ZigZagElliot\DatabaseAlertPanel.mqh>
#include <Mstng\Indicator\ZigZagElliot\DatabaseAlertReadState.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Indicator\ZigZagElliotAlertHistory\ZigZagElliotAlertHistoryConfig.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Util\Util.mqh>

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
        this.lastBarTime = 0;
        this.lastKnownTime = 0;
        this.resolvedRunId = 0;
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
        if (fromActiveInstance && ChartWindowFind() != 0) {
            return false;
        }

        ResetLastError();
        int indicatorCount = ChartIndicatorsTotal(0, 0);
        if (GetLastError() != 0 || indicatorCount < 0) {
            return false;
        }

        int instanceCount = 0;
        for (int i = 0; i < indicatorCount; i++) {
            ResetLastError();
            string indicatorName = ChartIndicatorName(0, 0, i);
            if (GetLastError() != 0 || indicatorName == "") {
                return false;
            }

            if (indicatorName == "ZigZagElliot" || StringFind(indicatorName, "ZigZagElliot(") == 0) {
                instanceCount++;
            }
        }

        if (fromActiveInstance && instanceCount == 0) {
            return false;
        }

        // 終了時は自身が一覧から外れる順序に依存せず、残る一つも必ず保護する。
        if (instanceCount > 1 || (!fromActiveInstance && instanceCount > 0)) {
            return true;
        }

        ResetLastError();
        int objectCount = ObjectsTotal(0, 0, -1);
        if (GetLastError() != 0 || objectCount < 0) {
            return false;
        }

        bool succeeded = true;
        bool changed = false;
        for (int i = objectCount - 1; i >= 0; i--) {
            ResetLastError();
            string objectName = ObjectName(0, i, 0, -1);
            if (GetLastError() != 0 || objectName == "") {
                succeeded = false;
                continue;
            }

            if (StringFind(objectName, "ZzeDbAlert-") != 0
                    || (fromKeepPrefix != "" && StringFind(objectName, fromKeepPrefix) == 0)) {
                continue;
            }

            ResetLastError();
            ENUM_OBJECT objectType = (ENUM_OBJECT)ObjectGetInteger(0, objectName, OBJPROP_TYPE);
            if (GetLastError() != 0) {
                succeeded = false;
                continue;
            }

            if (!isDatabaseAlertObject(objectName, objectType)) {
                continue;
            }

            if (!ObjectDelete(0, objectName) || ObjectFind(0, objectName) >= 0) {
                succeeded = false;
                continue;
            }

            changed = true;
        }

        if (changed) {
            DrawChartRedrawBatch::request();
        }

        return succeeded;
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
        if ((this.marketContext.timeFrame != PERIOD_M1 && this.marketContext.timeFrame != PERIOD_M5 && this.marketContext.timeFrame != PERIOD_M15
                    && this.marketContext.timeFrame != PERIOD_H1)
                || (fromConfig.databaseAlertDisplayRunScope != DATABASE_ALERT_RUN_SELECTED
                    && fromConfig.databaseAlertDisplayRunScope != DATABASE_ALERT_RUN_ALL)) {
            this.reportError("DBアラート表示の時間足・Run対象を確認してください。");
            return false;
        }

        if (!this.config.getPeriod(this.startTime, this.endTime, error)) {
            this.reportError(error);
            return false;
        }

        this.sourceMode = "LIVE";
        if (Util::isStrategyTester()) {
            this.sourceMode = "TESTER";
        }

        this.objectPrefix = "ZzeDbAlert-" + IntegerToString((long)GetMicrosecondCount()) + "-";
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

        for (int i = ArraySize(this.markers) - 1; i >= 0; i--) {
            if (!this.markers[i].available) {
                continue;
            }

            string alertId = IntegerToString(this.markers[i].alertId);
            string barTime = IntegerToString((long)this.markers[i].barTime);
            string lineKey = IntegerToString((int)this.marketContext.timeFrame) + this.markers[i].side + barTime;
            if (fromName == this.objectPrefix + "Marker-" + alertId
                    || fromName == this.objectPrefix + "MarkerLink-" + alertId
                    || fromName == this.objectPrefix + "EntryLine-" + lineKey
                    || fromName == Constant::PREFIX_FIXED + "TextMTF_3in3" + barTime
                    || fromName == Constant::PREFIX_FIXED + "EntryLineMTF3in3" + lineKey) {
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
        datetime previousKnownTime = this.lastKnownTime;
        this.sourceServer = fromSourceServer;
        this.lastBarTime = fromBarTime;
        this.lastKnownTime = fromKnownTime;

        long selectedRunId = 0;
        if (this.reloadMarkers(nowTick, refreshTime, previousKnownTime, selectedRunId)) {
            this.updateMarkerStatus(selectedRunId, __FUNCTION__);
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

        this.drawer.draw(this.markers, Constant::PREFIX_FIXED + "TextMTF_3in3", fromKnownTime,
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

    /** 最後にDB読込を試みた表示足バー。 */
    datetime lastBarTime;

    /** 最後にDB検索へ渡した既知時刻。 */
    datetime lastKnownTime;

    /** 自動選択後に保持するRun。 */
    long resolvedRunId;

    /** 条件に一致する全Runを毎回読み取る場合true。 */
    bool allRuns;

    /** LIVEまたはTESTER。 */
    string sourceMode;

    /** 検索対象サーバー。 */
    string sourceServer;

    /** 重複ログを抑える直前のエラー。 */
    string lastError;

    /** 直前の表示値不足件数。 */
    int lastUnavailableCount;

    /** 表示用診断ログ。 */
    Logger logger;

    /**
     * 更新対象の足か確認し、サーバー変更・時刻巻戻し時は前の表示キャッシュを破棄する。
     */
    bool prepareMarkerRead(const datetime fromBarTime, const datetime fromKnownTime, const string fromSourceServer) {
        if (this.drawer == NULL) {
            return false;
        }

        if (fromBarTime <= 0 || fromKnownTime <= 0 || fromSourceServer == "") {
            this.closeReader();
            ArrayFree(this.markers);
            this.resolvedRunId = 0;
            this.lastBarTime = 0;
            this.sourceServer = "";
            this.drawer.clear();
            this.reportError("DBアラート表示はサーバー名・現在時刻の取得待ちです。");
            return false;
        }

        bool contextChanged = this.sourceServer != fromSourceServer || fromKnownTime < this.lastKnownTime
            || fromBarTime < this.lastBarTime;
        if (!contextChanged && this.lastBarTime == fromBarTime) {
            if (this.entryVerticalLineEnabled) {
                this.drawer.removeLiveEntryDuplicates(this.marketContext.timeFrame, fromBarTime);
            }

            return false;
        }

        if (contextChanged) {
            this.closeReader();
            ArrayFree(this.markers);
            this.resolvedRunId = 0;
            this.lastUnavailableCount = -1;
        }

        return true;
    }

    /**
     * 対象Runの差分を読み込み、マーカー配列への反映に成功した場合だけ読込位置を確定する。
     */
    bool reloadMarkers(const ulong fromNowTick, const datetime fromRefreshTime,
            const datetime fromPreviousKnownTime, long &fromSelectedRunId) {
        long runId = this.config.runId;
        if (!this.allRuns && runId == 0 && this.resolvedRunId > 0) {
            runId = this.resolvedRunId;
        }

        datetime readStart = 0;
        long maxId = 0;
        long schemaVersion = -1;
        ZigZagElliotAlertHistoryMarker loadedMarkers[];
        string error = "";
        bool success = this.ensureReader(error)
            && this.reader.selectMarkerChanges(this.marketContext.symbolName, runId, this.startTime, this.endTime,
                this.config.entryOnly, this.sourceMode, this.sourceServer, this.lastKnownTime,
                this.marketContext.timeFrame, this.allRuns, fromRefreshTime, fromPreviousKnownTime,
                this.markerReadState.getMaxId(), this.markerReadState.getSchemaVersion(), fromSelectedRunId, loadedMarkers,
                readStart, maxId, schemaVersion, error);
        if (!success) {
            this.closeReader();
            this.reportError(error);
            return false;
        }

        if (!this.mergeMarkerChanges(loadedMarkers, readStart)) {
            this.markerReadState.invalidate();
            ArrayFree(this.markers);
            this.reportError("DBアラート表示のメモリを確保できません。");
            return false;
        }

        this.markerReadState.accept(maxId, schemaVersion, readStart, fromNowTick);

        return true;
    }

    /**
     * 読込成功時のRunと表示値不足件数を記録し、状態の変化を通知する。
     */
    void updateMarkerStatus(const long fromSelectedRunId, const string fromMethod) {
        int unavailableCount = 0;
        for (int i = 0; i < ArraySize(this.markers); i++) {
            if (!this.markers[i].available) {
                unavailableCount++;
            }
        }

        if (this.lastError != "" || this.resolvedRunId != fromSelectedRunId
                || this.lastUnavailableCount != unavailableCount) {
            this.logger.info(fromMethod, StringFormat("DB alert display run=%I64d allRuns=%d frame=%s count=%d unavailable=%d mode=%s server=%s",
                fromSelectedRunId, (int)this.allRuns, EnumToString(this.marketContext.timeFrame),
                ArraySize(this.markers), unavailableCount, this.sourceMode, this.sourceServer));
        }

        this.lastError = "";
        this.lastUnavailableCount = unavailableCount;
        this.resolvedRunId = fromSelectedRunId;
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
        return this.markerReadState.getRefreshTime(fromNowTick, this.lastBarTime, this.sourceMode,
            this.allRuns, this.resolvedRunId, this.marketContext.timeFrame);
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
     * 生成時の世代番号・種類・オブジェクト型がDB描画の命名形式に一致するか確認する。
     */
    static bool isDatabaseAlertObject(const string fromName, const ENUM_OBJECT fromType) {
        int prefixLength = StringLen("ZzeDbAlert-");
        int generationEnd = StringFind(fromName, "-", prefixLength);
        if (generationEnd <= prefixLength) {
            return false;
        }

        for (int i = prefixLength; i < generationEnd; i++) {
            ushort character = StringGetCharacter(fromName, i);
            if (character < '0' || character > '9') {
                return false;
            }
        }

        string suffix = StringSubstr(fromName, generationEnd + 1);

        return (fromType == OBJ_LABEL && StringFind(suffix, "Marker-") == 0
                && StringLen(suffix) > StringLen("Marker-"))
            || (fromType == OBJ_TREND && StringFind(suffix, "MarkerLink-") == 0
                && StringLen(suffix) > StringLen("MarkerLink-"))
            || (fromType == OBJ_VLINE && StringFind(suffix, "EntryLine-") == 0
                && StringLen(suffix) > StringLen("EntryLine-"));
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

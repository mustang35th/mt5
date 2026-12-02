#ifndef MSTNG_DATABASE_ALERT_DISPLAY_CONTROLLER_MQH
#define MSTNG_DATABASE_ALERT_DISPLAY_CONTROLLER_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Database\Query\ZigZagElliotAlertHistoryReader.mqh>
#include <Mstng\Draw\DrawChartRedrawBatch.mqh>
#include <Mstng\Draw\DrawElliotPanel.mqh>
#include <Mstng\Draw\DrawZigZagElliotAlertMarkers.mqh>
#include <Mstng\Draw\ElliotPanelAlertAdapter.mqh>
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
        this.drawer = NULL;
        this.panel = NULL;
        this.objectPrefix = "";
        this.entryVerticalLineEnabled = false;
        this.lastBarTime = 0;
        this.lastKnownTime = 0;
        this.resolvedRunId = 0;
        this.lastUnavailableCount = -1;
        this.markerCacheValid = false;
        this.lastMarkerMaxId = 0;
        this.lastMarkerSchemaVersion = -1;
        this.lastMarkerFullReadTick = 0;
    }

    /**
     * 自分の表示と読取接続を解放する。
     */
    ~DatabaseAlertDisplayController() {
        this.reader.close();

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

        int index = this.findMarkerIndex(this.panel.getSavedAlertId());
        if (index < 0) {
            return false;
        }

        int targetIndex = this.findAdjacentMarkerIndex(index, fromDirection);

        return targetIndex >= 0 && this.showMarker(targetIndex);
    }

    /**
     * 準備済み表示足バーで一覧の末尾を更新する。同じバーの重複読込は行わない。
     * 実行モード・接続先・既知の判定時刻を、Run自動選択より先に絞り込む。
     */
    void update(const datetime fromBarTime, const datetime fromKnownTime, const string fromSourceServer) {
        if (this.drawer == NULL) {
            return;
        }

        if (fromBarTime <= 0 || fromKnownTime <= 0 || fromSourceServer == "") {
            this.markerCacheValid = false;
            ArrayFree(this.markers);
            this.resolvedRunId = 0;
            this.lastBarTime = 0;
            this.sourceServer = "";
            this.drawer.clear();
            this.reportError("DBアラート表示はサーバー名・現在時刻の取得待ちです。");
            return;
        }

        bool contextChanged = this.sourceServer != fromSourceServer || fromKnownTime < this.lastKnownTime
            || fromBarTime < this.lastBarTime;
        if (!contextChanged && this.lastBarTime == fromBarTime) {
            if (this.entryVerticalLineEnabled) {
                this.drawer.removeLiveEntryDuplicates(this.marketContext.timeFrame, fromBarTime);
            }

            return;
        }

        if (contextChanged) {
            this.markerCacheValid = false;
            ArrayFree(this.markers);
            this.resolvedRunId = 0;
            this.lastUnavailableCount = -1;
        }

        ulong nowTick = GetTickCount64();
        datetime refreshTime = this.getMarkerRefreshTime(nowTick);
        datetime previousKnownTime = this.lastKnownTime;
        this.sourceServer = fromSourceServer;
        this.lastBarTime = fromBarTime;
        this.lastKnownTime = fromKnownTime;

        long runId = this.config.runId;
        if (!this.allRuns && runId == 0 && this.resolvedRunId > 0) {
            runId = this.resolvedRunId;
        }
        long selectedRunId = 0;
        datetime readStart = 0;
        long maxId = 0;
        long schemaVersion = -1;
        ZigZagElliotAlertHistoryMarker loadedMarkers[];
        string error = "";
        bool success = this.reader.open(this.config.databaseFileName, this.config.useCommonFolder, error)
            && this.reader.selectMarkerChanges(this.marketContext.symbolName, runId, this.startTime, this.endTime,
                this.config.entryOnly, this.sourceMode, this.sourceServer, fromKnownTime,
                this.marketContext.timeFrame, this.allRuns, refreshTime, previousKnownTime,
                this.lastMarkerMaxId, this.lastMarkerSchemaVersion, selectedRunId, loadedMarkers,
                readStart, maxId, schemaVersion, error);
        this.reader.close();
        if (!success) {
            this.markerCacheValid = false;
            this.reportError(error);
            this.redraw(fromKnownTime);
            return;
        }

        if (!this.mergeMarkerChanges(loadedMarkers, readStart)) {
            this.markerCacheValid = false;
            ArrayFree(this.markers);
            this.reportError("DBアラート表示のメモリを確保できません。");
            this.redraw(fromKnownTime);
            return;
        }

        this.markerCacheValid = true;
        this.lastMarkerMaxId = maxId;
        this.lastMarkerSchemaVersion = schemaVersion;
        if (readStart == 0) {
            this.lastMarkerFullReadTick = nowTick;
        }

        int unavailableCount = 0;
        for (int i = 0; i < ArraySize(this.markers); i++) {
            if (!this.markers[i].available) {
                unavailableCount++;
            }
        }

        if (this.lastError != "" || this.resolvedRunId != selectedRunId
                || this.lastUnavailableCount != unavailableCount) {
            this.logger.info(__FUNCTION__, StringFormat("DB alert display run=%I64d allRuns=%d frame=%s count=%d unavailable=%d mode=%s server=%s",
                selectedRunId, (int)this.allRuns, EnumToString(this.marketContext.timeFrame),
                ArraySize(this.markers), unavailableCount, this.sourceMode, this.sourceServer));
        }

        this.lastError = "";
        this.lastUnavailableCount = unavailableCount;
        this.resolvedRunId = selectedRunId;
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
            this.entryVerticalLineEnabled);
        this.updatePanelNavigation();
    }

private:
    /** 現在の通貨と時間足。 */
    MarketContext marketContext;

    /** 表示用検索条件。 */
    ZigZagElliotAlertHistoryConfig config;

    /** 一括読取専用接続。 */
    ZigZagElliotAlertHistoryReader reader;

    /** 保存ラベル描画。 */
    DrawZigZagElliotAlertMarkers *drawer;

    /** 通常表と共有する保存詳細パネル。所有しない。 */
    DrawElliotPanel *panel;

    /** クリック時に読み取った保存分析の表示キャッシュ。 */
    ElliotPanelData savedPanelData;

    /** このインスタンスが所有するDB描画の接頭辞。 */
    string objectPrefix;

    /** DBに保存されたENTRY縦線を復元する場合true。 */
    bool entryVerticalLineEnabled;

    /** 保存ラベルのキャッシュ。 */
    ZigZagElliotAlertHistoryMarker markers[];

    /** 前回の一覧取得とキャッシュ反映が成功した場合true。 */
    bool markerCacheValid;

    /** 前回の読取Snapshotで確認した全アラートの最大ID。 */
    long lastMarkerMaxId;

    /** 前回の読取Snapshotのスキーマ番号。 */
    long lastMarkerSchemaVersion;

    /** 一覧全体を最後に照合した単調増加ミリ秒。差分読込では延長しない。 */
    ulong lastMarkerFullReadTick;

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
     * 通常は前回表示足から一つ前の足まで読み直す。10分経過後の更新では全体を照合する。
     * 初回・失敗後・時計巻戻し・テスター・Run未確定では全体読込にする。
     */
    datetime getMarkerRefreshTime(const ulong fromNowTick) {
        if (!this.markerCacheValid || this.sourceMode == "TESTER" || this.lastBarTime <= 0
                || (!this.allRuns && this.resolvedRunId <= 0)
                || fromNowTick < this.lastMarkerFullReadTick
                || fromNowTick - this.lastMarkerFullReadTick >= 600000) {
            return 0;
        }

        int seconds = PeriodSeconds(this.marketContext.timeFrame);
        if (seconds <= 0 || this.lastBarTime <= seconds) {
            return 0;
        }

        return this.lastBarTime - seconds;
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
     * 表示対象内の保存IDを検索する。
     */
    int findMarkerIndex(const long fromAlertId) {
        for (int i = 0; i < ArraySize(this.markers); i++) {
            if (this.markers[i].alertId == fromAlertId) {
                return i;
            }
        }

        return -1;
    }

    /**
     * 表示値のある隣接エントリーだけを選ぶ。
     */
    int findAdjacentMarkerIndex(const int fromIndex, const int fromDirection) {
        for (int i = fromIndex + fromDirection; i >= 0 && i < ArraySize(this.markers); i += fromDirection) {
            if (this.markers[i].available) {
                return i;
            }
        }

        return -1;
    }

    /**
     * DBを読取専用で開き、選択した一件だけを共通パネルへ渡す。
     * 読込失敗時は前の選択を維持し、詳細をログへ記録する。
     */
    bool showMarker(const int fromIndex) {
        ZigZagElliotAlertHistorySnapshot snapshot;
        string error = "";
        bool success = this.reader.open(this.config.databaseFileName, this.config.useCommonFolder, error)
            && this.reader.loadSnapshot(this.markers[fromIndex].alertId, snapshot, error);
        this.reader.close();
        if (!success) {
            this.reportError(error);

            return false;
        }

        ElliotPanelAlertAdapter::build(snapshot, false, this.marketContext.digits, this.savedPanelData);
        this.savedPanelData.allowLive = true;
        this.savedPanelData.title = "M1保存エントリー / " + this.marketContext.symbolName;
        this.savedPanelData.hint = "前・次：検索対象のM1エントリー / 行選択で詳細 / 現在：最新値へ戻る";
        this.savedPanelData.canPrevious = this.findAdjacentMarkerIndex(fromIndex, -1) >= 0;
        this.savedPanelData.canNext = this.findAdjacentMarkerIndex(fromIndex, 1) >= 0;
        this.lastError = "";
        this.panel.showSaved(this.savedPanelData);

        return true;
    }

    /**
     * 選択中の保存値を保ったまま、検索結果更新後の前後操作だけを反映する。
     */
    void updatePanelNavigation() {
        if (this.panel == NULL || this.savedPanelData.savedAlertId <= 0
                || this.panel.getSavedAlertId() != this.savedPanelData.savedAlertId) {
            return;
        }

        int index = this.findMarkerIndex(this.savedPanelData.savedAlertId);
        this.savedPanelData.canPrevious = index >= 0 && this.findAdjacentMarkerIndex(index, -1) >= 0;
        this.savedPanelData.canNext = index >= 0 && this.findAdjacentMarkerIndex(index, 1) >= 0;
        this.panel.updateSaved(this.savedPanelData);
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

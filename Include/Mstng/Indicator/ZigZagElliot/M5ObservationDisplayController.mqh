#ifndef MSTNG_INDICATOR_M5_OBSERVATION_DISPLAY_CONTROLLER_MQH
#define MSTNG_INDICATOR_M5_OBSERVATION_DISPLAY_CONTROLLER_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryReader.mqh>
#include <Mstng\Draw\ChartMouseMoveSubscription.mqh>
#include <Mstng\Draw\DrawChartRedrawBatch.mqh>
#include <Mstng\Draw\DrawZigZagElliotM5Observations.mqh>
#include <Mstng\Indicator\ZigZagElliot\AuxiliaryUpdateSchedule.mqh>
#include <Mstng\Indicator\ZigZagElliot\M5ObservationStrengthLoader.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 表示範囲内の保存波動と、同M5時刻の通貨強弱履歴を目印・詳細パネルへ渡す。
 * Run未指定時は最新Runへ追従し、マウス操作ではDBを参照せずキャッシュを使用する。
 */
class M5ObservationDisplayController {
public:
    /**
     * 未接続・未表示の状態を設定する。
     */
    M5ObservationDisplayController() {
        this.drawer = NULL;
        this.sourceLogin = 0;
        this.connected = false;
        this.resolvedRunId = 0;
        this.loadedStart = 0;
        this.loadedEnd = 0;
        this.lastKnownTime = 0;
        this.lastChartBarTime = 0;
        this.lastAttemptTick = 0;
        this.lastCheckTick = 0;
        this.observationDataVersion = 0;
        this.observationMaxId = 0;
        this.lastObservationFullRefreshTick = 0;
        this.matchedRecordCount = 0;
        this.supplementedRecordCount = 0;
        this.status = "M5観測：読込待ち";
    }

    /**
     * 表示用接続と自分のオブジェクトを解放する。
     */
    ~M5ObservationDisplayController() {
        this.mouseMoveSubscription.release();
        this.reader.close();
        this.strengthLoader.reset();
        if (this.drawer != NULL) {
            delete this.drawer;
            this.drawer = NULL;
        }
    }

    /**
     * 参照設定を保持する。DBが未作成でも通常の分析を停止させない。
     */
    bool initialize(MarketContext &fromMarketContext, ZigZagElliotConfig &fromConfig) {
        if ((fromMarketContext.timeFrame != PERIOD_M1 && fromMarketContext.timeFrame != PERIOD_M5
                    && fromMarketContext.timeFrame != PERIOD_H1)
                || fromConfig.m5ObservationDisplayFileName == "" || fromConfig.m5ObservationDisplayRunId < 0) {
            return false;
        }

        this.marketContext = fromMarketContext;
        this.config = fromConfig;
        this.sourceMode = "LIVE";
        if (Util::isStrategyTester() || this.config.m5ObservationDisplayTesterData) {
            this.sourceMode = "TESTER";
        }

        this.sourceServer = AccountInfoString(ACCOUNT_SERVER);
        this.sourceLogin = AccountInfoInteger(ACCOUNT_LOGIN);
        this.resolvedRunId = this.config.m5ObservationDisplayRunId;
        string prefix = "ZzeM5Obs-" + IntegerToString((long)GetMicrosecondCount()) + "-";
        this.drawer = new DrawZigZagElliotM5Observations(0, prefix);
        if (this.drawer != NULL) {
            this.mouseMoveSubscription.acquire(ChartID());
        }

        return this.drawer != NULL;
    }

    /**
     * 表示変更時とチャートごとに分散した15秒周期で更新を確認する。
     * 最大2000本、未変更なら再利用し、通常更新は末尾・追加IDの区間だけ取得する。
     * 観測・通貨強弱とも60秒ごとに全範囲を再照合し、過去分の修正も反映する。
     * テスターでは表示足が進んだ時も取得し、その時点より後の記録は除外する。
     */
    void update(const bool fromViewChanged = false) {
        if (this.drawer == NULL) {
            return;
        }

        ulong nowTick = GetTickCount64();
        datetime chartBarTime = iTime(this.marketContext.symbolName, this.marketContext.timeFrame, 0);
        datetime knownTime = TimeCurrent();
        bool clockRewound = this.lastKnownTime > knownTime;
        bool barChanged = this.lastChartBarTime != chartBarTime;
        if (!fromViewChanged && (!barChanged || !Util::isStrategyTester())
                && !clockRewound && this.lastCheckTick > 0
                && nowTick - this.lastCheckTick < 1000) {
            return;
        }

        this.lastCheckTick = nowTick;
        this.mouseMoveSubscription.acquire(ChartID());
        datetime startTime = 0;
        datetime endTime = 0;
        bool limited = false;
        if (knownTime <= 0 || !this.getVisibleRange(startTime, endTime, limited)) {
            this.clearDisplay("M5観測：チャート履歴の準備待ち");
            this.loadedStart = 0;
            this.loadedEnd = 0;
            return;
        }

        bool rangeChanged = startTime != this.loadedStart || endTime != this.loadedEnd;
        bool sourceChanged = this.sourceServer != AccountInfoString(ACCOUNT_SERVER)
            || this.sourceLogin != AccountInfoInteger(ACCOUNT_LOGIN);
        if (sourceChanged || clockRewound) {
            this.reader.close();
            this.strengthLoader.reset();
            this.connected = false;
            this.resolvedRunId = this.config.m5ObservationDisplayRunId;
            this.sourceServer = AccountInfoString(ACCOUNT_SERVER);
            this.sourceLogin = AccountInfoInteger(ACCOUNT_LOGIN);
        }

        bool tester = Util::isStrategyTester();
        bool refresh = (rangeChanged && (fromViewChanged || tester))
            || sourceChanged || clockRewound || this.lastAttemptTick == 0
            || AuxiliaryUpdateSchedule::isDue(nowTick, this.lastAttemptTick, 15000, ChartID(), 1, tester)
            || (tester && barChanged);
        if (!refresh) {
            if (fromViewChanged) {
                this.redraw();
            }

            return;
        }

        // 連続スクロール中のクエリを間引き、別範囲の保存値を残さない。
        if (!barChanged && !sourceChanged && !clockRewound && this.lastAttemptTick > 0
                && nowTick - this.lastAttemptTick < 250) {
            if (rangeChanged || sourceChanged) {
                this.clearDisplay("M5観測：表示範囲を読込中");
            }

            return;
        }

        datetime incrementalStart = this.getIncrementalStart(nowTick, startTime, endTime,
            sourceChanged || clockRewound || (fromViewChanged && rangeChanged));
        this.lastAttemptTick = nowTick;
        this.lastChartBarTime = chartBarTime;
        this.lastKnownTime = knownTime;
        this.loadedStart = startTime;
        this.loadedEnd = endTime;
        string error = "";
        if (!this.connected) {
            this.observationDataVersion = 0;
            this.observationMaxId = 0;
            this.connected = this.reader.open(this.config.m5ObservationDisplayFileName,
                this.config.m5ObservationDisplayUseCommonFolder, error);
        }

        // 読込前の番号を保存する。読込中のコミットは次回確認で再取得対象になる。
        long dataVersion = this.reader.getDataVersion();
        bool invalidated = rangeChanged || sourceChanged || clockRewound || barChanged;
        if (this.canReuseObservations(nowTick, dataVersion, invalidated)) {
            this.updateStrength(startTime, endTime, knownTime, false, endTime);
            this.redraw();
            return;
        }

        M5ObservationHistoryRecord saved[];
        if (dataVersion <= 0 || this.observationDataVersion <= 0) {
            incrementalStart = 0;
        }

        long selectedRunId = this.resolvedRunId;
        if (!this.connected || !this.reader.selectRecords(this.marketContext.symbolName,
                this.sourceMode, this.sourceServer, this.config.m5ObservationDisplayRunId, startTime, endTime,
                knownTime, selectedRunId, saved, error,
                this.resolvedRunId, incrementalStart, this.observationMaxId)) {
            this.reader.close();
            this.connected = false;
            this.clearDisplay("M5観測：読取失敗 " + error);
            return;
        }

        datetime readStartTime = this.reader.getLastReadStartTime();
        this.drawer.invalidateHourRepresentatives();
        long previousRunId = this.resolvedRunId;
        this.resolvedRunId = selectedRunId;
        datetime barTimes[];
        int count = this.copyDisplayBarTimes(startTime, endTime, knownTime, barTimes);
        if (count <= 0 || count > 2000) {
            this.clearDisplay("M5観測：表示用チャート履歴の準備待ち");
            // コピー準備後は次のイベントで再読込できるようにする。
            this.loadedStart = 0;
            this.loadedEnd = 0;
            return;
        }

        // 同じ足の並びでは、差分より前の重いレコードをコピー・初期化しない。
        bool updateInPlace = readStartTime > startTime && !rangeChanged && !sourceChanged && !clockRewound
            && previousRunId == selectedRunId && this.hasSameRecordTimes(barTimes);
        M5ObservationHistoryRecord previous[];
        if (!updateInPlace && readStartTime > startTime) {
            int previousCount = ArraySize(this.records);
            if (ArrayResize(previous, previousCount) != previousCount) {
                this.clearDisplay("M5観測：差分表示の準備待ち");
                return;
            }

            for (int i = 0; i < previousCount; i++) {
                previous[i] = this.records[i];
            }
        }

        if (!updateInPlace && ArrayResize(this.records, count) != count) {
            this.clearDisplay("M5観測：表示用チャート履歴の準備待ち");
            this.loadedStart = 0;
            this.loadedEnd = 0;
            return;
        }

        int savedIndex = 0;
        int previousIndex = 0;
        int matched = 0;
        int supplemented = 0;
        int updateStartIndex = 0;
        if (updateInPlace) {
            matched = this.matchedRecordCount;
            supplemented = this.supplementedRecordCount;
            updateStartIndex = this.findRecordStartIndex(barTimes, readStartTime);
        }

        for (int i = updateStartIndex; i < count; i++) {
            if (updateInPlace && this.records[i].id > 0) {
                matched--;
                if (this.records[i].isPreviousRun) {
                    supplemented--;
                }
            }

            this.records[i].clear();
            this.records[i].barTime = barTimes[i];
            this.records[i].runId = this.resolvedRunId;
            while (previousIndex < ArraySize(previous) && previous[previousIndex].barTime < barTimes[i]) {
                previousIndex++;
            }

            if (barTimes[i] < readStartTime && previousIndex < ArraySize(previous)
                    && previous[previousIndex].barTime == barTimes[i]) {
                this.records[i] = previous[previousIndex];
            }

            while (savedIndex < ArraySize(saved) && saved[savedIndex].barTime < barTimes[i]) {
                savedIndex++;
            }

            if (savedIndex < ArraySize(saved) && saved[savedIndex].barTime == barTimes[i]) {
                this.records[i] = saved[savedIndex];
            }
            if (this.records[i].id > 0) {
                matched++;
                if (this.records[i].isPreviousRun) {
                    supplemented++;
                }
            }
        }

        this.matchedRecordCount = matched;
        this.supplementedRecordCount = supplemented;
        this.observationDataVersion = dataVersion;
        this.observationMaxId = this.reader.getLastReadMaxId();
        if (readStartTime == startTime) {
            this.lastObservationFullRefreshTick = nowTick;
        }

        datetime strengthApplyStart = startTime;
        if (updateInPlace) {
            strengthApplyStart = readStartTime;
        }

        this.drawer.invalidateSavedPanel(strengthApplyStart, endTime);
        this.updateStrength(startTime, endTime, knownTime,
            rangeChanged || sourceChanged || clockRewound || Util::isStrategyTester(), strengthApplyStart);

        this.status = "M5保存 " + this.sourceMode + " Run " + IntegerToString(this.resolvedRunId)
            + " / " + IntegerToString(matched) + "件（補完" + IntegerToString(supplemented)
            + "件） ●対象Run・○過去Run・?記録なし";
        if (this.resolvedRunId <= 0) {
            this.status = "M5観測：銘柄・サーバー・モードが一致する記録なし";
        }
        if (this.marketContext.timeFrame == PERIOD_H1) {
            this.status += " / H1内の最後の保存観測を表示";
        }
        if (limited) {
            this.status += "（表示範囲の新しいM5時刻2000枠まで）";
        }

        this.redraw();
    }

    /**
     * 通常チャートと同じパネルを保存観測の表示先として接続する。
     */
    void setPanel(DrawElliotPanel *fromPanel) {
        if (this.drawer != NULL) {
            this.drawer.setPanel(fromPanel);
        }
    }

    /**
     * 読込済みの表示範囲内で前後の保存時刻へ移動する。
     */
    bool navigatePanel(const int fromDirection) {
        if (this.drawer == NULL) {
            return false;
        }

        bool changed = this.drawer.navigatePanel(this.records, fromDirection, this.marketContext.digits);
        if (changed) {
            this.redraw();
        }

        return changed;
    }

    /**
     * 取得済みの保存値だけを再描画する。
     */
    void redraw() {
        if (this.drawer != NULL) {
            this.drawer.draw(this.records, this.status, this.marketContext.digits);
            DrawChartRedrawBatch::request(0);
        }
    }

    /**
     * 描画済みの目印に重なった時だけ、保存値の色付き説明を更新する。
     * DBの追加取得やチャート時系列の参照は行わない。
     */
    void onMouseMove(const int fromX, const int fromY) {
        if (this.drawer != NULL && this.drawer.onMouseMove(fromX, fromY, this.records)) {
            DrawChartRedrawBatch::request(0);
        }
    }

    /**
     * 自分の目印・詳細閉じるボタンだけを処理する。DBの追加取得は行わない。
     */
    bool onObjectClick(const string fromObjectName) {
        if (this.drawer == NULL) {
            return false;
        }

        return this.drawer.onObjectClick(fromObjectName, this.records, this.status, this.marketContext.digits);
    }

private:
    /** 表示対象の銘柄とチャート時間足。 */
    MarketContext marketContext;

    /** 起動時に固定する表示設定。 */
    ZigZagElliotConfig config;

    /** 読み取り専用の観測DB接続。 */
    ZigZagElliotM5ObservationHistoryReader reader;

    /** 表示範囲だけの通貨強弱履歴を読む専用キャッシュ。 */
    M5ObservationStrengthLoader strengthLoader;

    /** このインスタンスが所有する目印・パネル。 */
    DrawZigZagElliotM5Observations *drawer;

    /** 順位帯などと共同管理する、ホバー用のマウス移動通知。 */
    ChartMouseMoveSubscription mouseMoveSubscription;

    /** 表示範囲のM5足。未収録足もid=0として保持する。 */
    M5ObservationHistoryRecord records[];

    /** 表示配列内の保存済み観測件数。差分更新では置換区間の増減だけを反映する。 */
    int matchedRecordCount;

    /** 保存済み観測のうち過去Runから補完した件数。 */
    int supplementedRecordCount;

    /** DB接続が有効な場合true。 */
    bool connected;

    /** 読取対象のLIVEまたはTESTER。 */
    string sourceMode;

    /** 読取対象の取引サーバー。 */
    string sourceServer;

    /** 通貨強弱DBの参照口座。切替時に別口座のキャッシュを破棄する。 */
    long sourceLogin;

    /** 最後の読込で解決した一つのRun ID。 */
    long resolvedRunId;

    /** 最後の読込開始時刻。 */
    datetime loadedStart;

    /** 最後の読込終了時刻。含まない。 */
    datetime loadedEnd;

    /** 最後の取得時点で知り得た市場時刻。 */
    datetime lastKnownTime;

    /** 最後に確認した表示時間足の現在バー。 */
    datetime lastChartBarTime;

    /** DB読込を最後に試みた単調時計。 */
    ulong lastAttemptTick;

    /** 可視範囲を最後に確認した単調時計。 */
    ulong lastCheckTick;

    /** 同じ読取接続で正常取得した保存観測の更新番号。0は再利用不可。 */
    long observationDataVersion;

    /** 正常読込Snapshotの観測ID上限。接続変更・失敗時は0へ戻す。 */
    long observationMaxId;

    /** 保存観測を全範囲取得した単調時計。 */
    ulong lastObservationFullRefreshTick;

    /** DB・Run・取得状態の表示文。 */
    string status;

    /**
     * 表示時刻が全件一致する場合だけ、既存配列の同じ位置を更新できる。
     * 件数・両端が同じでも履歴補完で途中の足が変わった場合は再構築する。
     */
    bool hasSameRecordTimes(const datetime &fromTimes[]) {
        int count = ArraySize(fromTimes);
        if (count != ArraySize(this.records)) {
            return false;
        }

        for (int i = 0; i < count; i++) {
            if (this.records[i].barTime != fromTimes[i]) {
                return false;
            }
        }

        return true;
    }

    /**
     * 時刻昇順の表示足から、差分開始時刻以上の最初の添字を求める。
     * 対象がなければ配列件数を返す。
     */
    int findRecordStartIndex(const datetime &fromTimes[], const datetime fromStart) {
        int leftIndex = 0;
        int rightIndex = ArraySize(fromTimes);
        while (leftIndex < rightIndex) {
            int middleIndex = leftIndex + (rightIndex - leftIndex) / 2;
            if (fromTimes[middleIndex] < fromStart) {
                leftIndex = middleIndex + 1;
            } else {
                rightIndex = middleIndex;
            }
        }

        return leftIndex;
    }

    /**
     * 同じ範囲または重なる前進範囲で、末尾M5と直前M5を再取得する。
     * スクロール・巻戻し・再接続・60秒経過・テスターでは全体取得へ戻す。
     */
    datetime getIncrementalStart(const ulong fromNowTick, const datetime fromStart,
            const datetime fromEnd, const bool fromInvalidated) {
        if (Util::isStrategyTester() || fromInvalidated || !this.connected
                || this.observationMaxId <= 0 || this.resolvedRunId <= 0 || ArraySize(this.records) == 0
                || fromStart < this.loadedStart || fromStart >= this.loadedEnd || fromEnd < this.loadedEnd
                || this.lastObservationFullRefreshTick == 0 || fromNowTick < this.lastObservationFullRefreshTick
                || fromNowTick - this.lastObservationFullRefreshTick >= 60000) {
            return 0;
        }

        datetime tailStart = (datetime)((long)this.lastKnownTime / 300 * 300 - 300);
        tailStart = (datetime)MathMin(tailStart, this.loadedEnd - 300);
        if (tailStart <= fromStart || tailStart >= fromEnd) {
            return 0;
        }

        return tailStart;
    }

    /**
     * 同じ表示範囲・接続・更新番号の観測だけを、全範囲再照合まで再利用する。
     */
    bool canReuseObservations(const ulong fromNowTick, const long fromDataVersion,
            const bool fromInvalidated) {
        return !Util::isStrategyTester() && !fromInvalidated && this.connected
            && fromDataVersion > 0 && fromDataVersion == this.observationDataVersion
            && this.lastObservationFullRefreshTick > 0
            && fromNowTick >= this.lastObservationFullRefreshTick
            && fromNowTick - this.lastObservationFullRefreshTick < 60000;
    }

    /**
     * 通貨強弱の表示範囲と直前M5をまとめて読み、観測時刻へ厳密に対応付ける。
     * 失敗時は古いキャッシュを表示せず、波動とは独立した取得状態を残す。
     */
    void updateStrength(const datetime fromStart, const datetime fromEnd, const datetime fromKnownTime,
            const bool fromForce, const datetime fromRecordsChangedStart = 0) {
        this.strengthLoader.update(this.config, this.marketContext.symbolName, this.records,
            fromStart, fromEnd, fromKnownTime, fromForce, fromRecordsChangedStart);
        if (this.drawer != NULL) {
            this.drawer.invalidateSavedPanel(this.strengthLoader.getLastAppliedStartTime(), fromEnd);
        }
    }

    /**
     * H1ではH1価格系列からM5枠を作る。始値テストでも下位足を参照しない。
     * 記録なしの枠も保持するが、既知時刻より後の枠は作らない。
     */
    int copyDisplayBarTimes(const datetime fromStart, const datetime fromEnd,
            const datetime fromKnownTime, datetime &fromTimes[]) {
        if (this.marketContext.timeFrame != PERIOD_H1) {
            return CopyTime(this.marketContext.symbolName, PERIOD_M5, fromStart, fromEnd - 1, fromTimes);
        }

        datetime hours[];
        int count = CopyTime(this.marketContext.symbolName, PERIOD_H1, fromStart, fromEnd - 1, hours);
        if (count <= 0 || count > 166 || ArrayResize(fromTimes, count * 12) != count * 12) {
            return -1;
        }

        int size = 0;
        for (int i = 0; i < count; i++) {
            for (int j = 0; j < 12; j++) {
                datetime barTime = hours[i] + j * 300;
                if (barTime < fromEnd && barTime <= fromKnownTime) {
                    fromTimes[size] = barTime;
                    size++;
                }
            }
        }

        ArrayResize(fromTimes, size);

        return size;
    }

    /**
     * 可視チャート足の時刻をM5枠へ対応付け、最大2000枠に制限する。
     * H1は1時間を分断せず最大166時間（1992枠）に制限する。
     */
    bool getVisibleRange(datetime &fromStart, datetime &fromEnd, bool &fromLimited) {
        int total = Bars(this.marketContext.symbolName, this.marketContext.timeFrame);
        int first = (int)ChartGetInteger(0, CHART_FIRST_VISIBLE_BAR);
        int visible = (int)ChartGetInteger(0, CHART_VISIBLE_BARS);
        if (total <= 0 || first < 0 || visible <= 0) {
            return false;
        }

        first = MathMin(first, total - 1);
        int last = MathMax(0, first - visible + 1);
        datetime oldest = iTime(this.marketContext.symbolName, this.marketContext.timeFrame, first);
        datetime newest = iTime(this.marketContext.symbolName, this.marketContext.timeFrame, last);
        if (oldest <= 0 || newest < oldest) {
            return false;
        }

        fromStart = (datetime)(((long)oldest / 300) * 300);
        fromEnd = (datetime)(((long)newest / 300) * 300 + 300);
        if (this.marketContext.timeFrame == PERIOD_H1) {
            fromStart = oldest;
            fromEnd = newest + 3600;
            fromLimited = fromEnd - fromStart > 166 * 3600;
            if (fromLimited) {
                fromStart = fromEnd - 166 * 3600;
            }

            return fromEnd > fromStart;
        }

        fromLimited = fromEnd - fromStart > 2000 * 300;
        if (fromLimited) {
            fromStart = fromEnd - 2000 * 300;
        }

        return fromEnd > fromStart;
    }

    /**
     * 失敗・準備待ちを記録なしと混同せず、古い保存値と選択パネルを消す。
     */
    void clearDisplay(const string fromStatus) {
        if (this.drawer != NULL) {
            this.drawer.invalidateHourRepresentatives();
            this.drawer.invalidateSavedPanel();
        }

        this.observationDataVersion = 0;
        this.observationMaxId = 0;
        bool changed = this.status != fromStatus || ArraySize(this.records) > 0;
        ArrayFree(this.records);
        this.matchedRecordCount = 0;
        this.supplementedRecordCount = 0;
        this.status = fromStatus;
        if (changed) {
            this.redraw();
        }
    }
};

#endif // MSTNG_INDICATOR_M5_OBSERVATION_DISPLAY_CONTROLLER_MQH

#ifndef MSTNG_DRAW_ZIGZAG_ELLIOT_M5_OBSERVATIONS_MQH
#define MSTNG_DRAW_ZIGZAG_ELLIOT_M5_OBSERVATIONS_MQH

#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>
#include <Mstng\Draw\DrawChartObjectRegistry.mqh>
#include <Mstng\Draw\DrawElliotPanel.mqh>
#include <Mstng\Draw\ElliotPanelSavedAdapter.mqh>

/**
 * 保存済みM5観測を時刻別の目印と7時間足の詳細へ描画する。
 * 波動を再分析せず、チャート価格は目印の画面上の配置にだけ使用する。
 */
class DrawZigZagElliotM5Observations {
public:
    /**
     * 描画先とこのインスタンスが所有する接頭辞を保持する。
     */
    DrawZigZagElliotM5Observations(const long fromChartId, const string fromPrefix)
            : markerObjects(true), hoverObjects(true) {
        this.chartId = fromChartId;
        this.prefix = fromPrefix;
        this.selectedTime = 0;
        this.panel = NULL;
        this.savedPanelReady = false;
        this.savedPanelSymbol = "";
        this.savedPanelPeriod = PERIOD_CURRENT;
        this.savedPanelDigits = 0;
        this.hoverTime = 0;
        this.markerCount = 0;
        this.markerXsSorted = false;
        this.markerRateCount = 0;
        this.markerRateSymbol = "";
        this.markerRatePeriod = PERIOD_CURRENT;
        this.markerRateStart = 0;
        this.markerRateEnd = 0;
        this.markerRateLastBar = 0;
        this.markerRateFirstBar = 0;
        this.markerRateSeriesCount = 0;
        this.markerRateRefreshTick = 0;
        this.hourRepresentativesReady = false;
        this.hourRecordCount = 0;
        this.hourRepresentativeCount = 0;
        ArraySetAsSeries(this.markerRates, false);
        this.chartWidth = 0;
        this.chartHeight = 0;
        this.mouseX = -1;
        this.mouseY = -1;
        this.hoverLeft = 0;
        this.hoverTop = 0;
        this.hoverWidth = 0;
        this.hoverHeight = 0;
        this.drawingSucceeded = true;
    }

    /**
     * この表示だけが所有するオブジェクトを解放する。
     */
    ~DrawZigZagElliotM5Observations() {
        this.clear();
    }

    /**
     * 現在値と保存値を共有するパネルを接続する。所有権は受け取らない。
     */
    void setPanel(DrawElliotPanel *fromPanel) {
        this.panel = fromPanel;
    }

    /**
     * 観測配列を更新する前に呼び、H1代表の添字を次の参照時に再構築する。
     * 通貨強弱だけの更新・描画・選択変更では無効化しない。
     */
    void invalidateHourRepresentatives() {
        this.hourRepresentativesReady = false;
    }

    /**
     * 更新区間に選択時刻が含まれる場合、保存パネルの組み立て結果を無効にする。
     * 範囲省略時は常に無効化し、次の参照まで表示中の保存値は保持する。
     */
    void invalidateSavedPanel(const datetime fromStart = 0, const datetime fromEnd = 0) {
        if (this.savedPanelData.savedTime >= fromStart
                && (fromEnd <= 0 || this.savedPanelData.savedTime < fromEnd)) {
            this.savedPanelReady = false;
        }
    }

    /**
     * 前後操作を、描画済み観測のキャッシュへ適用する。
     */
    bool navigatePanel(const M5ObservationHistoryRecord &fromRecords[], const int fromDirection,
            const int fromDigits) {
        if (this.panel == NULL || !this.panel.isSavedMode() || this.panel.getSavedAlertId() > 0) {
            return false;
        }

        int targetIndex = this.findAdjacentRecordIndex(fromRecords, this.panel.getSavedTime(), fromDirection);
        if (targetIndex < 0) {
            return false;
        }

        this.showRecord(fromRecords, targetIndex, fromDigits);

        return true;
    }

    /**
     * 目印・状態表示・詳細を消去し、選択を解除する。
     */
    void clear() {
        this.markerObjects.clear();
        this.clearHover();
        if (this.prefix != "") {
            ObjectsDeleteAll(this.chartId, this.prefix, 0, -1);
        }

        this.selectedTime = 0;
        this.hoverTime = 0;
        this.markerCount = 0;
        this.mouseX = -1;
        this.mouseY = -1;
        ArrayFree(this.markerXs);
        ArrayFree(this.markerYs);
        ArrayFree(this.markerIndexes);
        ArrayFree(this.markerRates);
        this.markerRateCount = 0;
        ArrayFree(this.hourRepresentativeIndexes);
        this.hourRepresentativeCount = 0;
        this.hourRecordCount = 0;
        this.invalidateHourRepresentatives();
        this.invalidateSavedPanel();
    }

    /**
     * 表示範囲のキャッシュだけを描画し、同じ時刻の目印は変更した設定だけを更新する。
     * 選択は同じM5時刻が残る場合に維持し、不要になった目印だけを削除する。
     *
     * @param fromRecords 表示する時刻順の観測。idが0の行は未収録。
     * @param fromStatus DB読取状態と対象Runの説明。
     * @param fromDigits チャート銘柄の価格桁数。
     * @return 表示範囲内のオブジェクト作成に成功した場合true。
     */
    bool draw(const M5ObservationHistoryRecord &fromRecords[], const string fromStatus,
            const int fromDigits) {
        if (this.prefix == "") {
            return false;
        }

        this.markerCount = 0;
        this.drawingSucceeded = true;
        int width = (int)ChartGetInteger(this.chartId, CHART_WIDTH_IN_PIXELS, 0);
        int height = (int)ChartGetInteger(this.chartId, CHART_HEIGHT_IN_PIXELS, 0);
        this.chartWidth = width;
        this.chartHeight = height;
        if (width <= 0 || height <= 0) {
            this.markerObjects.clear();
            this.clearHover();

            return false;
        }

        int recordCount = ArraySize(fromRecords);
        if (ArrayResize(this.markerXs, recordCount) != recordCount
                || ArrayResize(this.markerYs, recordCount) != recordCount
                || ArrayResize(this.markerIndexes, recordCount) != recordCount) {
            this.markerObjects.clear();
            this.clearHover();

            return false;
        }

        ENUM_TIMEFRAMES period = ChartPeriod(this.chartId);
        if (period == PERIOD_H1 && !this.prepareHourRepresentatives(fromRecords)) {
            this.markerObjects.clear();
            this.clearHover();

            return false;
        }

        this.markerObjects.begin(this.chartId);
        this.selectedTime = 0;
        if (this.panel != NULL && this.panel.isSavedMode() && this.panel.getSavedAlertId() == 0) {
            this.selectedTime = this.panel.getSavedTime();
        }

        string symbol = ChartSymbol(this.chartId);
        bool ratesReady = this.prepareMarkerRates(fromRecords, symbol, period);
        int selectedIndex = this.findRecordIndex(fromRecords, this.selectedTime);
        if (ratesReady && period != PERIOD_H1) {
            for (int i = 0; i < recordCount; i++) {
                this.drawMarker(fromRecords[i], i, width, height, period);
            }
        }

        if (ratesReady && period == PERIOD_H1) {
            for (int i = 0; i < this.hourRepresentativeCount; i++) {
                int markerIndex = this.hourRepresentativeIndexes[i];
                this.drawMarker(fromRecords[markerIndex], markerIndex, width, height, period);
            }
        }

        this.prepareMarkerSearch();
        string status = "M5保存: " + fromStatus;
        int statusY = MathMax(20, height - 142);
        this.drawLabel("Status", this.shorten(status, MathMax(8, (width - 24) / 11)),
            12, statusY, 8, clrSilver, this.shorten(status, 159), 8);
        bool markersFinished = this.markerObjects.finish();
        this.drawingSucceeded = markersFinished && this.drawingSucceeded;
        if (this.panel != NULL) {
            this.panel.beginDrawBatch();
            this.panel.requestBringToFront();
            if (this.panel.isSavedMode() && this.panel.getSavedAlertId() == 0
                    && this.savedPanelData.savedTime == this.panel.getSavedTime()) {
                if (selectedIndex >= 0) {
                    this.prepareSavedPanelData(fromRecords[selectedIndex], fromDigits);
                }

                this.updatePanelNavigation(fromRecords);
                if (selectedIndex < 0) {
                    this.savedPanelData.hint += " / 選択時刻は表示範囲外、または読込待ち";
                }

                this.panel.updateSaved(this.savedPanelData);
            } else {
                this.panel.draw();
            }

            this.panel.endDrawBatch();
        }

        this.onMouseMove(this.mouseX, this.mouseY, fromRecords, true);

        return this.drawingSucceeded;
    }

    /**
     * 保存マーカーの選択を共通パネルへ渡す。DBは参照しない。
     */
    bool onObjectClick(const string fromObjectName, const M5ObservationHistoryRecord &fromRecords[],
            const string fromStatus, const int fromDigits) {
        if (this.panel == NULL || this.prefix == ""
                || StringFind(fromObjectName, this.prefix + "Marker-") != 0) {
            return false;
        }

        datetime recordTime = (datetime)StringToInteger(StringSubstr(fromObjectName,
            StringLen(this.prefix + "Marker-")));
        if (recordTime <= 0 || fromObjectName != this.markerName(recordTime)) {
            return false;
        }

        int recordIndex = this.findRecordIndex(fromRecords, recordTime);
        if (recordIndex < 0) {
            return false;
        }

        this.showRecord(fromRecords, recordIndex, fromDigits);

        return true;
    }

    /**
     * キャッシュ済み目印座標だけでホバー対象を探し、保存波動の色付き説明を更新する。
     * 固定詳細を表示している間は、背後の目印によるホバー表示を抑止する。
     *
     * @param fromRefresh 同じ対象でも内容と位置を更新する場合true。
     * @return ホバーパネルを更新または非表示にした場合true。
     */
    bool onMouseMove(const int fromX, const int fromY,
            const M5ObservationHistoryRecord &fromRecords[], const bool fromRefresh = false) {
        this.mouseX = fromX;
        this.mouseY = fromY;
        int markerIndex = -1;
        bool overHover = !fromRefresh && this.hoverTime > 0
            && fromX >= this.hoverLeft && fromX < this.hoverLeft + this.hoverWidth
            && fromY >= this.hoverTop && fromY < this.hoverTop + this.hoverHeight;
        bool overPanel = false;
        bool savedPanelVisible = false;
        if (this.panel != NULL) {
            overPanel = this.panel.containsPoint(fromX, fromY);
            savedPanelVisible = this.panel.isVisible() && this.panel.isSavedMode();
        }

        if (!overHover && !overPanel && !savedPanelVisible && fromX >= 0 && fromX < this.chartWidth
                && fromY >= 0 && fromY < this.chartHeight) {
            markerIndex = this.findNearestMarker(fromX, fromY);
        }

        datetime nextTime = 0;
        int recordIndex = -1;
        if (markerIndex >= 0) {
            recordIndex = this.markerIndexes[markerIndex];
            if (recordIndex >= 0 && recordIndex < ArraySize(fromRecords)) {
                nextTime = fromRecords[recordIndex].barTime;
            }
        }
        if (nextTime == this.hoverTime && (!fromRefresh || nextTime <= 0)) {
            return false;
        }

        bool changed = this.hoverTime > 0;
        if (nextTime > 0 && this.drawHover(fromRecords[recordIndex],
                this.markerXs[markerIndex], this.markerYs[markerIndex])) {
            this.hoverTime = nextTime;
            changed = true;
        } else {
            this.clearHover();
        }

        return changed;
    }

    /**
     * 全7時間足と観測時刻を優先し、長い波動ラベルだけを縮めた説明を返す。
     * 波方向の矢印は保存済みWave方向を用い、売買分析方向から推測しない。
     *
     * @return 最大159文字の目印用ツールチップ。
     */
    static string formatTooltip(const M5ObservationHistoryRecord &fromRecord) {
        string stamp = "SRV " + ElliotPanelSavedAdapter::timeText(fromRecord.barTime);
        if (fromRecord.jstTime > 0) {
            stamp = "JST " + ElliotPanelSavedAdapter::timeText(fromRecord.jstTime);
        }

        if (fromRecord.id <= 0) {
            return "M5保存情報: 記録なし\n" + stamp + "\nクリックで詳細";
        }

        string header = "M5保存 " + stamp;
        string tail = "\n取得 SRV " + ElliotPanelSavedAdapter::timeText(fromRecord.captureTime);
        string result = "";
        for (int i = 10; i >= 1; i--) {
            result = header;
            for (int j = 0; j < 7; j++) {
                result += "\n" + ElliotPanelSavedAdapter::frameName(j) + " " + waveText(fromRecord.frames[j], i);
            }

            result += tail;
            if (StringLen(result) <= 159) {
                return result;
            }
        }

        return shorten(result, 159);
    }

private:
    /** 描画先チャート。 */
    long chartId;

    /** このインスタンスだけが使用するオブジェクト接頭辞。 */
    string prefix;

    /** 目印と状態表示の名前・送信済み設定。 */
    DrawChartObjectRegistry markerObjects;

    /** ホバー表示の名前・送信済み設定。不要になった項目だけを削除する。 */
    DrawChartObjectRegistry hoverObjects;

    /** 詳細表示中のM5バー開始時刻。0は未選択。 */
    datetime selectedTime;

    /** 共通パネル。所有権は通常版のコントローラーが持つ。 */
    DrawElliotPanel *panel;

    /** 選択済み保存値。表示範囲外でも現在値に差し替えない。 */
    ElliotPanelData savedPanelData;

    /** 選択した観測のパネル組み立て結果が有効な場合true。 */
    bool savedPanelReady;

    /** 保存パネルを組み立てたチャート銘柄。 */
    string savedPanelSymbol;

    /** 保存パネルを組み立てたチャート時間足。 */
    ENUM_TIMEFRAMES savedPanelPeriod;

    /** 保存パネルを組み立てた価格桁数。 */
    int savedPanelDigits;

    /** ホバー表示中のM5バー開始時刻。0は未表示。 */
    datetime hoverTime;

    /** 描画済み目印の横座標。 */
    int markerXs[];

    /** 描画済み目印の縦座標。 */
    int markerYs[];

    /** 描画済み目印に対応する観測キャッシュの添字。 */
    int markerIndexes[];

    /** 有効な描画済み目印の数。 */
    int markerCount;

    /** H1足ごとの代表観測の添字。未記録の時間帯は先頭枠を保持する。 */
    int hourRepresentativeIndexes[];

    /** H1代表一覧の有効件数。 */
    int hourRepresentativeCount;

    /** H1代表一覧を作った時点の観測配列件数。 */
    int hourRecordCount;

    /** 観測更新後のH1代表一覧が構築済みの場合true。 */
    bool hourRepresentativesReady;

    /** 今回の描画済みX座標が昇順の場合true。同じX座標は許可する。 */
    bool markerXsSorted;

    /** 描画内で共有するチャート足の時刻・安値。古い足から格納する。 */
    MqlRates markerRates[];

    /** 今回取得できたチャート足の本数。取得失敗時は0。 */
    int markerRateCount;

    /** 価格取得時の銘柄。 */
    string markerRateSymbol;

    /** 価格取得時の時間足。 */
    ENUM_TIMEFRAMES markerRatePeriod;

    /** 価格取得範囲の開始時刻。 */
    datetime markerRateStart;

    /** 価格取得範囲の終了時刻。 */
    datetime markerRateEnd;

    /** 全体取得前の系列最新足時刻。新足と巻戻りを検知する。 */
    datetime markerRateLastBar;

    /** 全体取得前の系列先頭時刻。 */
    datetime markerRateFirstBar;

    /** 全体取得前の系列本数。履歴追加・削除を検知する。 */
    long markerRateSeriesCount;

    /** 全体取得時の単調増加ミリ秒。履歴修正を定期的に取り直す。 */
    ulong markerRateRefreshTick;

    /** 最後に描画したメインチャートの幅。 */
    int chartWidth;

    /** 最後に描画したメインチャートの高さ。 */
    int chartHeight;

    /** 再描画時にもホバー位置を維持するための最終マウス横座標。 */
    int mouseX;

    /** 再描画時にもホバー位置を維持するための最終マウス縦座標。 */
    int mouseY;

    /** ホバーパネルが覆う領域の左端。 */
    int hoverLeft;

    /** ホバーパネルが覆う領域の上端。 */
    int hoverTop;

    /** ホバーパネルが覆う領域の幅。 */
    int hoverWidth;

    /** ホバーパネルが覆う領域の高さ。 */
    int hoverHeight;

    /** 今回の描画中にオブジェクト設定が成功している場合true。 */
    bool drawingSucceeded;

    /**
     * 描画後に一度だけX座標順を確認し、マウス移動時の探索方法を決める。
     */
    void prepareMarkerSearch() {
        this.markerXsSorted = true;
        for (int i = 1; i < this.markerCount; i++) {
            if (this.markerXs[i] < this.markerXs[i - 1]) {
                this.markerXsSorted = false;
                return;
            }
        }
    }

    /**
     * 昇順のX座標から左右8px以内だけを距離判定する。順序が崩れた場合は全件確認する。
     * 同距離なら描画順の先頭を優先し、従来の正方形の判定範囲を維持する。
     *
     * @return 最も近い描画済み目印の添字。該当しなければ-1。
     */
    int findNearestMarker(const int fromX, const int fromY) {
        int startIndex = 0;
        if (this.markerXsSorted) {
            int endIndex = this.markerCount;
            while (startIndex < endIndex) {
                int middleIndex = startIndex + (endIndex - startIndex) / 2;
                if (this.markerXs[middleIndex] < fromX - 8) {
                    startIndex = middleIndex + 1;
                } else {
                    endIndex = middleIndex;
                }
            }
        }

        int nearestIndex = -1;
        int nearestDistance = 129;
        for (int i = startIndex; i < this.markerCount; i++) {
            if (this.markerXsSorted && this.markerXs[i] > fromX + 8) {
                break;
            }

            int distanceX = fromX - this.markerXs[i];
            int distanceY = fromY - this.markerYs[i];
            if (MathAbs(distanceX) > 8 || MathAbs(distanceY) > 8) {
                continue;
            }

            int distance = distanceX * distanceX + distanceY * distanceY;
            if (distance < nearestDistance) {
                nearestIndex = i;
                nearestDistance = distance;
            }
        }

        return nearestIndex;
    }

    /**
     * 目印の名前を保存時刻から生成する。
     */
    string markerName(const datetime fromTime) {
        return this.prefix + "Marker-" + IntegerToString((long)fromTime);
    }

    /**
     * 時刻昇順の表示用観測配列から完全一致する時刻を二分探索する。
     * 未記録枠も対象とし、対象なし・未選択時は-1を返す。
     */
    int findRecordIndex(const M5ObservationHistoryRecord &fromRecords[], const datetime fromTime) {
        if (fromTime <= 0) {
            return -1;
        }

        int leftIndex = 0;
        int rightIndex = ArraySize(fromRecords) - 1;
        while (leftIndex <= rightIndex) {
            int middleIndex = leftIndex + (rightIndex - leftIndex) / 2;
            datetime recordTime = fromRecords[middleIndex].barTime;
            if (recordTime == fromTime) {
                return middleIndex;
            }

            if (recordTime < fromTime) {
                leftIndex = middleIndex + 1;
            } else {
                rightIndex = middleIndex - 1;
            }
        }

        return -1;
    }

    /**
     * 前後を共通検索し、指定方向の移動先を返す。
     *
     * @param fromDirection 古い観測は-1、新しい観測は1。
     * @return 対象のキャッシュ添字。移動先がなければ-1。
     */
    int findAdjacentRecordIndex(const M5ObservationHistoryRecord &fromRecords[],
            const datetime fromTime, const int fromDirection) {
        if (fromTime <= 0 || (fromDirection != -1 && fromDirection != 1)) {
            return -1;
        }

        int previousIndex = -1;
        int nextIndex = -1;
        this.findAdjacentRecordIndexes(fromRecords, fromTime, previousIndex, nextIndex);
        if (fromDirection < 0) {
            return previousIndex;
        }

        return nextIndex;
    }

    /**
     * 前後の移動先を1回の走査で求める。移動先がなければ各出力を-1にする。
     * M1/M5は描画済み目印、H1は代表一覧を使い、未記録と同じH1足を除外する。
     * @param fromPreviousIndex 古い側で最も近い観測の添字を返す。
     * @param fromNextIndex 新しい側で最も近い観測の添字を返す。
     */
    void findAdjacentRecordIndexes(const M5ObservationHistoryRecord &fromRecords[],
            const datetime fromTime, int &fromPreviousIndex, int &fromNextIndex) {
        fromPreviousIndex = -1;
        fromNextIndex = -1;
        if (fromTime <= 0) {
            return;
        }

        int count = MathMin(this.markerCount, ArraySize(this.markerIndexes));
        bool hourly = ChartPeriod(this.chartId) == PERIOD_H1;
        datetime comparisonTime = fromTime;
        if (hourly) {
            if (!this.prepareHourRepresentatives(fromRecords)) {
                return;
            }

            count = this.hourRepresentativeCount;
            comparisonTime = fromTime / 3600 * 3600;
        }

        datetime previousTime = 0;
        datetime nextTime = 0;
        for (int i = 0; i < count; i++) {
            int recordIndex = i;
            if (hourly) {
                recordIndex = this.hourRepresentativeIndexes[i];
            } else {
                recordIndex = this.markerIndexes[i];
            }
            if (recordIndex < 0 || recordIndex >= ArraySize(fromRecords)) {
                continue;
            }
            if (fromRecords[recordIndex].id <= 0 || fromRecords[recordIndex].barTime <= 0) {
                continue;
            }

            datetime recordTime = fromRecords[recordIndex].barTime;
            if (hourly) {
                recordTime = recordTime / 3600 * 3600;
            }

            if (recordTime < comparisonTime) {
                if (fromPreviousIndex < 0 || recordTime > previousTime) {
                    fromPreviousIndex = recordIndex;
                    previousTime = recordTime;
                }
            } else if (recordTime > comparisonTime) {
                if (fromNextIndex < 0 || recordTime < nextTime) {
                    fromNextIndex = recordIndex;
                    nextTime = recordTime;
                }
            }
        }
    }

    /**
     * 前後の保存済み観測との間隔が5分を超える場合だけ、移動間隔を明示する。
     */
    static string navigationGapText(const datetime fromTime, const datetime fromPreviousTime,
            const datetime fromNextTime) {
        string result = "";
        if (fromPreviousTime > 0 && fromTime - fromPreviousTime > 300) {
            result = "前まで " + IntegerToString((long)(fromTime - fromPreviousTime) / 60) + "分";
        }
        if (fromNextTime > 0 && fromNextTime - fromTime > 300) {
            if (result != "") {
                result += " / ";
            }

            result += "次まで " + IntegerToString((long)(fromNextTime - fromTime) / 60) + "分";
        }

        return result;
    }

    /**
     * 観測更新後だけH1足ごとの代表を構築し、描画・前後操作で共用する。
     * 同じ件数での差し替えは呼出側のinvalidateHourRepresentativesで検知する。
     */
    bool prepareHourRepresentatives(const M5ObservationHistoryRecord &fromRecords[]) {
        int recordCount = ArraySize(fromRecords);
        if (this.hourRepresentativesReady && this.hourRecordCount == recordCount) {
            return true;
        }

        this.hourRepresentativesReady = false;
        this.hourRepresentativeCount = 0;
        if (ArrayResize(this.hourRepresentativeIndexes, recordCount) != recordCount) {
            return false;
        }

        for (int i = 0; i < recordCount; i++) {
            int recordIndex = hourRepresentativeIndex(fromRecords, i);
            if (recordIndex >= 0) {
                this.hourRepresentativeIndexes[this.hourRepresentativeCount] = recordIndex;
                this.hourRepresentativeCount++;
            }
        }

        this.hourRecordCount = recordCount;
        this.hourRepresentativesReady = true;

        return true;
    }

    /**
     * H1枠の先頭で最後に取得した保存観測を選ぶ。残りの枠からは描画しない。
     * 全枠未収録なら先頭を「?」に使う。前後操作でも同じ代表選択を使用する。
     */
    static int hourRepresentativeIndex(const M5ObservationHistoryRecord &fromRecords[], const int fromIndex) {
        if (fromIndex < 0 || fromIndex >= ArraySize(fromRecords)) {
            return -1;
        }

        datetime hour = fromRecords[fromIndex].barTime / 3600 * 3600;
        if (fromIndex > 0 && fromRecords[fromIndex - 1].barTime / 3600 * 3600 == hour) {
            return -1;
        }

        int selected = fromIndex;
        datetime selectedTime = 0;
        for (int i = fromIndex; i < ArraySize(fromRecords); i++) {
            if (fromRecords[i].barTime / 3600 * 3600 != hour) {
                break;
            }
            if (fromRecords[i].id <= 0) {
                continue;
            }

            datetime captureTime = fromRecords[i].captureTime;
            if (captureTime <= 0) {
                captureTime = fromRecords[i].barTime;
            }
            if (fromRecords[selected].id <= 0 || captureTime > selectedTime
                    || (captureTime == selectedTime && fromRecords[i].id > fromRecords[selected].id)) {
                selected = i;
                selectedTime = captureTime;
            }
        }

        return selected;
    }

    /**
     * 保存マーカーに必要なチャート足を時刻範囲で一括取得する。H1はH1系列だけを取得する。
     * 同じ範囲・系列は再利用し、含まれる未確定足だけ描画ごとに取り直す。
     * 系列変更・60秒経過時は全体を更新する。取得失敗時は前回値を使用しない。
     */
    bool prepareMarkerRates(const M5ObservationHistoryRecord &fromRecords[], const string fromSymbol,
            const ENUM_TIMEFRAMES fromPeriod) {
        datetime startTime = 0;
        datetime endTime = 0;
        for (int i = 0; i < ArraySize(fromRecords); i++) {
            datetime markerTime = fromRecords[i].barTime;
            if (markerTime <= 0) {
                continue;
            }

            if (fromPeriod == PERIOD_H1) {
                markerTime = markerTime / 3600 * 3600;
            }
            if (startTime == 0 || markerTime < startTime) {
                startTime = markerTime;
            }
            if (markerTime > endTime) {
                endTime = markerTime;
            }
        }

        if (startTime <= 0 || endTime < startTime) {
            this.markerRateCount = 0;

            return false;
        }

        datetime lastBar = (datetime)SeriesInfoInteger(fromSymbol, fromPeriod, SERIES_LASTBAR_DATE);
        datetime firstBar = (datetime)SeriesInfoInteger(fromSymbol, fromPeriod, SERIES_FIRSTDATE);
        long seriesCount = SeriesInfoInteger(fromSymbol, fromPeriod, SERIES_BARS_COUNT);
        bool synchronized = SeriesInfoInteger(fromSymbol, fromPeriod, SERIES_SYNCHRONIZED) != 0;
        ulong currentTick = GetTickCount64();
        bool reusable = synchronized && lastBar > 0 && firstBar > 0 && seriesCount > 0
            && this.markerRateCount > 0 && this.markerRateSymbol == fromSymbol
            && this.markerRatePeriod == fromPeriod && this.markerRateStart == startTime
            && this.markerRateEnd == endTime && this.markerRateLastBar == lastBar
            && this.markerRateFirstBar == firstBar && this.markerRateSeriesCount == seriesCount
            && currentTick >= this.markerRateRefreshTick
            && currentTick - this.markerRateRefreshTick < 60000;
        if (reusable) {
            if (lastBar >= startTime && lastBar <= endTime) {
                int rateIndex = this.findMarkerRateIndex(lastBar);
                if (rateIndex >= 0) {
                    MqlRates latestRate[1];
                    if (CopyRates(fromSymbol, fromPeriod, lastBar, 1, latestRate) != 1
                            || latestRate[0].time != lastBar) {
                        this.markerRateCount = 0;

                        return false;
                    }

                    this.markerRates[rateIndex] = latestRate[0];

                    return true;
                }
                // 前回取得時に最新足が不足していた場合は、範囲全体を取り直す。
            } else {
                return true;
            }
        }

        this.markerRateCount = 0;
        int copied = CopyRates(fromSymbol, fromPeriod, startTime, endTime, this.markerRates);
        if (copied <= 0 || copied > ArraySize(this.markerRates)) {
            return false;
        }

        this.markerRateCount = copied;
        this.markerRateSymbol = fromSymbol;
        this.markerRatePeriod = fromPeriod;
        this.markerRateStart = startTime;
        this.markerRateEnd = endTime;
        this.markerRateLastBar = lastBar;
        this.markerRateFirstBar = firstBar;
        this.markerRateSeriesCount = seriesCount;
        this.markerRateRefreshTick = currentTick;
        if (!synchronized) {
            this.markerRateSeriesCount = 0;
        }

        return true;
    }

    /**
     * 一括取得した昇順の時刻から完全一致する足だけを探す。履歴の隙間を近隣足で補わない。
     */
    int findMarkerRateIndex(const datetime fromTime) {
        int left = 0;
        int right = this.markerRateCount - 1;
        while (left <= right) {
            int middle = left + (right - left) / 2;
            if (this.markerRates[middle].time == fromTime) {
                return middle;
            }
            if (this.markerRates[middle].time < fromTime) {
                left = middle + 1;
            } else {
                right = middle - 1;
            }
        }

        return -1;
    }

    /**
     * 共有したチャート足の安値を画面座標へ変換し、その下へ目印を配置する。
     * 保存値の価格や波動にはチャートの現在値を混ぜない。
     */
    bool drawMarker(const M5ObservationHistoryRecord &fromRecord, const int fromIndex,
            const int fromWidth, const int fromHeight, const ENUM_TIMEFRAMES fromPeriod) {
        if (fromRecord.barTime <= 0) {
            return false;
        }

        datetime markerTime = fromRecord.barTime;
        int frameIndex = 6;
        if (fromPeriod == PERIOD_H1) {
            markerTime = markerTime / 3600 * 3600;
            frameIndex = 4;
        }

        int rateIndex = this.findMarkerRateIndex(markerTime);
        if (rateIndex < 0) {
            return false;
        }

        double low = this.markerRates[rateIndex].low;
        int positionX = 0;
        int positionY = 0;
        if (low <= 0.0 || !ChartTimePriceToXY(this.chartId, 0, markerTime, low,
                positionX, positionY) || positionX < 5 || positionX >= fromWidth - 6) {
            return false;
        }

        positionY = MathMax(18, MathMin(fromHeight - 24, positionY + 12));
        string text = "●";
        color markerColor = clrSilver;
        if (fromRecord.id <= 0) {
            text = "?";
            markerColor = clrDimGray;
        } else {
            if (fromRecord.isPreviousRun) {
                text = "○";
            }

            markerColor = waveColor(fromRecord.frames[frameIndex]);
        }
        if (fromRecord.barTime == this.selectedTime
                || (fromPeriod == PERIOD_H1 && this.selectedTime > 0
                    && this.selectedTime / 3600 * 3600 == markerTime)) {
            markerColor = clrGold;
        }

        if (!this.drawLabel("Marker-" + IntegerToString((long)fromRecord.barTime), text,
                positionX, positionY, 9, markerColor, "\n", 10, ANCHOR_CENTER)) {
            return false;
        }

        this.markerXs[this.markerCount] = positionX;
        this.markerYs[this.markerCount] = positionY;
        this.markerIndexes[this.markerCount] = fromIndex;
        this.markerCount++;

        return true;
    }

    /**
     * ホバー専用の描画要素と表示時刻を解除する。
     */
    void clearHover() {
        this.hoverObjects.clear();
        this.hoverTime = 0;
    }

    /**
     * ホバーの描画要素を再利用し、内容・位置の差分と不要になった項目だけを更新する。
     */
    bool drawHover(const M5ObservationHistoryRecord &fromRecord, const int fromX, const int fromY) {
        int panelWidth = MathMin(460, this.chartWidth - 16);
        int panelHeight = 310;
        if (this.chartHeight < panelHeight + 16) {
            panelHeight = 220;
        }
        if (fromRecord.id <= 0 || this.chartHeight < panelHeight + 16) {
            panelHeight = 100;
        }
        if (panelWidth < 180 || this.chartHeight < panelHeight + 16) {
            return false;
        }

        int left = fromX + 16;
        int top = MathMax(8, MathMin(this.chartHeight - panelHeight - 8, fromY - 12));
        if (left + panelWidth > this.chartWidth - 8) {
            if (fromX - panelWidth - 16 >= 8) {
                left = fromX - panelWidth - 16;
            } else if (fromY + panelHeight + 16 <= this.chartHeight - 8) {
                left = MathMax(8, MathMin(this.chartWidth - panelWidth - 8, fromX - panelWidth / 2));
                top = fromY + 16;
            } else if (fromY - panelHeight - 16 >= 8) {
                left = MathMax(8, MathMin(this.chartWidth - panelWidth - 8, fromX - panelWidth / 2));
                top = fromY - panelHeight - 16;
            } else {
                int rightSpace = this.chartWidth - fromX - 24;
                int leftSpace = fromX - 24;
                panelWidth = MathMax(rightSpace, leftSpace);
                if (panelWidth < 180) {
                    return false;
                }

                if (leftSpace > rightSpace) {
                    left = 8;
                }
            }
        }

        int textLimit = MathMax(8, (panelWidth - 20) / 12);
        bool previousSucceeded = this.drawingSucceeded;
        this.drawingSucceeded = true;
        if (!this.hoverObjects.isEmpty() && ObjectFind(this.chartId, this.prefix + "HoverBackground") < 0) {
            // 背景だけが削除された場合は、文字を覆わない作成順で復元する。
            this.clearHover();
        }

        this.hoverObjects.begin(this.chartId);
        this.drawBackground(left, top, panelWidth, panelHeight, "HoverBackground", 30);
        string title = "M5保存波動 / " + ElliotPanelSavedAdapter::sourceText(fromRecord);
        if (ChartPeriod(this.chartId) == PERIOD_H1) {
            title = "MN1～H1波動［M5保存］ / " + ElliotPanelSavedAdapter::sourceText(fromRecord);
        }
        this.drawLabel("HoverTitle", shorten(title, textLimit), left + 10, top + 8,
            9, clrWhiteSmoke, title, 31);
        string stamp = "SRV " + ElliotPanelSavedAdapter::timeText(fromRecord.barTime);
        if (fromRecord.jstTime > 0) {
            stamp = "JST " + ElliotPanelSavedAdapter::timeText(fromRecord.jstTime);
        }

        this.drawLabel("HoverTime", shorten(stamp, textLimit), left + 10, top + 28,
            9, clrSilver, "\n", 31);
        if (panelHeight == 100) {
            string explanation = "7足表示にはチャートを広げてください";
            if (fromRecord.id <= 0) {
                explanation = "このM5時刻の記録はありません";
                if (ChartPeriod(this.chartId) == PERIOD_H1) {
                    explanation = "このH1時間内のM5保存観測はありません";
                }
            }

            this.drawLabel("HoverMessage", shorten(explanation, textLimit), left + 10, top + 50,
                9, clrSilver, "\n", 31);
        } else {
            string capture = "取得 SRV " + ElliotPanelSavedAdapter::timeText(fromRecord.captureTime);
            this.drawLabel("HoverCapture", shorten(capture, textLimit), left + 10, top + 46,
                8, clrSilver, "\n", 31);
            int firstFrame = 0;
            int frameEnd = 7;
            if (ChartPeriod(this.chartId) == PERIOD_H1) {
                frameEnd = 5;
            }

            for (int i = firstFrame; i < frameEnd; i++) {
                string text = ElliotPanelSavedAdapter::frameName(i) + "  "
                    + waveText(fromRecord.frames[i], textLimit - 6);
                this.drawLabel("HoverFrame" + IntegerToString(i), text,
                    left + 10, top + 66 + (i - firstFrame) * 18, 9, waveColor(fromRecord.frames[i]), "\n", 31);
            }

            if (panelHeight >= 310) {
                this.drawStrengthTable(fromRecord.strength, "HoverStrength", left + 10, top + 198,
                    panelWidth - 20, 9, 31, true);
            }
        }

        string hint = "クリックで詳細を固定表示";
        if (panelHeight == 220) {
            hint = "クリック詳細で通貨強弱を確認";
        }

        this.drawLabel("HoverHint", shorten(hint, textLimit),
            left + 10, top + panelHeight - 21, 8, clrSilver, "\n", 31);

        bool hoverFinished = this.hoverObjects.finish();
        bool hoverSucceeded = this.drawingSucceeded && hoverFinished;
        this.drawingSucceeded = previousSucceeded && hoverSucceeded;
        if (!hoverSucceeded) {
            this.clearHover();
        } else {
            this.hoverLeft = left;
            this.hoverTop = top;
            this.hoverWidth = panelWidth;
            this.hoverHeight = panelHeight;
        }

        return hoverSucceeded;
    }

    /**
     * 選択・更新通知・表示条件が変わった場合だけ保存パネルのデータを組み立てる。
     */
    void prepareSavedPanelData(const M5ObservationHistoryRecord &fromRecord, const int fromDigits) {
        string symbol = ChartSymbol(this.chartId);
        ENUM_TIMEFRAMES period = ChartPeriod(this.chartId);
        if (this.savedPanelReady && this.savedPanelData.savedTime == fromRecord.barTime
                && this.savedPanelSymbol == symbol && this.savedPanelPeriod == period
                && this.savedPanelDigits == fromDigits) {
            return;
        }

        ElliotPanelSavedAdapter::build(fromRecord, symbol, fromDigits, this.savedPanelData);
        if (period == PERIOD_H1) {
            ElliotPanelSavedAdapter::keepH1(this.savedPanelData);
        }

        this.savedPanelSymbol = symbol;
        this.savedPanelPeriod = period;
        this.savedPanelDigits = fromDigits;
        this.savedPanelReady = true;
    }

    /**
     * 選択した保存値の表示データを受け取り、前後移動とホバー状態を更新して表示する。
     */
    void showRecord(const M5ObservationHistoryRecord &fromRecords[], const int fromIndex,
            const int fromDigits) {
        this.prepareSavedPanelData(fromRecords[fromIndex], fromDigits);
        this.updatePanelNavigation(fromRecords);
        this.selectedTime = fromRecords[fromIndex].barTime;
        this.clearHover();
        this.panel.showSaved(this.savedPanelData);
    }

    /**
     * 保存値を保持したまま、表示範囲で前後移動できるか更新する。
     */
    void updatePanelNavigation(const M5ObservationHistoryRecord &fromRecords[]) {
        this.savedPanelData.hint = "前・次：表示範囲内 / 行選択で詳細 / M1は未収録";
        int previousIndex = -1;
        int nextIndex = -1;
        this.findAdjacentRecordIndexes(fromRecords, this.savedPanelData.savedTime, previousIndex, nextIndex);
        this.savedPanelData.canPrevious = previousIndex >= 0;
        this.savedPanelData.canNext = nextIndex >= 0;
        datetime previousTime = 0;
        datetime nextTime = 0;
        if (previousIndex >= 0) {
            previousTime = fromRecords[previousIndex].barTime;
        }
        if (nextIndex >= 0) {
            nextTime = fromRecords[nextIndex].barTime;
        }

        datetime comparisonTime = this.savedPanelData.savedTime;
        if (ChartPeriod(this.chartId) == PERIOD_H1) {
            comparisonTime = comparisonTime / 3600 * 3600;
            previousTime = previousTime / 3600 * 3600;
            nextTime = nextTime / 3600 * 3600;
            this.savedPanelData.hint = "前・次：H1足単位（読込範囲内） / 行選択で詳細";
            string hourlyGap = navigationGapText(comparisonTime, previousTime, nextTime);
            if (hourlyGap != "") {
                this.savedPanelData.hint += " / " + hourlyGap;
            }

            return;
        }

        string gap = navigationGapText(comparisonTime, previousTime, nextTime);
        if (gap != "") {
            this.savedPanelData.hint = gap + " / M1は未収録";
        }
    }

    /**
     * 観測と同じM5時刻の通貨強弱を、両順位・順位差・前M5比の2行で表示する。
     */
    void drawStrengthTable(const M5ObservationHistoryStrength &fromStrength, const string fromKey,
            const int fromX, const int fromY, const int fromWidth, const int fromSize,
            const long fromZOrder, const bool fromHover) {
        string tooltip = "同じM5時刻の通貨強弱DB履歴です。観測保存時点の値とは限りません。";
        if (fromStrength.runId > 0) {
            tooltip += "\n通貨強弱 Run " + IntegerToString(fromStrength.runId);
        }
        if (fromHover) {
            tooltip = "\n";
        }

        string title = ElliotPanelSavedAdapter::strengthTitle(fromStrength);
        this.drawLabel(fromKey + "Title", fitText(title, fromWidth, fromSize),
            fromX, fromY, fromSize, clrWhiteSmoke, tooltip, fromZOrder);
        string status = ElliotPanelSavedAdapter::strengthStatusText(fromStrength);
        if (status != "") {
            this.drawLabel(fromKey + "Status", fitText(status, fromWidth, fromSize),
                fromX, fromY + 28, fromSize, clrSilver, tooltip, fromZOrder);

            return;
        }
        if (fromWidth < 340) {
            this.drawLabel(fromKey + "Small", fitText("通貨強弱はクリック詳細で確認", fromWidth, fromSize),
                fromX, fromY + 28, fromSize, clrSilver, tooltip, fromZOrder);

            return;
        }

        int columnWidths[5];
        columnWidths[0] = fromWidth * 22 / 100;
        columnWidths[1] = fromWidth * 18 / 100;
        columnWidths[2] = fromWidth * 18 / 100;
        columnWidths[3] = fromWidth * 18 / 100;
        columnWidths[4] = fromWidth - columnWidths[0] - columnWidths[1] - columnWidths[2] - columnWidths[3];
        string headers[5];
        headers[0] = "期間";
        headers[1] = fromStrength.baseCurrency;
        headers[2] = fromStrength.quoteCurrency;
        headers[3] = "順位差";
        headers[4] = "前M5比";
        int positionX = fromX;
        for (int i = 0; i < 5; i++) {
            this.drawLabel(fromKey + "Header" + IntegerToString(i), fitText(headers[i], columnWidths[i] - 6, 9),
                positionX, fromY + 20, 9, clrSilver, tooltip, fromZOrder);
            positionX += columnWidths[i];
        }

        this.drawStrengthRow(fromStrength.longMedium, "長中期", fromKey + "LongMedium",
            fromX, fromY + 38, columnWidths, fromSize, fromZOrder, fromHover);
        this.drawStrengthRow(fromStrength.mediumShort, "中短期", fromKey + "MediumShort",
            fromX, fromY + 58, columnWidths, fromSize, fromZOrder, fromHover);
    }

    /**
     * 順位差と前M5比を別々の色にし、優位方向と増減方向を区別する。
     */
    void drawStrengthRow(const M5ObservationHistoryStrengthPeriod &fromPeriod, const string fromTitle,
            const string fromKey, const int fromX, const int fromY, const int &fromWidths[],
            const int fromSize, const long fromZOrder, const bool fromHover) {
        string values[5];
        values[0] = fromTitle;
        values[1] = strengthRankText(fromPeriod.baseRank, fromPeriod.valid);
        values[2] = strengthRankText(fromPeriod.quoteRank, fromPeriod.valid);
        values[3] = strengthGapText(fromPeriod);
        values[4] = strengthDeltaText(fromPeriod);
        color colors[5];
        colors[0] = clrWhiteSmoke;
        colors[1] = strengthValueColor(0, fromPeriod.valid);
        colors[2] = strengthValueColor(0, fromPeriod.valid);
        colors[3] = strengthValueColor(fromPeriod.gap, fromPeriod.valid);
        colors[4] = strengthValueColor(fromPeriod.delta, fromPeriod.valid && fromPeriod.comparable);
        int positionX = fromX;
        for (int i = 0; i < 5; i++) {
            string tooltip = values[i];
            if (fromHover) {
                tooltip = "\n";
            }

            this.drawLabel(fromKey + "Cell" + IntegerToString(i), fitText(values[i], fromWidths[i] - 6, fromSize),
                positionX, fromY, fromSize, colors[i], tooltip, fromZOrder);
            positionX += fromWidths[i];
        }
    }

    /**
     * 保存された有効な通貨順位だけを表示する。
     */
    static string strengthRankText(const int fromRank, const bool fromValid) {
        if (!fromValid) {
            return "未記録";
        }

        return IntegerToString(fromRank) + "位";
    }

    /**
     * 基軸通貨に対する強弱を符号付きの順位差で表示する。
     */
    static string strengthGapText(const M5ObservationHistoryStrengthPeriod &fromPeriod) {
        if (!fromPeriod.valid) {
            return "未記録";
        }
        if (fromPeriod.gap == 0) {
            return "0";
        }

        return StringFormat("%+d", fromPeriod.gap);
    }

    /**
     * 直前M5との比較可否を明示し、順位差の増減を矢印で示す。
     */
    static string strengthDeltaText(const M5ObservationHistoryStrengthPeriod &fromPeriod) {
        if (!fromPeriod.valid) {
            return "未記録";
        }
        if (!fromPeriod.comparable) {
            return "比較なし";
        }
        if (fromPeriod.delta > 0) {
            return StringFormat("↑ +%d", fromPeriod.delta);
        }
        if (fromPeriod.delta < 0) {
            return StringFormat("↓ %d", fromPeriod.delta);
        }

        return "→ 0";
    }

    /**
     * 順位差・増減の正負を水色・ピンクにし、ゼロと欠損を区別する。
     */
    static color strengthValueColor(const int fromValue, const bool fromValid) {
        if (!fromValid) {
            return clrSilver;
        }
        if (fromValue > 0) {
            return clrAqua;
        }
        if (fromValue < 0) {
            return clrHotPink;
        }

        return clrWhite;
    }

    /**
     * 保存有無を維持し、取得済みのゼロを未記録と混同しない。
     */
    static string numberText(const double fromValue, const bool fromHasValue,
            const int fromDigits, const string fromSuffix = "") {
        if (!fromHasValue) {
            return "未記録";
        }

        return DoubleToString(fromValue, MathMax(0, MathMin(8, fromDigits))) + fromSuffix;
    }

    /**
     * 空の保存ラベルを未記録として表示する。
     */
    static string recordedText(const string fromText) {
        if (fromText == "") {
            return "未記録";
        }

        return fromText;
    }

    /**
     * 実際のフォント幅を確認し、隣の列へはみ出さない長さへ省略する。
     */
    static string fitText(const string fromText, const int fromWidth, const int fromSize) {
        return DrawElliotTable::fitText(fromText, fromWidth, "MS Gothic", fromSize);
    }

    /**
     * 背景だけを描き、チャートオブジェクトの縮尺計算へ価格座標を追加しない。
     */
    void drawBackground(const int fromX, const int fromY, const int fromWidth, const int fromHeight,
            const string fromKey = "PanelBackground", const long fromZOrder = 20,
            const color fromBackground = C'24,29,38') {
        string name = this.prefix + fromKey;
        if (!this.hoverObjects.ensure(name, OBJ_RECTANGLE_LABEL)) {
            this.drawingSucceeded = false;

            return;
        }

        bool success = this.hoverObjects.setInteger(name, OBJPROP_CORNER, CORNER_LEFT_UPPER)
            && this.hoverObjects.setInteger(name, OBJPROP_XDISTANCE, fromX)
            && this.hoverObjects.setInteger(name, OBJPROP_YDISTANCE, fromY)
            && this.hoverObjects.setInteger(name, OBJPROP_XSIZE, fromWidth)
            && this.hoverObjects.setInteger(name, OBJPROP_YSIZE, fromHeight)
            && this.hoverObjects.setInteger(name, OBJPROP_BGCOLOR, fromBackground)
            && this.hoverObjects.setInteger(name, OBJPROP_BORDER_TYPE, BORDER_FLAT)
            && this.hoverObjects.setInteger(name, OBJPROP_COLOR, clrSlateGray)
            && this.hoverObjects.setInteger(name, OBJPROP_BACK, false)
            && this.hoverObjects.setInteger(name, OBJPROP_SELECTABLE, false)
            && this.hoverObjects.setInteger(name, OBJPROP_SELECTED, false)
            && this.hoverObjects.setInteger(name, OBJPROP_HIDDEN, true)
            && this.hoverObjects.setInteger(name, OBJPROP_ZORDER, fromZOrder)
            && this.hoverObjects.setString(name, OBJPROP_TOOLTIP, "\n");
        this.drawingSucceeded = this.drawingSucceeded && success;
    }





    /**
     * 自分の名前でオブジェクトを生成し、ドラッグと一覧表示を無効にする。
     */
    bool createObject(const string fromName, const ENUM_OBJECT fromType) {
        if (!ObjectCreate(this.chartId, fromName, fromType, 0, 0, 0)) {
            this.drawingSucceeded = false;
            return false;
        }

        bool success = ObjectSetInteger(this.chartId, fromName, OBJPROP_SELECTABLE, false)
            && ObjectSetInteger(this.chartId, fromName, OBJPROP_SELECTED, false)
            && ObjectSetInteger(this.chartId, fromName, OBJPROP_HIDDEN, true);
        this.drawingSucceeded = this.drawingSucceeded && success;

        return success;
    }

    /**
     * 固定画面座標の文字を表示する。
     */
    bool drawLabel(const string fromKey, const string fromText, const int fromX, const int fromY,
            const int fromSize, const color fromColor, const string fromTooltip, const long fromZOrder,
            const ENUM_ANCHOR_POINT fromAnchor = ANCHOR_LEFT_UPPER) {
        string name = this.prefix + fromKey;
        if (fromKey == "Status" || StringFind(fromKey, "Marker-") == 0) {
            bool cachedSuccess = this.drawCachedLabel(this.markerObjects, name, fromText, fromX, fromY,
                fromSize, fromColor, fromTooltip, fromZOrder, fromAnchor);
            this.drawingSucceeded = this.drawingSucceeded && cachedSuccess;

            return cachedSuccess;
        }

        if (StringFind(fromKey, "Hover") == 0) {
            bool hoverSuccess = this.drawCachedLabel(this.hoverObjects, name, fromText, fromX, fromY,
                fromSize, fromColor, fromTooltip, fromZOrder, fromAnchor);
            this.drawingSucceeded = this.drawingSucceeded && hoverSuccess;

            return hoverSuccess;
        }

        if (!this.createObject(name, OBJ_LABEL)) {
            return false;
        }

        bool success = ObjectSetInteger(this.chartId, name, OBJPROP_CORNER, CORNER_LEFT_UPPER)
            && ObjectSetInteger(this.chartId, name, OBJPROP_ANCHOR, fromAnchor)
            && ObjectSetInteger(this.chartId, name, OBJPROP_XDISTANCE, fromX)
            && ObjectSetInteger(this.chartId, name, OBJPROP_YDISTANCE, fromY)
            && ObjectSetInteger(this.chartId, name, OBJPROP_COLOR, fromColor)
            && ObjectSetInteger(this.chartId, name, OBJPROP_FONTSIZE, fromSize)
            && ObjectSetInteger(this.chartId, name, OBJPROP_BACK, false)
            && ObjectSetInteger(this.chartId, name, OBJPROP_ZORDER, fromZOrder)
            && ObjectSetString(this.chartId, name, OBJPROP_FONT, "MS Gothic")
            && ObjectSetString(this.chartId, name, OBJPROP_TEXT, fromText)
            && ObjectSetString(this.chartId, name, OBJPROP_TOOLTIP, fromTooltip);
        this.drawingSucceeded = this.drawingSucceeded && success;

        return success;
    }

    /**
     * 指定レジストリで変更した設定だけを送信する。失敗した設定は次回再試行する。
     */
    bool drawCachedLabel(DrawChartObjectRegistry &fromObjects, const string fromName,
            const string fromText, const int fromX, const int fromY,
            const int fromSize, const color fromColor, const string fromTooltip, const long fromZOrder,
            const ENUM_ANCHOR_POINT fromAnchor) {
        if (!fromObjects.ensure(fromName, OBJ_LABEL)) {
            return false;
        }

        return fromObjects.setInteger(fromName, OBJPROP_CORNER, CORNER_LEFT_UPPER)
            && fromObjects.setInteger(fromName, OBJPROP_ANCHOR, fromAnchor)
            && fromObjects.setInteger(fromName, OBJPROP_XDISTANCE, fromX)
            && fromObjects.setInteger(fromName, OBJPROP_YDISTANCE, fromY)
            && fromObjects.setInteger(fromName, OBJPROP_COLOR, fromColor)
            && fromObjects.setInteger(fromName, OBJPROP_FONTSIZE, fromSize)
            && fromObjects.setInteger(fromName, OBJPROP_BACK, false)
            && fromObjects.setInteger(fromName, OBJPROP_SELECTABLE, false)
            && fromObjects.setInteger(fromName, OBJPROP_SELECTED, false)
            && fromObjects.setInteger(fromName, OBJPROP_HIDDEN, true)
            && fromObjects.setInteger(fromName, OBJPROP_ZORDER, fromZOrder)
            && fromObjects.setString(fromName, OBJPROP_FONT, "MS Gothic")
            && fromObjects.setString(fromName, OBJPROP_TEXT, fromText)
            && fromObjects.setString(fromName, OBJPROP_TOOLTIP, fromTooltip);
    }

    /**
     * 保存済みWave方向を色へ変換し、未記録・方向不明は灰色にする。
     */
    static color waveColor(const M5ObservationHistoryFrame &fromFrame) {
        ElliotTableRowData row;
        ElliotPanelSavedAdapter::fillTableRow(fromFrame, "", row);
        ElliotTablePalette palette;

        return ElliotTableFormatter::waveColor(row, palette);
    }

    /**
     * 主波・副次波を省略上限に収め、保存済みWave方向を前へ付ける。
     */
    static string waveText(const M5ObservationHistoryFrame &fromFrame, const int fromLimit) {
        ElliotTableRowData row;
        ElliotPanelSavedAdapter::fillTableRow(fromFrame, "", row);

        return ElliotTableFormatter::waveText(row, fromLimit);
    }

    /**
     * 0・1・未記録の3状態を混同せず表示する。
     */
    static string stateText(const int fromState, const string fromTrue, const string fromFalse) {
        if (fromState == 1) {
            return fromTrue;
        }
        if (fromState == 0) {
            return fromFalse;
        }

        return "未記録";
    }

    /**
     * 上限を超えた文字列を省略記号付きで短縮する。上限0は全文を保持する。
     */
    static string shorten(const string fromText, const int fromLimit) {
        if (fromLimit <= 0 || StringLen(fromText) <= fromLimit) {
            return fromText;
        }

        return StringSubstr(fromText, 0, fromLimit - 1) + "…";
    }
};

#endif // MSTNG_DRAW_ZIGZAG_ELLIOT_M5_OBSERVATIONS_MQH

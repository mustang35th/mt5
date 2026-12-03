#ifndef MSTNG_DRAW_ZIGZAG_ELLIOT_M5_OBSERVATIONS_MQH
#define MSTNG_DRAW_ZIGZAG_ELLIOT_M5_OBSERVATIONS_MQH

#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>
#include <Mstng\Draw\DrawChartObjectRegistry.mqh>
#include <Mstng\Draw\DrawElliotPanel.mqh>
#include <Mstng\Draw\DrawM5ObservationHover.mqh>
#include <Mstng\Draw\ElliotPanelSavedAdapter.mqh>
#include <Mstng\Draw\H1ObservationRepresentativeCache.mqh>
#include <Mstng\Draw\MarkerPriceCache.mqh>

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
            : markerObjects(true), hover(fromChartId, fromPrefix) {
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
        this.chartWidth = 0;
        this.chartHeight = 0;
        this.mouseX = -1;
        this.mouseY = -1;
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
        this.hourRepresentatives.invalidate();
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
        this.markerPriceCache.clear();
        this.hourRepresentatives.clear();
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
        if (period == PERIOD_H1 && !this.hourRepresentatives.prepare(fromRecords)) {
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
            for (int i = 0; i < this.hourRepresentatives.getCount(); i++) {
                int markerIndex = this.hourRepresentatives.getRecordIndex(i);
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
            && this.hover.containsPoint(fromX, fromY);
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

    /** 保存観測のホバー配置・差分描画・非表示。 */
    DrawM5ObservationHover hover;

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

    /** 描画と前後移動で共用するH1代表観測一覧。 */
    H1ObservationRepresentativeCache hourRepresentatives;

    /** 今回の描画済みX座標が昇順の場合true。同じX座標は許可する。 */
    bool markerXsSorted;

    /** マーカー配置に使用する価格と再利用状態。 */
    MarkerPriceCache markerPriceCache;

    /** 最後に描画したメインチャートの幅。 */
    int chartWidth;

    /** 最後に描画したメインチャートの高さ。 */
    int chartHeight;

    /** 再描画時にもホバー位置を維持するための最終マウス横座標。 */
    int mouseX;

    /** 再描画時にもホバー位置を維持するための最終マウス縦座標。 */
    int mouseY;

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
            if (!this.hourRepresentatives.prepare(fromRecords)) {
                return;
            }

            count = this.hourRepresentatives.getCount();
            comparisonTime = fromTime / 3600 * 3600;
        }

        datetime previousTime = 0;
        datetime nextTime = 0;
        for (int i = 0; i < count; i++) {
            int recordIndex = i;
            if (hourly) {
                recordIndex = this.hourRepresentatives.getRecordIndex(i);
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
     * 観測からマーカーの時刻範囲を求め、価格キャッシュを準備する。
     * H1は観測時刻を時間単位へ揃え、H1系列だけを取得する。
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

        return this.markerPriceCache.prepare(fromSymbol, fromPeriod, startTime, endTime);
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

        double low = 0.0;
        if (!this.markerPriceCache.getLow(markerTime, low)) {
            return false;
        }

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
        this.hover.clear();
        this.hoverTime = 0;
    }

    /**
     * ホバーの描画要素を再利用し、内容・位置の差分と不要になった項目だけを更新する。
     */
    bool drawHover(const M5ObservationHistoryRecord &fromRecord, const int fromX, const int fromY) {
        bool shown = this.hover.draw(fromRecord, fromX, fromY, this.chartWidth, this.chartHeight);
        this.drawingSucceeded = this.drawingSucceeded && this.hover.isDrawingSucceeded();

        return shown;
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

//+------------------------------------------------------------------+
//|                             ZigZagElliotMonitorChartRegistry.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_MONITOR_CHART_REGISTRY_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_MONITOR_CHART_REGISTRY_MQH



/**
 * 監視元を保護し、巡回内のチャート一覧とMonitorが開いたチャートIDを管理する。
 */
class ZigZagElliotMonitorChartRegistry {
public:
    /**
     * 初期化前は一覧を共有しない。
     */
    ZigZagElliotMonitorChartRegistry() {
        this.monitorChartId = 0;
        this.chartListSharing = false;
        this.chartListReady = false;
    }

    /**
     * 管理情報だけを解放して監視元を設定し直す。
     */
    void reset(const long fromMonitorChartId) {
        this.endChartListSharing();
        ArrayFree(this.managedChartIds);
        this.monitorChartId = fromMonitorChartId;
        this.chartListError = "";
    }

    /**
     * 一覧参照に失敗した箇所とAPI戻り値を返す。
     */
    string getError() {
        return this.chartListError;
    }

    /**
     * Monitorが開いたチャートの管理件数を返す。
     */
    int count() {
        return ArraySize(this.managedChartIds);
    }

    /**
     * 起動成功後に管理領域が不足しないよう、先に末尾を予約する。
     */
    bool reserveOpen() {
        int index = this.count();
        if (ArrayResize(this.managedChartIds, index + 1, 28) != index + 1) {
            return false;
        }

        this.managedChartIds[index] = 0;

        return true;
    }

    /**
     * 起動後は共有一覧を破棄し、成功したIDだけを保持する。
     */
    bool finishOpen(const long fromChartId) {
        this.invalidateChartList();
        int index = this.count() - 1;
        if (index < 0 || this.managedChartIds[index] != 0) {
            return false;
        }

        if (fromChartId <= 0 || this.isProtectedChart(fromChartId)) {
            ArrayResize(this.managedChartIds, index);
            return false;
        }

        this.managedChartIds[index] = fromChartId;

        return true;
    }

    /**
     * 1回の巡回中だけ、正常取得したチャート一覧を共有する。
     */
    void beginChartListSharing() {
        this.invalidateChartList();
        this.chartListSharing = true;
    }

    /**
     * 巡回外の手動操作や次の巡回へ一覧を持ち越さない。
     */
    void endChartListSharing() {
        this.chartListSharing = false;
        this.invalidateChartList();
    }

    /**
     * 監視元と現在のプログラムが動作するチャートを操作対象から除く。
     */
    bool isProtectedChart(const long fromChartId) {
        return fromChartId == this.monitorChartId || fromChartId == ChartID();
    }

    /**
     * 巡回中の正常取得結果を共有する。複写に失敗した場合は通常取得に戻す。
     */
    bool loadChartIds(long &fromChartIds[]) {
        ArrayFree(fromChartIds);
        if (this.chartListSharing && this.chartListReady) {
            if (ArrayCopy(fromChartIds, this.sharedChartIds) == ArraySize(this.sharedChartIds)) {
                this.chartListError = "";

                return true;
            }

            this.invalidateChartList();
        }

        if (!this.readChartIds(fromChartIds)) {
            return false;
        }

        if (this.chartListSharing) {
            this.chartListReady = ArrayCopy(this.sharedChartIds, fromChartIds) == ArraySize(fromChartIds);
            if (!this.chartListReady) {
                this.invalidateChartList();
            }
        }

        return true;
    }

    /**
     * 共有一覧を破棄し、次の参照で再取得する。
     */
    void invalidateChartList() {
        this.chartListReady = false;
        ArrayFree(this.sharedChartIds);
    }

    /**
     * 完全に取得できた一覧だけを使い、手動で閉じたチャートの枠を解放する。
     */
    void removeClosedCharts(const long &fromChartIds[]) {
        int retainedCount = 0;
        int count = ArraySize(this.managedChartIds);
        for (int i = 0; i < count; i++) {
            long chartId = this.managedChartIds[i];
            if (!this.containsChart(fromChartIds, chartId)) {
                continue;
            }

            this.managedChartIds[retainedCount] = chartId;
            retainedCount++;
        }

        if (retainedCount != count) {
            ArrayResize(this.managedChartIds, retainedCount);
        }
    }

    /**
     * 監視元以外の同じ実銘柄・M1チャートを探す。
     *
     * @return 参照できた場合true。見つからない場合はIDを0で返す。
     */
    bool findExistingChart(const long &fromChartIds[], const string fromSymbolName, long &fromChartId) {
        fromChartId = 0;
        for (int i = 0; i < ArraySize(fromChartIds); i++) {
            long chartId = fromChartIds[i];
            if (this.isProtectedChart(chartId)) {
                continue;
            }

            ResetLastError();
            string symbolName = ChartSymbol(chartId);
            if (GetLastError() != 0 || symbolName == "") {
                return false;
            }

            if (symbolName != fromSymbolName) {
                continue;
            }

            ResetLastError();
            ENUM_TIMEFRAMES timeFrame = ChartPeriod(chartId);
            if (GetLastError() != 0 || timeFrame == PERIOD_CURRENT) {
                return false;
            }

            if (timeFrame == PERIOD_M1) {
                fromChartId = chartId;
                return true;
            }
        }

        return true;
    }

private:
    /** 操作しない監視元のチャートID。 */
    long monitorChartId;

    /** この管理機能が新しく開いたチャートID。 */
    long managedChartIds[];

    /** 直近の一覧取得失敗の箇所とAPI戻り値。 */
    string chartListError;

    /** 現在の巡回で一覧の共有が有効な場合true。 */
    bool chartListSharing;

    /** 正常取得した共有用一覧を保持している場合true。 */
    bool chartListReady;

    /** 現在の巡回だけで使用するチャートID一覧。 */
    long sharedChartIds[];

    /**
     * チャートID一覧を取得する。取得失敗や監視元の不在を空一覧として扱わない。
     */
    bool readChartIds(long &fromChartIds[]) {
        ArrayFree(fromChartIds);
        this.chartListError = "";
        ResetLastError();
        long chartId = ChartFirst();
        int errorCode = GetLastError();
        if (chartId <= 0) {
            return this.failChartList("ChartFirst", chartId, errorCode, 0);
        }

        bool monitorFound = false;
        while (true) {
            // ID 0は操作関数で現在チャートを意味するため、一覧のIDとして使用しない。
            if (chartId <= 0 || this.containsChart(fromChartIds, chartId)) {
                return this.failChartList("invalidOrRepeatedId", chartId, 0, ArraySize(fromChartIds));
            }

            int count = ArraySize(fromChartIds);
            if (ArrayResize(fromChartIds, count + 1, 32) != count + 1) {
                return this.failChartList("ArrayResize", chartId, GetLastError(), count);
            }

            fromChartIds[count] = chartId;
            if (chartId == this.monitorChartId) {
                monitorFound = true;
            }

            ResetLastError();
            long nextChartId = ChartNext(chartId);
            errorCode = GetLastError();
            if (nextChartId == -1) {
                // -1は一覧の終端。終端のNOT_FOUNDと途中のチャート消失を区別する。
                if (errorCode != 0 && errorCode != ERR_CHART_NOT_FOUND) {
                    return this.failChartList("ChartNext", chartId, errorCode, count + 1);
                }

                ResetLastError();
                string lastSymbol = ChartSymbol(chartId);
                int lastChartError = GetLastError();
                if (lastSymbol == "") {
                    return this.failChartList("ChartSymbolAfterEnd", chartId, lastChartError, count + 1);
                }

                break;
            }

            chartId = nextChartId;
        }

        if (!monitorFound) {
            return this.failChartList("monitorMissing", this.monitorChartId, 0, ArraySize(fromChartIds));
        }

        return true;
    }

    /**
     * 一覧取得の失敗を保存する。定期確認のたびにはログを増やさない。
     */
    bool failChartList(const string fromOperation, const long fromChartId,
            const int fromErrorCode, const int fromCount) {
        this.chartListError = " operation=" + fromOperation + " chartId=" + IntegerToString(fromChartId)
            + " error=" + IntegerToString(fromErrorCode) + " count=" + IntegerToString(fromCount)
            + " monitorChartId=" + IntegerToString(this.monitorChartId);

        return false;
    }

    /**
     * 取得済みの一覧に対象チャートが含まれるか確認する。
     */
    bool containsChart(const long &fromChartIds[], const long fromChartId) {
        for (int i = 0; i < ArraySize(fromChartIds); i++) {
            if (fromChartIds[i] == fromChartId) {
                return true;
            }
        }

        return false;
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_MONITOR_CHART_REGISTRY_MQH

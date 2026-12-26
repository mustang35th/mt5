//+------------------------------------------------------------------+
//|                                  M5ObservationStatusRenderer.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_STATUS_RENDERER_MQH
#define MSTNG_M5_OBSERVATION_STATUS_RENDERER_MQH

#include <Mstng\Draw\Cache\DrawCachedLabel.mqh>
#include <Mstng\Draw\Cache\DrawChartObjectRegistry.mqh>
#include <Mstng\Draw\Cache\DrawChartViewCache.mqh>
#include <Mstng\Draw\Observation\M5ObservationDrawTiming.mqh>
#include <Mstng\Draw\Observation\M5ObservationObjectName.mqh>
#include <Mstng\Draw\Panel\Table\ElliotTableFormatter.mqh>

/**
 * 保存M5観測の状態欄を管理する。
 */
class M5ObservationStatusRenderer {
public:
    /**
     * 描画先と接頭辞を保持し、現在チャート指定のときも巡回の分散には実IDを使う。
     */
    M5ObservationStatusRenderer(const long fromChartId, const string fromPrefix) : objects(true) {
        this.chartId = fromChartId;
        this.auditChartId = fromChartId;
        if (this.auditChartId == 0) {
            this.auditChartId = ChartID();
        }

        this.prefix = fromPrefix;
        this.owned = M5ObservationObjectName::isGenerationPrefix(fromPrefix);
        this.width = 0;
        this.height = 0;
        this.ready = false;
        this.skipped = false;
    }

    /**
     * 状態欄の位置と表示文字数に影響する画面寸法だけを照合する。
     */
    bool matchesSize() const {
        return this.width > 0 && this.height > 0
            && this.width == (int)DrawChartViewCache::getInteger(this.chartId, CHART_WIDTH_IN_PIXELS, 0)
            && this.height == (int)DrawChartViewCache::getInteger(this.chartId, CHART_HEIGHT_IN_PIXELS, 0);
    }

    /**
     * 表示領域がない場合は状態欄だけ消し、次の描画で取得し直す。
     */
    bool prepare(M5ObservationDrawTiming *fromTiming) {
        int previousWidth = this.width;
        int previousHeight = this.height;
        ulong started = GetMicrosecondCount();
        this.width = (int)DrawChartViewCache::getInteger(this.chartId, CHART_WIDTH_IN_PIXELS, 0);
        started = M5ObservationDrawTiming::record(fromTiming, observationDrawLayout, started);
        this.height = (int)DrawChartViewCache::getInteger(this.chartId, CHART_HEIGHT_IN_PIXELS, 0);
        M5ObservationDrawTiming::record(fromTiming, observationDrawHeight, started);
        if (this.width <= 0 || this.height <= 0) {
            this.clear();

            return false;
        }

        if (this.width != previousWidth || this.height != previousHeight) {
            this.ready = false;
        }

        return true;
    }

    /**
     * 最後に描画が成功した状態文と一致するかを返す。
     */
    bool matchesStatus(const string fromStatus) {
        return this.ready && this.drawnStatus == fromStatus;
    }

    /**
     * 幅に合わせて状態文を短縮し、変更した設定だけを送信する。
     * 設定に失敗した場合も登録処理を終了する。
     */
    bool draw(const string fromStatus, M5ObservationDrawTiming *fromTiming) {
        this.skipped = this.matchesStatus(fromStatus) && !this.isMissing();
        if (this.skipped) {
            return true;
        }

        this.objects.begin(this.chartId, false, this.owned);
        ulong started = GetMicrosecondCount();
        int statusY = MathMax(20, this.height - 142);
        int limit = MathMax(8, (this.width - 24) / 11);
        bool success = DrawCachedLabel::draw(this.objects, this.prefix + "Status",
            ElliotTableFormatter::shorten(fromStatus, limit), 12, statusY, 8, clrSilver,
            ElliotTableFormatter::shorten(fromStatus, 159), 8, ANCHOR_LEFT_UPPER);
        started = M5ObservationDrawTiming::record(fromTiming, observationDrawLabels, started);

        bool cleaned = this.objects.finish();
        M5ObservationDrawTiming::record(fromTiming, observationDrawCleanup, started);

        this.ready = success && cleaned;
        if (this.ready) {
            this.drawnStatus = fromStatus;
        }

        return this.ready;
    }

    /**
     * この世代の状態欄に対する削除通知だけを受け付ける。
     */
    bool noticeDeletion(const string fromName) {
        return fromName == this.prefix + "Status" && this.objects.noticeObservationDeletion(fromName);
    }

    /**
     * 画面を維持するときに状態欄の消失を確認する。
     */
    bool isMissing() {
        return this.objects.isStatusMissing(this.auditChartId);
    }

    /**
     * 新規作成によりパネルを再度前面に出す必要があるかを返す。
     */
    bool hasCreatedObjects() { return !this.skipped && this.objects.hasCreatedObjects(); }

    /**
     * 描画先への変更が発生したかを返す。
     */
    bool hasChanges() { return !this.skipped && this.objects.hasChanges(); }

    /**
     * 状態欄を削除する。
     */
    void clear() {
        this.width = 0;
        this.height = 0;
        this.ready = false;
        this.drawnStatus = "";
        this.skipped = false;
        this.objects.clear();
    }

private:
    /** 描画先チャート。 */
    long chartId;

    /** 存在確認の分散に使うチャートID。 */
    long auditChartId;

    /** 描画先のオブジェクト接頭辞。 */
    string prefix;

    /** 状態欄の名前・送信済み設定。 */
    DrawChartObjectRegistry objects;

    /** この表示専用の世代接頭辞を持つ場合true。 */
    bool owned;

    /** 状態文の表示文字数を決める幅。 */
    int width;

    /** 画面下部に配置するための高さ。 */
    int height;

    /** 最後に描画した件数・Runなどの状態文。 */
    string drawnStatus;

    /** 現在の表示サイズで状態欄の描画が成功した場合true。 */
    bool ready;

    /** 前回の変更フラグを再通知しないための描画省略状態。 */
    bool skipped;
};

#endif // MSTNG_M5_OBSERVATION_STATUS_RENDERER_MQH

//+------------------------------------------------------------------+
//|                                  M5ObservationMarkerRenderer.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_MARKER_RENDERER_MQH
#define MSTNG_M5_OBSERVATION_MARKER_RENDERER_MQH

#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>
#include <Mstng\Draw\Cache\DrawCachedLabel.mqh>
#include <Mstng\Draw\Cache\DrawChartObjectRegistry.mqh>
#include <Mstng\Draw\Cache\DrawObjectAuditSettings.mqh>
#include <Mstng\Draw\Observation\M5ObservationDrawTiming.mqh>
#include <Mstng\Draw\Observation\M5ObservationMarkerSymbol.mqh>
#include <Mstng\Draw\Observation\M5ObservationMarkerTarget.mqh>
#include <Mstng\Draw\Observation\M5ObservationObjectName.mqh>
#include <Mstng\Draw\Observation\M5ObservationWaveFormatter.mqh>
#include <Mstng\Draw\Observation\MarkerHitIndex.mqh>
#include <Mstng\Draw\Panel\Table\ElliotTableFormatter.mqh>

/**
 * 保存M5観測の目印と状態表示を同じ一覧で管理する。
 * 配置済みの座標を受け取り、存在確認を終えてから変更のある設定だけを送信する。
 */
class M5ObservationMarkerRenderer {
public:
    /**
     * 描画先と接頭辞を保持し、現在チャート指定のときも巡回の分散には実IDを使う。
     */
    M5ObservationMarkerRenderer(const long fromChartId, const string fromPrefix) : markerObjects(true) {
        this.chartId = fromChartId;
        this.auditChartId = fromChartId;
        if (this.auditChartId == 0) {
            this.auditChartId = ChartID();
        }

        this.prefix = fromPrefix;
        this.ownedMarkers = M5ObservationObjectName::isGenerationPrefix(fromPrefix);
        this.labelsSucceeded = true;
    }

    /**
     * 描画要求を受け付ける前に前回の使用状態をリセットする。
     */
    void begin() {
        this.labelsSucceeded = true;
        this.markerObjects.begin(this.chartId, false, this.ownedMarkers);
    }

    /**
     * 準備済みの目印を描画し、成功した座標だけをクリック・ホバー判定用に登録する。
     */
    void drawPreparedMarkers(const M5ObservationHistoryRecord &fromRecords[],
            const ENUM_TIMEFRAMES fromPeriod, const datetime fromSelectedTime,
            MarkerHitIndex &fromPositions, MarkerHitIndex &fromHits, M5ObservationDrawTiming *fromTiming) {
        // 座標変換と既存要素の確認を終えてから描画要求をまとめて送る。
        ulong phaseStarted = GetMicrosecondCount();
        int count = fromPositions.getCount();
        // 空の範囲では時刻のない状態表示だけを確認する。
        long first = 1;
        long last = 0;
        if (count > 0) {
            first = (long)fromRecords[fromPositions.getRecordIndex(0)].barTime;
            last = (long)fromRecords[fromPositions.getRecordIndex(count - 1)].barTime;
        }

        this.markerObjects.refreshPrioritizedObjects(this.auditChartId, first, last);
        M5ObservationDrawTiming::record(fromTiming, markerCheck, phaseStarted);

        // 作成順ではなく、画面に並ぶ時刻順で直近12件を優先する。H1は代表記録単位。
        for (int i = 0; i < count; i++) {
            int markerIndex = fromPositions.getRecordIndex(i);
            bool selected = this.isSelectedMarker(fromRecords[markerIndex], fromPeriod, fromSelectedTime);
            bool visible = this.drawMarker(fromRecords[markerIndex], markerIndex,
                fromPositions.getX(i), fromPositions.getY(i), fromPeriod, selected, fromHits, fromTiming);
            bool priority = i >= count - drawAuditRecentCount || selected;
            this.markerObjects.setAuditPriority(priority, (long)fromRecords[markerIndex].barTime, selected);
            if (fromTiming != NULL) {
                fromTiming.countMarker(visible);
            }
        }
    }

    /**
     * 状態表示は画面幅に合わせて短縮し、目印がない場合も優先確認する。
     */
    void drawStatus(const string fromStatus, const int fromWidth, const int fromHeight) {
        int statusY = MathMax(20, fromHeight - 142);
        this.drawLabel("Status", ElliotTableFormatter::shorten(fromStatus, MathMax(8, (fromWidth - 24) / 11)),
            12, statusY, 8, clrSilver, ElliotTableFormatter::shorten(fromStatus, 159), 8);
        this.markerObjects.setAuditPriority(true, 0, true);
    }

    /**
     * 設定に失敗した場合も不要になった目印を削除し、両方の成否を返す。
     */
    bool finish() {
        bool cleaned = this.markerObjects.finish();

        return cleaned && this.labelsSucceeded;
    }

    /**
     * 自身の接頭辞を持つ登録中のマーカーと状態表示だけを次の描画で再確認する。
     */
    bool noticeMarkerDeletion(const string fromName) {
        return this.prefix != "" && StringFind(fromName, this.prefix) == 0
            && this.markerObjects.noticeMarkerDeletion(fromName);
    }

    /**
     * 画面を維持するときに巡回対象の消失を確認する。
     */
    bool checkMarkerObjects() {
        return this.markerObjects.refreshPrioritizedObjects(this.auditChartId);
    }

    /**
     * 新規作成によりパネルを再度前面に出す必要があるかを返す。
     */
    bool hasCreatedObjects() { return this.markerObjects.hasCreatedObjects(); }

    /**
     * 描画先への変更が発生したかを返す。
     */
    bool hasChanges() { return this.markerObjects.hasChanges(); }

    /**
     * 目印と状態表示をまとめて削除する。
     */
    void clear() {
        this.markerObjects.clear();
    }

private:
    /** 描画先チャート。 */
    long chartId;

    /** 存在確認の分散に使うチャートID。 */
    long auditChartId;

    /** 描画先のオブジェクト接頭辞。 */
    string prefix;

    /** 目印と状態表示の名前・送信済み設定。 */
    DrawChartObjectRegistry markerObjects;

    /** 今回の目印と状態表示の設定がすべて成功した場合true。 */
    bool labelsSucceeded;

    /** この表示専用の世代接頭辞で新規登録・回収できる場合true。 */
    bool ownedMarkers;

    /**
     * 強調色と存在確認で同じ選択範囲を使う。
     */
    bool isSelectedMarker(const M5ObservationHistoryRecord &fromRecord, const ENUM_TIMEFRAMES fromPeriod,
            const datetime fromSelectedTime) {
        return fromRecord.barTime == fromSelectedTime
            || (fromPeriod == PERIOD_H1 && fromSelectedTime > 0
                && M5ObservationMarkerTarget::targetTime(fromPeriod, fromSelectedTime)
                    == M5ObservationMarkerTarget::targetTime(fromPeriod, fromRecord.barTime));
    }

    /**
     * H1は同じ時間内の選択も強調し、通常色には表示足の波動を使う。
     */
    color getMarkerColor(const M5ObservationHistoryRecord &fromRecord, const ENUM_TIMEFRAMES fromPeriod,
            const bool fromSelected) {
        if (fromSelected) {
            return clrGold;
        }

        if (fromRecord.id <= 0) {
            return clrDimGray;
        }

        int frameIndex = 6;
        if (fromPeriod == PERIOD_H1) {
            frameIndex = 4;
        }

        return M5ObservationWaveFormatter::waveColor(fromRecord.frames[frameIndex]);
    }

    /**
     * 取得済み座標へ差分設定を送り、成功した目印だけを当たり判定に登録する。
     * 座標変換を挟まないことで、直前の描画要求の完了待ちを繰り返さない。
     */
    bool drawMarker(const M5ObservationHistoryRecord &fromRecord, const int fromIndex,
            const int fromX, const int fromY, const ENUM_TIMEFRAMES fromPeriod,
            const bool fromSelected, MarkerHitIndex &fromHits, M5ObservationDrawTiming *fromTiming = NULL) {
        string text = M5ObservationMarkerSymbol::resolve(fromRecord.id,
            fromRecord.correctionState, fromRecord.isPreviousRun);
        color markerColor = this.getMarkerColor(fromRecord, fromPeriod, fromSelected);

        ulong phaseStarted = GetMicrosecondCount();
        bool labeled = this.drawLabel(M5ObservationObjectName::markerKey(fromRecord.barTime), text,
            fromX, fromY, 9, markerColor, "\n", 10, ANCHOR_CENTER);
        M5ObservationDrawTiming::record(fromTiming, markerLabels, phaseStarted);
        if (!labeled) {
            return false;
        }

        return fromHits.add(fromIndex, fromX, fromY);
    }

    /**
     * 状態表示とマーカーは変更した設定だけを送信し、失敗時は次回再試行する。
     */
    bool drawLabel(const string fromKey, const string fromText, const int fromX, const int fromY,
            const int fromSize, const color fromColor, const string fromTooltip, const long fromZOrder,
            const ENUM_ANCHOR_POINT fromAnchor = ANCHOR_LEFT_UPPER) {
        string name = this.prefix + fromKey;
        // 中央寄せの保存マーカーだけを一括照合し、状態表示は通常どおり更新する。
        bool success = DrawCachedLabel::draw(this.markerObjects, name, fromText, fromX, fromY,
            fromSize, fromColor, fromTooltip, fromZOrder, fromAnchor, fromAnchor == ANCHOR_CENTER);
        this.labelsSucceeded = this.labelsSucceeded && success;

        return success;
    }
};

#endif // MSTNG_M5_OBSERVATION_MARKER_RENDERER_MQH

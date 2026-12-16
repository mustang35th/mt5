//+------------------------------------------------------------------+
//|                                           DatabaseAlertPanel.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_ALERT_PANEL_MQH
#define MSTNG_DATABASE_ALERT_PANEL_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Database\Query\ZigZagElliotAlertHistoryReader.mqh>
#include <Mstng\Draw\Panel\Adapter\ElliotPanelAlertAdapter.mqh>
#include <Mstng\Draw\Panel\DrawElliotPanel.mqh>

/**
 * 保存アラートのID検索・前後選択・詳細読込とパネルの保存表示を管理する。
 * 一覧・DB接続・パネルの所有権は受け取らず、読込失敗時は前の表示を維持する。
 */
class DatabaseAlertPanel {
public:
    /**
     * 表示対象内の保存IDを検索する。
     */
    int findMarkerIndex(const ZigZagElliotAlertHistoryMarker &fromMarkers[], const long fromAlertId) {
        for (int i = 0; i < ArraySize(fromMarkers); i++) {
            if (fromMarkers[i].alertId == fromAlertId) {
                return i;
            }
        }

        return -1;
    }

    /**
     * 表示値のある隣接エントリーだけを選ぶ。
     */
    int findAdjacentMarkerIndex(const ZigZagElliotAlertHistoryMarker &fromMarkers[], const int fromIndex, const int fromDirection) {
        for (int i = fromIndex + fromDirection; i >= 0 && i < ArraySize(fromMarkers); i += fromDirection) {
            if (fromMarkers[i].available) {
                return i;
            }
        }

        return -1;
    }

    /**
     * 借用した読取接続で詳細を取得し、成功した場合だけ表示と選択を更新する。
     * 失敗時の接続解放・ログは呼び出し元が担当する。
     */
    bool loadAndShow(const ZigZagElliotAlertHistoryMarker &fromMarkers[], const int fromIndex,
            ZigZagElliotAlertHistoryReader &fromReader, DrawElliotPanel *fromPanel,
            MarketContext &fromMarketContext, string &fromError) {
        ZigZagElliotAlertHistorySnapshot snapshot;
        bool success = fromReader.loadSnapshot(fromMarkers[fromIndex].alertId, snapshot, fromError);
        if (!success) {
            return false;
        }

        ElliotPanelAlertAdapter::build(snapshot, false, fromMarketContext.digits, this.savedPanelData);
        this.savedPanelData.allowLive = true;
        this.savedPanelData.title = "M1保存エントリー / " + fromMarketContext.symbolName;
        this.savedPanelData.hint = "前・次：検索対象のM1エントリー / 行選択で詳細 / 現在：最新値へ戻る";
        this.applyNavigation(fromMarkers, fromIndex);
        fromPanel.showSaved(this.savedPanelData);

        return true;
    }

    /**
     * 選択中の保存値を保ったまま、検索結果更新後の前後操作だけを反映する。
     */
    void updatePanelNavigation(const ZigZagElliotAlertHistoryMarker &fromMarkers[], DrawElliotPanel *fromPanel) {
        if (fromPanel == NULL || this.savedPanelData.savedAlertId <= 0
                || fromPanel.getSavedAlertId() != this.savedPanelData.savedAlertId) {
            return;
        }

        int index = this.findMarkerIndex(fromMarkers, this.savedPanelData.savedAlertId);
        this.applyNavigation(fromMarkers, index);
        fromPanel.updateSaved(this.savedPanelData);
    }

private:
    /** 詳細読込に成功した保存分析。現在表示や他の保存表示には反映しない。 */
    ElliotPanelData savedPanelData;

    /**
     * 初回表示と一覧更新で同じ前後判定を使う。選択行が消えた場合は両方無効にする。
     */
    void applyNavigation(const ZigZagElliotAlertHistoryMarker &fromMarkers[], const int fromIndex) {
        this.savedPanelData.canPrevious = fromIndex >= 0
            && this.findAdjacentMarkerIndex(fromMarkers, fromIndex, -1) >= 0;
        this.savedPanelData.canNext = fromIndex >= 0
            && this.findAdjacentMarkerIndex(fromMarkers, fromIndex, 1) >= 0;
    }
};

#endif

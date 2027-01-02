//+------------------------------------------------------------------+
//|                                           DatabaseAlertPanel.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_ALERT_PANEL_MQH
#define MSTNG_DATABASE_ALERT_PANEL_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Database\Query\ZigZagElliotAlertHistoryReader.mqh>
#include <Mstng\Draw\Alert\ElliotAlertObjectName.mqh>
#include <Mstng\Draw\Panel\Adapter\ElliotPanelAlertAdapter.mqh>
#include <Mstng\Draw\Panel\DrawElliotPanel.mqh>
#include <Mstng\Util\TimeUtil.mqh>

/**
 * 保存アラートのID検索・前後選択・詳細読込とパネルの保存表示を管理する。
 * 一覧・DB接続・パネルの所有権は受け取らず、読込失敗時は前の表示を維持する。
 */
class DatabaseAlertPanel {
public:
    /**
     * クリック対象に一致する表示可能な行を末尾から探し、同時刻なら後の行を優先する。
     */
    int findClickedMarkerIndex(const ZigZagElliotAlertHistoryMarker &fromMarkers[], const ENUM_TIMEFRAMES fromTimeFrame,
            const string fromName, const string fromPrefix) {
        string key = "";
        string kind = ElliotAlertObjectName::resolveClick(fromName, fromPrefix, Constant::PREFIX_FIXED, key);
        if (kind == "") {
            return -1;
        }

        for (int i = ArraySize(fromMarkers) - 1; i >= 0; i--) {
            if (fromMarkers[i].available && this.matchesMarker(fromMarkers[i], fromTimeFrame, kind, key)) {
                return i;
            }
        }

        return -1;
    }

    /**
     * 足時刻で二分探索し、同時刻にある有効な記録数と最後の位置を返す。
     */
    int countAt(const ZigZagElliotAlertHistoryMarker &fromMarkers[], const datetime fromBar, int &fromLatest) {
        int left = 0;
        int right = ArraySize(fromMarkers);
        while (left < right) {
            int middle = left + (right - left) / 2;
            if (fromMarkers[middle].barTime < fromBar) {
                left = middle + 1;
            } else {
                right = middle;
            }
        }

        fromLatest = -1;
        int count = 0;
        for (int i = left; i < ArraySize(fromMarkers) && fromMarkers[i].barTime == fromBar; i++) {
            if (fromMarkers[i].available) {
                fromLatest = i;
                count++;
            }
        }

        return count;
    }

    /**
     * 保存IDを起点に前後の移動先を求める。選択行が一覧から消えた場合は移動しない。
     */
    int findNavigationTarget(const ZigZagElliotAlertHistoryMarker &fromMarkers[], const long fromAlertId,
            const int fromDirection) {
        if (fromDirection != -1 && fromDirection != 1) {
            return -1;
        }

        int index = this.findMarkerIndex(fromMarkers, fromAlertId);
        if (index < 0) {
            return -1;
        }

        return this.findAdjacentMarkerIndex(fromMarkers, index, fromDirection);
    }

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
            MarketContext &fromMarketContext, string &fromError, const long fromLocalId = 0) {
        ZigZagElliotAlertHistorySnapshot snapshot;
        long alertId = fromLocalId;
        if (alertId == 0) {
            alertId = fromMarkers[fromIndex].alertId;
        }

        bool success = fromReader.loadSnapshot(alertId, snapshot, fromError);
        if (!success) {
            return false;
        }

        ElliotPanelAlertAdapter::build(snapshot, false, fromMarketContext.digits, this.savedPanelData);
        this.savedPanelData.savedAlertId = fromMarkers[fromIndex].alertId;
        this.savedPanelData.allowLive = true;
        string frame = StringSubstr(EnumToString(fromMarketContext.timeFrame), StringLen("PERIOD_"));
        this.savedPanelData.title = frame + " " + snapshot.alert.side + " " + snapshot.alert.entryResult;
        this.savedPanelData.headerTime = "JST " + TimeUtil::formatRecordedTime(snapshot.alert.jstTime)
            + " / SRV " + TimeUtil::formatRecordedTime(snapshot.alert.serverTime);
        this.savedPanelData.hint = "前・次：表示範囲内の保存アラート / 行選択で詳細 / 現在：最新値へ戻る";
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
        bool previous = this.savedPanelData.canPrevious;
        bool next = this.savedPanelData.canNext;
        this.applyNavigation(fromMarkers, index);
        if (previous != this.savedPanelData.canPrevious || next != this.savedPanelData.canNext) {
            fromPanel.updateSaved(this.savedPanelData);
        }
    }

private:
    /** 詳細読込に成功した保存分析。現在表示や他の保存表示には反映しない。 */
    ElliotPanelData savedPanelData;

    /**
     * ラベル・引出線はID、通常ラベルは時刻、縦線は時間足・方向・時刻で照合する。
     */
    bool matchesMarker(const ZigZagElliotAlertHistoryMarker &fromMarker, const ENUM_TIMEFRAMES fromTimeFrame,
            const string fromKind, const string fromKey) {
        if (fromKind == ElliotAlertObjectName::MARKER) {
            return fromKey == IntegerToString(fromMarker.alertId);
        }

        if (fromKind == ElliotAlertObjectName::LIVE_TEXT) {
            return fromKey == IntegerToString((long)fromMarker.barTime);
        }

        return fromMarker.isEntry == 1 && fromKey == ElliotAlertObjectName::lineKey(fromTimeFrame,
            fromMarker.side, fromMarker.barTime);
    }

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

//+------------------------------------------------------------------+
//|                                         AlertEntryCandidates.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ALERT_ENTRY_CANDIDATES_MQH
#define MSTNG_ALERT_ENTRY_CANDIDATES_MQH

#include <Mstng\Indicator\ZigZagElliotAlertHistory\ZigZagElliotAlertHistoryData.mqh>

/**
 * 保存ENTRYの候補を元の順序で保持し、描画に成功したグループの重複を防ぐ。
 */
class AlertEntryCandidates {
public:
    /**
     * 保存配列の変更を通知する。縦線が無効な間は再構築を保留する。
     */
    void invalidate() {
        this.entrySourceCount = -1;
    }

    /**
     * 保存配列に対応する候補を破棄する。
     */
    void clear() {
        this.invalidate();
        this.entryCount = 0;
        ArrayFree(this.entryCandidates);
        ArrayFree(this.entryDrawn);
    }

    /**
     * 同じ保存配列ではグループを再利用し、採用済みの印だけを初期化する。
     */
    bool begin(const ZigZagElliotAlertHistoryMarker &fromMarkers[]) {
        if (this.entrySourceCount != ArraySize(fromMarkers) && !this.prepareEntryCandidates(fromMarkers)) {
            return false;
        }

        ArrayInitialize(this.entryDrawn, false);

        return true;
    }

    /**
     * 縦線候補数を返す。
     */
    int size() const {
        return this.entryCount;
    }

    /**
     * 全ての候補が確定足に属するときだけ保存線の巡回を間引く。
     */
    bool allClosed(const datetime fromKnownTime) const {
        return this.latestClose > 0 && this.latestClose <= fromKnownTime;
    }

    /**
     * 既に描画したグループは対象外とし、それ以外は保存配列の添字を返す。
     */
    int pendingIndex(const int fromIndex) const {
        if (this.entryDrawn[this.entryCandidates[fromIndex][1]]) {
            return -1;
        }

        return this.entryCandidates[fromIndex][0];
    }

    /**
     * 描画した候補と同じグループを採用済みにする。
     */
    void markDrawn(const int fromIndex) {
        this.entryDrawn[this.entryCandidates[fromIndex][1]] = true;
    }

private:
    /** 候補を構築した保存配列の長さ。未構築・内容変更時は-1。 */
    int entrySourceCount;

    /** 有効な縦線候補の件数。 */
    int entryCount;

    /** 最後に確定する候補の足終了時刻。時間足が不明なら-1。 */
    datetime latestClose;

    /** 元の順序で保持した保存配列添字と重複グループの添字。 */
    int entryCandidates[][2];

    /** 今回の描画で採用済みのグループ。 */
    bool entryDrawn[];

    /**
     * 時間足・方向・足時刻が同じENTRYをまとめ、元の順序で候補を保持する。
     * 表示時刻や通常線の有無、オブジェクトの削除は描画ごとに判定する。
     */
    bool prepareEntryCandidates(const ZigZagElliotAlertHistoryMarker &fromMarkers[]) {
        this.entrySourceCount = -1;
        int count = ArraySize(fromMarkers);
        long entryKeys[];
        if (ArrayResize(entryKeys, count) != count || ArrayResize(this.entryCandidates, count) < 0) {
            return false;
        }

        this.entryCount = 0;
        this.latestClose = 0;
        for (int i = 0; i < count; i++) {
            if (fromMarkers[i].isEntry != 1 || fromMarkers[i].barTime <= 0 || fromMarkers[i].serverTime <= 0
                    || (fromMarkers[i].side != "BUY" && fromMarkers[i].side != "SELL")) {
                continue;
            }

            int seconds = PeriodSeconds(fromMarkers[i].timeFrame);
            if (seconds <= 0) {
                this.latestClose = -1;
            } else if (this.latestClose >= 0 && fromMarkers[i].barTime + seconds > this.latestClose) {
                this.latestClose = fromMarkers[i].barTime + seconds;
            }

            this.entryCandidates[this.entryCount][0] = i;
            entryKeys[this.entryCount] = this.entryKey(fromMarkers[i]);
            this.entryCount++;
        }

        if (ArrayResize(entryKeys, this.entryCount) != this.entryCount
                || ArrayResize(this.entryDrawn, this.entryCount) != this.entryCount) {
            return false;
        }

        if (this.entryCount > 1 && !ArraySort(entryKeys)) {
            return false;
        }

        for (int j = 0; j < this.entryCount; j++) {
            int i = this.entryCandidates[j][0];
            int group = ArrayBsearch(entryKeys, this.entryKey(fromMarkers[i]));
            if (group < 0) {
                return false;
            }

            this.entryCandidates[j][1] = group;
        }

        this.entrySourceCount = count;

        return true;
    }

    /**
     * 足・時間足・方向を検索用のキーにする。標準時間足の最大値MN1は49153。
     */
    long entryKey(const ZigZagElliotAlertHistoryMarker &fromMarker) {
        long key = (long)fromMarker.barTime * 100000 + (long)fromMarker.timeFrame * 2;
        if (fromMarker.side == "BUY") {
            key++;
        }

        return key;
    }
};

#endif // MSTNG_ALERT_ENTRY_CANDIDATES_MQH

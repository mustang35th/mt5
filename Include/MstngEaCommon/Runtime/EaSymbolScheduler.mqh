//+------------------------------------------------------------------+
//|                                            EaSymbolScheduler.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_EA_COMMON_RUNTIME_EA_SYMBOL_SCHEDULER_MQH
#define MSTNG_EA_COMMON_RUNTIME_EA_SYMBOL_SCHEDULER_MQH

/**
 * 一巡で実行する銘柄と、候補を選んだ時点の確定前の足を保持する。
 */
struct EaScheduledCandidate {
    /** 実行する銘柄。 */
    int symbolIndex;

    /** 最初に見つかったEntryまたは準備対象。 */
    int entrySymbolIndex;

    /** Entry対象の足。 */
    datetime entryBarTime;

    /** トレイル対象の足。 */
    datetime trailBarTime;
};

/**
 * 全銘柄の保護後に実施する重い処理を、1回につき1銘柄に割り当てる。
 */
class EaSymbolScheduler {
public:
    /**
     * 起動・終了時にすべての巡回位置を初期化する。
     */
    void reset() {
        this.nextSymbolIndex = 0;
        this.nextTrailSymbolIndex = 0;
        this.nextEntrySymbolIndex = 0;
        this.entryScheduleBar = 0;
        this.consecutiveTrailTasks = 0;
        this.symbolCount = 0;
    }

    /**
     * 銘柄の準備開始時に通常巡回だけを先頭に戻す。
     */
    void resetPreparation() {
        this.nextSymbolIndex = 0;
    }

    /**
     * 検証済みの固定銘柄数を使い、各時間足の開始位置をサーバー時刻で決める。
     */
    void beginCycle(const datetime fromTime, const int fromCount, const ENUM_TIMEFRAMES fromTimeFrame) {
        this.symbolCount = fromCount;
        datetime scheduleBar = (datetime)((long)fromTime / PeriodSeconds(fromTimeFrame));
        if (scheduleBar != this.entryScheduleBar) {
            this.entryScheduleBar = scheduleBar;
            this.nextEntrySymbolIndex = (int)((long)scheduleBar % this.symbolCount);
        }
    }

    /**
     * Entryと未準備銘柄の共通巡回位置を返す。
     */
    int entryIndex(const int fromOffset) const {
        return (this.nextEntrySymbolIndex + fromOffset) % this.symbolCount;
    }

    /**
     * トレイル確認の巡回位置を返す。
     */
    int trailIndex(const int fromOffset) const {
        return (this.nextTrailSymbolIndex + fromOffset) % this.symbolCount;
    }

    /**
     * 3回目はEntryか履歴準備に譲る。
     */
    bool canRunTrail() const {
        return this.consecutiveTrailTasks < 2;
    }

    /**
     * 選ばれた処理の巡回位置だけを進める。候補がない場合は通常巡回に戻る。
     */
    int selectSymbol(const int fromTrail, const int fromEntry) {
        if (fromTrail >= 0) {
            this.nextTrailSymbolIndex = (fromTrail + 1) % this.symbolCount;
            this.consecutiveTrailTasks++;

            return fromTrail;
        }

        this.consecutiveTrailTasks = 0;
        if (fromEntry >= 0) {
            this.nextEntrySymbolIndex = (fromEntry + 1) % this.symbolCount;

            return fromEntry;
        }

        int symbolIndex = this.nextSymbolIndex;
        this.nextSymbolIndex = (symbolIndex + 1) % this.symbolCount;

        return symbolIndex;
    }

private:
    /** 起動時に検証済みの固定銘柄数。 */
    int symbolCount;

    /** 次に巡回する通貨の添字。 */
    int nextSymbolIndex;

    /** 次に優先確認するトレイル対象の添字。 */
    int nextTrailSymbolIndex;

    /** Entry候補を巡回する次の通貨。各時間足の開始位置から順に進める。 */
    int nextEntrySymbolIndex;

    /** 巡回開始位置を決めたサーバー時刻の足番号。 */
    datetime entryScheduleBar;

    /** 連続する重いトレイル処理の数。2回でEntry/履歴へ譲る。 */
    int consecutiveTrailTasks;
};

#endif

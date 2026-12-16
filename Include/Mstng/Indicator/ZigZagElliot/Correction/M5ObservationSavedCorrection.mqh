//+------------------------------------------------------------------+
//|                                 M5ObservationSavedCorrection.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_SAVED_CORRECTION_MQH
#define MSTNG_M5_OBSERVATION_SAVED_CORRECTION_MQH

#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryReader.mqh>
#include <Mstng\Database\ZigZagElliotCorrectionDatabase.mqh>
#include <Mstng\Draw\Panel\DrawElliotPanel.mqh>
#include <Mstng\Indicator\ZigZagElliot\Correction\M5ObservationCorrectionCacheState.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\M5ObservationComparisonBuilder.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Read\M5ObservationReadSource.mqh>

/**
 * 選択したM5観測と専用補正DBを照合し、保存前後のパネルを供給する。
 * 一件だけを保持し、同じ選択の再描画・マウス移動ではDBを読み直さない。
 */
class M5ObservationSavedCorrection {
public:
    /**
     * 未取得状態で初期化する。
     */
    M5ObservationSavedCorrection() { this.invalidate(); }

    /**
     * 明示的な再選択で再読込を許可する。前回の比較は次のupdateで置き換える。
     */
    void invalidate() {
        this.cacheState.invalidate();
    }

    /**
     * 元DBのRun UIDとキャッシュのハッシュを照合してから補正を読む。
     * 未取得・失敗は60秒後またはマーカーの再選択で再試行する。
     */
    void update(const M5ObservationHistoryRecord &fromRecord, const M5ObservationReadSource &fromSource,
            ZigZagElliotM5ObservationHistoryReader &fromReader, DrawElliotPanel *fromPanel) {
        if (fromPanel == NULL) {
            return;
        }

        ulong nowTick = GetTickCount64();
        bool changed = !this.cacheState.matches(fromRecord, fromSource.symbol);
        bool reload = changed || this.cacheState.isExpired(nowTick);
        if (!reload && fromPanel.hasSavedComparison()) {
            return;
        }

        if (reload) {
            this.cacheState.beginAttempt(fromRecord, fromSource.symbol, nowTick);
            this.reloadComparison(fromRecord, fromSource, fromReader);
        }

        fromPanel.updateSavedComparison(this.comparison, changed);
    }

private:
    /** 補正照会の対象と再試行期限。 */
    M5ObservationCorrectionCacheState cacheState;

    /** 一件だけを保持する補正前後と状態説明。 */
    ElliotPanelComparisonData comparison;

    /**
     * 比較対象を準備し、補正DBがある場合だけ元観測の再照合と読込を行う。
     */
    void reloadComparison(const M5ObservationHistoryRecord &fromRecord, const M5ObservationReadSource &fromSource,
            ZigZagElliotM5ObservationHistoryReader &fromReader) {
        if (!M5ObservationComparisonBuilder::prepare(fromRecord, fromSource.symbol, this.comparison)) {
            return;
        }

        int folder = 0;
        if (fromSource.useCommonFolder) {
            folder = FILE_COMMON;
        }

        if (fromSource.correctionFile == "" || !FileIsExist(fromSource.correctionFile, folder)) {
            this.comparison.reason = M5ObservationComparisonBuilder::databaseError(fromSource.mode, true);

            return;
        }

        this.load(fromRecord, fromSource, fromReader);
    }

    /**
     * 既存DBを読み取り専用で開き、共通の復元処理を使って直ちに閉じる。
     */
    void load(const M5ObservationHistoryRecord &fromRecord, const M5ObservationReadSource &fromSource,
            ZigZagElliotM5ObservationHistoryReader &fromReader) {
        string verifiedUid = "";
        if (!fromReader.loadCorrectionRunUid(fromRecord, fromSource.symbol, verifiedUid, fromSource.mode)) {
            this.comparison.reason = M5ObservationComparisonBuilder::waitingVerification();
            return;
        }

        ZigZagElliotCorrectionDatabase database;
        if (!database.openReader(fromSource.correctionFile, fromSource.useCommonFolder)) {
            this.comparison.reason = M5ObservationComparisonBuilder::databaseError(fromSource.mode, false);
            return;
        }

        ZigZagElliotCorrectionRecord record;
        int result = database.loadObservation(fromSource.fileName, fromSource.useCommonFolder, verifiedUid, fromRecord.runId,
            fromRecord.id, fromRecord.snapshotHash, fromSource.symbol, fromRecord.barTime, record, fromSource.mode);
        database.close();

        M5ObservationComparisonBuilder::applyReadResult(result, record, this.comparison);
    }
};

#endif // MSTNG_M5_OBSERVATION_SAVED_CORRECTION_MQH

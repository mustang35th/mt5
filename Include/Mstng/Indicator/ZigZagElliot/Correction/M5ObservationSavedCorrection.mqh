//+------------------------------------------------------------------+
//|                                 M5ObservationSavedCorrection.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_SAVED_CORRECTION_MQH
#define MSTNG_M5_OBSERVATION_SAVED_CORRECTION_MQH

#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryReader.mqh>
#include <Mstng\Database\ZigZagElliotCorrectionDatabase.mqh>
#include <Mstng\Draw\Panel\DrawElliotPanel.mqh>
#include <Mstng\Indicator\ZigZagElliot\Correction\M5ObservationCorrectionCacheState.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\M5ObservationComparisonBuilder.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Read\M5ObservationReadSource.mqh>

/**
 * 補正前後の復元に成功した観測と、その照合時点の識別情報。
 */
class M5ObservationSavedPair {
public:
    /** 取得時刻を含む元観測の識別情報。 */
    M5ObservationCorrectionCacheState state;

    /** 補正前後の保存パネル。 */
    ElliotPanelComparisonData data;
};

/**
 * 選択したM5観測と専用補正DBを照合し、保存前後のパネルを供給する。
 * 再描画では選択中の結果を保ち、前後移動では同じ接続で照合した直近の比較を再利用する。
 */
class M5ObservationSavedCorrection {
public:
    /**
     * 未取得状態で初期化する。
     */
    M5ObservationSavedCorrection() {
        this.connected = false;
        this.invalidate();
    }

    /**
     * マーカーの明示選択では接続を保ったまま補正の再取得を許可する。
     */
    void invalidate() {
        this.cacheState.invalidate();
        this.clearRecent();
    }

    /**
     * 参照元の切替・観測読込失敗・終了時に選択と読取接続を破棄する。
     */
    void close() {
        this.cacheState.invalidate();
        this.disconnect();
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

        if (this.source.correctionFile != fromSource.correctionFile || this.source.fileName != fromSource.fileName
                || this.source.useCommonFolder != fromSource.useCommonFolder || this.source.mode != fromSource.mode
                || this.source.server != fromSource.server || this.source.symbol != fromSource.symbol
                || this.source.runId != fromSource.runId) {
            this.close();
            this.source = fromSource;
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

    /** 選択中の補正前後と状態説明。 */
    ElliotPanelComparisonData comparison;

    /** 比較の参照先。未接続時も同じ選択の再試行期限を守る。 */
    M5ObservationReadSource source;

    /** 保存観測の補正詳細専用の読取接続。 */
    ZigZagElliotCorrectionDatabase database;

    /** 読み取り専用で接続済みの場合true。 */
    bool connected;

    /** 同じ接続で補正詳細を読み始めた時点の更新番号。0は再利用不可。 */
    long dataVersion;

    /** 直近4件の取得済み比較。未収録や失敗の結果は保持しない。 */
    M5ObservationSavedPair recent[4];

    /** 次の比較を保存する位置。 */
    int nextSlot;

    /**
     * 読込失敗時も今回の再試行期限を残し、接続をまたぐ比較の再利用を防ぐ。
     */
    void disconnect() {
        this.database.close();
        this.connected = false;
        this.clearRecent();
    }

    /**
     * 接続や補正DBの内容が変わった場合は全件を再照合の対象に戻す。
     */
    void clearRecent() {
        for (int i = 0; i < ArraySize(this.recent); i++) {
            this.recent[i].state.invalidate();
        }

        this.nextSlot = 0;
        this.dataVersion = 0;
    }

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
            this.disconnect();
            this.comparison.reason = M5ObservationComparisonBuilder::databaseError(fromSource.mode, true);

            return;
        }

        this.load(fromRecord, fromSource, fromReader);
    }

    /**
     * 前後移動でも元観測を照合し、同じ補正DBの更新番号と観測が一致した時だけ復元を省く。
     */
    void load(const M5ObservationHistoryRecord &fromRecord, const M5ObservationReadSource &fromSource,
            ZigZagElliotM5ObservationHistoryReader &fromReader) {
        string verifiedUid = "";
        if (!fromReader.loadCorrectionRunUid(fromRecord, fromSource.symbol, verifiedUid, fromSource.mode)) {
            this.disconnect();
            this.comparison.reason = M5ObservationComparisonBuilder::waitingVerification();

            return;
        }

        if (this.connected) {
            DrawWorkload::recordCheck(correctionDetailReuses);
        } else {
            this.connected = this.database.openReader(fromSource.correctionFile, fromSource.useCommonFolder);
            if (!this.connected) {
                DrawWorkload::recordCheck(correctionDetailErrors);
                this.comparison.reason = M5ObservationComparisonBuilder::databaseError(fromSource.mode, false);

                return;
            }

            DrawWorkload::recordCheck(correctionDetailOpens);
        }

        // 読込中の別接続のコミットは次の照合で検出する。
        long version = this.database.getDataVersion();
        if (version != this.dataVersion) {
            this.clearRecent();
            this.dataVersion = version;
        } else if (version > 0 && this.restoreRecent(fromRecord, fromSource.symbol)) {
            DrawWorkload::recordCheck(correctionDetailHits);

            return;
        }

        if (version <= 0) {
            DrawWorkload::recordCheck(correctionDetailUnversioned);
        }

        DrawWorkload::recordCheck(correctionDetailReads);
        ZigZagElliotCorrectionRecord record;
        int result = this.database.loadObservation(fromSource.fileName, fromSource.useCommonFolder, verifiedUid,
            fromRecord.runId, fromRecord.id, fromRecord.snapshotHash, fromSource.symbol, fromRecord.barTime,
            record, fromSource.mode);
        M5ObservationComparisonBuilder::applyReadResult(result, record, this.comparison);
        if (result < 0) {
            DrawWorkload::recordCheck(correctionDetailErrors);
            this.disconnect();
        } else if (version > 0 && this.comparison.available) {
            this.recent[this.nextSlot].state = this.cacheState;
            this.recent[this.nextSlot].data = this.comparison;
            this.nextSlot = (this.nextSlot + 1) % ArraySize(this.recent);
        }
    }

    /**
     * 取得時点の期限を引き継ぎ、同じ観測を往復しても再照合までの時間を延ばさない。
     */
    bool restoreRecent(const M5ObservationHistoryRecord &fromRecord, const string fromSymbol) {
        ulong nowTick = GetTickCount64();
        for (int i = 0; i < ArraySize(this.recent); i++) {
            if (this.recent[i].state.matches(fromRecord, fromSymbol) && !this.recent[i].state.isExpired(nowTick)) {
                this.cacheState = this.recent[i].state;
                this.comparison = this.recent[i].data;

                return true;
            }
        }

        return false;
    }
};

#endif // MSTNG_M5_OBSERVATION_SAVED_CORRECTION_MQH

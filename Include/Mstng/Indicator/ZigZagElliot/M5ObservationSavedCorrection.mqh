//+------------------------------------------------------------------+
//|                                M5ObservationSavedCorrection.mqh  |
//+------------------------------------------------------------------+
#ifndef MSTNG_M5_OBSERVATION_SAVED_CORRECTION_MQH
#define MSTNG_M5_OBSERVATION_SAVED_CORRECTION_MQH

#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryReader.mqh>
#include <Mstng\Database\ZigZagElliotCorrectionDatabase.mqh>
#include <Mstng\Draw\DrawElliotPanel.mqh>
#include <Mstng\Util\TimeUtil.mqh>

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
        this.observationId = -1;
        this.runId = 0;
        this.snapshotHash = "";
        this.loadedTick = 0;
    }

    /**
     * 元DBのRun UIDとキャッシュのハッシュを照合してから補正を読む。
     * 未取得・失敗は60秒後またはマーカーの再選択で再試行する。
     */
    void update(const M5ObservationHistoryRecord &fromRecord, const string fromSymbol,
            const string fromObservationDatabase, const bool fromCommon,
            const string fromCorrectionDatabase, const bool fromTester,
            ZigZagElliotM5ObservationHistoryReader &fromReader, DrawElliotPanel *fromPanel) {
        if (fromPanel == NULL) {
            return;
        }

        ulong nowTick = GetTickCount64();
        bool changed = this.observationId != fromRecord.id || this.runId != fromRecord.runId
            || this.snapshotHash != fromRecord.snapshotHash || this.comparison.barTime != fromRecord.barTime
            || this.comparison.symbolName != fromSymbol;
        if (changed || nowTick - this.loadedTick >= 60000) {
            this.observationId = fromRecord.id;
            this.runId = fromRecord.runId;
            this.snapshotHash = fromRecord.snapshotHash;
            this.loadedTick = nowTick;
            this.comparison.clear();
            this.comparison.symbolName = fromSymbol;
            this.comparison.timeFrame = PERIOD_M5;
            this.comparison.barTime = fromRecord.barTime;
            this.comparison.reason = "補正記録なし";
            if (!fromTester) {
                this.comparison.reason = "補正記録なし：補正収集はTESTER専用です。";
            } else if (fromRecord.id <= 0) {
                this.comparison.reason = "補正記録なし：元観測が未収録です。";
            } else if (fromRecord.snapshotHash == "") {
                this.comparison.reason = "補正記録なし：元観測の保存ハッシュがなく照合できません。";
            } else {
                this.load(fromRecord, fromSymbol, fromObservationDatabase, fromCommon,
                    fromCorrectionDatabase, fromReader);
            }
        }
        if (changed) {
            // 同時刻のRun・内容が変わった時も、前の補正後表示を持ち越さない。
            ElliotPanelComparisonData empty;
            fromPanel.updateSavedComparison(empty);
        }
        fromPanel.updateSavedComparison(this.comparison);
    }

private:
    /** 前回読込の元観測ID。 */
    long observationId;

    /** 前回読込の元Run ID。 */
    long runId;

    /** 表示キャッシュと補正保存を照合するハッシュ。 */
    string snapshotHash;

    /** 同じ選択を確認した端末稼働時間。 */
    ulong loadedTick;

    /** 一件だけを保持する補正前後と状態説明。 */
    ElliotPanelComparisonData comparison;

    /**
     * 既存DBを読み取り専用で開き、共通の復元処理を使って直ちに閉じる。
     */
    void load(const M5ObservationHistoryRecord &fromRecord, const string fromSymbol,
            const string fromObservationDatabase, const bool fromCommon,
            const string fromCorrectionDatabase, ZigZagElliotM5ObservationHistoryReader &fromReader) {
        string runUid = "";
        if (!fromReader.loadCorrectionRunUid(fromRecord, fromSymbol, runUid)) {
            this.comparison.reason = "補正情報の照合待ち：元観測のRun・保存内容を確認できません。";
            return;
        }

        ZigZagElliotCorrectionDatabase database;
        if (fromCorrectionDatabase == "" || !database.openReader(fromCorrectionDatabase, fromCommon)) {
            this.comparison.reason = "補正DBを開けません。補正検証DBファイル名とCommon設定を確認してください。";
            return;
        }

        ZigZagElliotCorrectionRecord record;
        int result = database.loadObservation(fromObservationDatabase, fromCommon, runUid, fromRecord.runId,
            fromRecord.id, fromRecord.snapshotHash, fromSymbol, fromRecord.barTime, record);
        database.close();
        if (result < 0) {
            this.comparison.reason = "補正DBの読込失敗：観測との関連情報または前後の保存値を復元できません。";
            return;
        }

        if (result == 0) {
            this.comparison.reason = "補正記録なし：選択したRun・観測ID・保存内容に一致する記録がありません。";
            return;
        }

        this.comparison.reason = record.reason;
        if (record.state == "APPLIED") {
            this.comparison.available = true;
            this.comparison.original = record.original;
            this.comparison.corrected = record.corrected;
            string direction = "SELL";
            if (record.correctedDirection == 1) {
                direction = "BUY";
            }
            this.comparison.reason = TimeUtil::convertTimeFrameToString((ENUM_TIMEFRAMES)record.correctionTimeFrame)
                + "を" + direction + "へ補正 / 観測専用：ENTRY未判定";
        } else if (record.state == "INPUT_INVALID") {
            this.comparison.reason = "補正判定不能：必要な時間足の分析方向が未取得です。";
        }
    }
};

#endif // MSTNG_M5_OBSERVATION_SAVED_CORRECTION_MQH

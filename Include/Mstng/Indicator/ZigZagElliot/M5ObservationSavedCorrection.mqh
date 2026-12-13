//+------------------------------------------------------------------+
//|                                M5ObservationSavedCorrection.mqh  |
//+------------------------------------------------------------------+
#ifndef MSTNG_M5_OBSERVATION_SAVED_CORRECTION_MQH
#define MSTNG_M5_OBSERVATION_SAVED_CORRECTION_MQH

#include <Mstng\Database\Query\M5ObservationIdentity.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryReader.mqh>
#include <Mstng\Database\ZigZagElliotCorrectionDatabase.mqh>
#include <Mstng\Draw\DrawElliotPanel.mqh>
#include <Mstng\Indicator\ZigZagElliot\M5ObservationCorrectionCacheState.mqh>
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
        this.cacheState.invalidate();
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
        bool changed = !this.cacheState.matches(fromRecord, fromSymbol);
        bool reload = changed || this.cacheState.isExpired(nowTick);
        if (!reload && fromPanel.hasSavedComparison()) {
            return;
        }

        if (reload) {
            this.cacheState.beginAttempt(fromRecord, fromSymbol, nowTick);
            this.comparison.clear();
            this.comparison.symbolName = fromSymbol;
            this.comparison.timeFrame = PERIOD_M5;
            this.comparison.barTime = fromRecord.barTime;
            this.comparison.reason = "補正記録なし";
            if (fromRecord.id <= 0) {
                this.comparison.reason = "補正記録なし：元観測が未収録です。";
            } else if (!M5ObservationIdentity::hasCorrectionKey(fromRecord)) {
                this.comparison.reason = "補正記録なし：元観測の保存ハッシュまたはRun UIDがなく照合できません。";
            } else {
                string mode = "LIVE";
                if (fromTester) {
                    mode = "TESTER";
                }

                int folder = 0;
                if (fromCommon) {
                    folder = FILE_COMMON;
                }

                // 補正DB未作成時は元観測の再照合と接続を省き、通常の再試行期限を待つ。
                if (fromCorrectionDatabase == "" || !FileIsExist(fromCorrectionDatabase, folder)) {
                    this.comparison.reason = mode + "補正DBが見つかりません。ファイル名とCommon設定を確認してください。";
                } else {
                    this.load(fromRecord, fromSymbol, fromObservationDatabase, fromCommon,
                        fromCorrectionDatabase, fromReader, mode);
                }
            }
        }

        fromPanel.updateSavedComparison(this.comparison, changed);
    }

private:
    /** 補正照会の対象と再試行期限。 */
    M5ObservationCorrectionCacheState cacheState;

    /** 一件だけを保持する補正前後と状態説明。 */
    ElliotPanelComparisonData comparison;

    /**
     * 既存DBを読み取り専用で開き、共通の復元処理を使って直ちに閉じる。
     */
    void load(const M5ObservationHistoryRecord &fromRecord, const string fromSymbol,
            const string fromObservationDatabase, const bool fromCommon,
            const string fromCorrectionDatabase, ZigZagElliotM5ObservationHistoryReader &fromReader,
            const string fromMode) {
        string verifiedUid = "";
        if (!fromReader.loadCorrectionRunUid(fromRecord, fromSymbol, verifiedUid, fromMode)) {
            this.comparison.reason = "補正情報の照合待ち：元観測のRun・保存内容を確認できません。";
            return;
        }

        ZigZagElliotCorrectionDatabase database;
        if (!database.openReader(fromCorrectionDatabase, fromCommon)) {
            this.comparison.reason = fromMode + "補正DBを開けません。ファイル名とCommon設定を確認してください。";
            return;
        }

        ZigZagElliotCorrectionRecord record;
        int result = database.loadObservation(fromObservationDatabase, fromCommon, verifiedUid, fromRecord.runId,
            fromRecord.id, fromRecord.snapshotHash, fromSymbol, fromRecord.barTime, record, fromMode);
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
            this.comparison.correctionTimeFrame = record.correctionTimeFrame;
            string original = "SELL";
            if (record.originalDirection == 1) {
                original = "BUY";
            }

            string direction = "SELL";
            if (record.correctedDirection == 1) {
                direction = "BUY";
            }
            this.comparison.reason = "補正あり " + TimeUtil::convertTimeFrameToString((ENUM_TIMEFRAMES)record.correctionTimeFrame)
                + " " + original + " → " + direction + " / 観測専用：ENTRY未判定";
        } else if (record.state == "INPUT_INVALID") {
            this.comparison.reason = "補正判定不能：必要な時間足の分析方向が未取得です。";
        }
    }
};

#endif // MSTNG_M5_OBSERVATION_SAVED_CORRECTION_MQH

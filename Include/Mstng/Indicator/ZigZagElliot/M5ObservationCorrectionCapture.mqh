//+------------------------------------------------------------------+
//|                           M5ObservationCorrectionCapture.mqh      |
//+------------------------------------------------------------------+
#ifndef MSTNG_M5_OBSERVATION_CORRECTION_CAPTURE_MQH
#define MSTNG_M5_OBSERVATION_CORRECTION_CAPTURE_MQH

#include <Mstng\Draw\ElliotPanelJpyAdapter.mqh>
#include <Mstng\Draw\ElliotPanelLiveAdapter.mqh>
#include <Mstng\ExpertAdvisor\M5DirectionCorrection.mqh>
#include <Mstng\ExpertAdvisor\ZigZagElliotObservationSnapshot.mqh>
#include <Mstng\Indicator\ZigZagElliot\M5ObservationCorrectionItem.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Util\JpyPipConversionCapture.mqh>
#include <Mstng\Util\TimeUtil.mqh>

/**
 * M5観測から共通補正だけを呼び、同じ観測時点の前後パネルを固定する。
 * ENTRY判定・通知・SignalCountを呼ばず、DB再試行時には再分析しない。
 */
class M5ObservationCorrectionCapture {
public:
    /**
     * 記録無効・未接続で初期化する。
     */
    M5ObservationCorrectionCapture() {
        this.enabled = false;
        this.corrected = NULL;
        this.fileName = "";
        this.useCommon = true;
        this.savedCount = 0;
        this.logger.setLevel(LOG_INFO);
    }

    /**
     * 借用分析は解放せず、所有する再分析領域と接続を解放する。
     */
    ~M5ObservationCorrectionCapture() { this.close(); }

    /**
     * LIVE・TESTERの起動設定。Runは最初の保存で通常観測Runから作る。
     */
    void configure(const bool fromEnabled, const string fromFile, const bool fromCommon) {
        this.close();
        this.enabled = fromEnabled;
        this.fileName = fromFile;
        this.useCommon = fromCommon;
    }

    /**
     * 機能が有効な場合true。
     */
    bool isEnabled() { return this.enabled; }

    /**
     * Run設定記録用に、起動時に固定した補正DB名を返す。
     */
    string getFileName() { return this.fileName; }

    /**
     * 元観測を変更せず、補正対象判定・再分析・前後表示値の固定を行う。
     */
    M5ObservationCorrectionItem *capture(ElliotAll *fromOriginal, const long fromAnalysisMs) {
        if (!this.enabled || fromOriginal == NULL || !fromOriginal.isAnalysisSucceeded
                || fromOriginal.elliotCurrent == NULL) {
            return NULL;
        }

        M5ObservationCorrectionItem *item = new M5ObservationCorrectionItem();
        if (item == NULL) {
            return NULL;
        }

        ulong started = GetTickCount64();
        ZeroMemory(item.record);
        item.record.symbolName = fromOriginal.marketContext.symbolName;
        item.record.barTime = fromOriginal.elliotCurrent.currentOhlcBarTime;
        item.record.analysisTime = fromOriginal.tradeTimeInfo.serverTime;
        item.record.entryResult = "OBSERVATION_ONLY";
        M5DirectionCorrectionResult result;
        M5DirectionCorrection::resolve(fromOriginal, fromOriginal.marketContext, true, true, result);
        if (result.state == "REQUIRED") {
            if (this.corrected == NULL) {
                this.corrected = new ElliotAll(fromOriginal.marketContext);
            }
            if (!M5DirectionCorrection::analyze(fromOriginal, this.corrected, result)) {
                this.releaseAnalysis();
            }
        }

        item.record.state = result.state;
        item.record.reason = result.reason;
        item.record.correctionTimeFrame = (int)result.timeFrame;
        item.record.originalDirection = result.originalDirection;
        item.record.correctedDirection = result.correctedDirection;
        if (result.state == "NONE") {
            item.record.reason = "補正なし：対象上位足はM5と同方向です。";
        } else if (result.state == "NOT_APPLICABLE") {
            item.record.reason = "補正対象外：逆方向の上位足が複数あります。";
        } else if (result.state == "ANALYSIS_FAILED") {
            item.record.reason = "補正波動の再分析に失敗しました。";
        } else if (result.state == "APPLIED") {
            // 観測では通貨強弱・ENTRY条件を取得しない。表示時に現在値で補完しない。
            CurrencyStrengthExecutionInfo strength;
            strength.reset();
            JpyPipConversion conversion;
            JpyPipConversionCapture::capture(item.record.symbolName, conversion);
            bool built = ElliotPanelLiveAdapter::build(fromOriginal, strength, false, "未取得", item.record.original)
                && ElliotPanelLiveAdapter::build(result.analysis, strength, false, "未取得", item.record.corrected);
            if (built) {
                ElliotPanelJpyAdapter::apply(conversion, item.record.original, false);
                ElliotPanelJpyAdapter::apply(conversion, item.record.corrected, false);
                item.record.reason = TimeUtil::convertTimeFrameToString(result.timeFrame) + " の分析方向をM5へ補正（観測専用）";
            } else {
                item.record.state = "SNAPSHOT_UNAVAILABLE";
                item.record.reason = "補正前後の表示情報を固定できませんでした。";
                item.record.original.clear();
                item.record.corrected.clear();
            }
        }
        if (iTime(item.record.symbolName, PERIOD_M5, 0) != item.record.barTime) {
            item.record.state = "ANALYSIS_FAILED";
            item.record.reason = "補正処理中にM5境界が変化したため、補正結果を破棄しました。元観測は保存します。";
            item.record.original.clear();
            item.record.corrected.clear();
        }
        item.analysisMs = fromAnalysisMs;
        item.correctionMs = (long)(GetTickCount64() - started);

        return item;
    }

    /**
     * 元観測を保存した後、そのID・Run・ハッシュへ関連付けて固定済み補正を保存する。
     * 失敗はfalseを返し、呼出元のFIFOで同じ内容を再試行する。
     */
    bool save(M5ObservationCorrectionItem *fromItem, const ZigZagElliotAlertRunEntity &fromRun,
            const ZigZagElliotObservationSnapshot &fromSnapshot,
            const string fromObservationDatabase, const bool fromCommon) {
        if (fromItem == NULL) {
            return true;
        }

        if (fromSnapshot.observation.runId != fromRun.id) {
            this.logger.info(__FUNCTION__, "Existing observation belongs to another run; correction is not attached");
            return true;
        }

        if (this.database.getRunId() <= 0) {
            ZigZagElliotAlertRunEntity run = fromRun;
            run.runUid += "_M5_CORRECTION";
            run.inputText += "|producer=M5_OBSERVATION_ALL|correction=M5_SHARED_V1|entry=NOT_EVALUATED";
            if (!this.database.openWriter(this.fileName, this.useCommon, "ALL", run)) {
                this.logger.error(__FUNCTION__, StringFormat(
                    "Observation correction database open failed; check file/schema/source mode. file=%s mode=%s; frozen record stays queued",
                    this.fileName, fromRun.sourceMode));
                return false;
            }
        }

        ulong started = GetTickCount64();
        bool saved = this.database.saveObservation(fromItem.record, fromObservationDatabase, fromCommon,
            fromRun.runUid, fromSnapshot.observation.runId, fromSnapshot.observation.id,
            fromSnapshot.observation.snapshotHash, fromItem.analysisMs, fromItem.correctionMs);
        if (!saved) {
            this.logger.error(__FUNCTION__, "Observation correction save failed; frozen record stays queued");
            return false;
        }

        this.savedCount++;
        if (this.savedCount == 1 || this.savedCount % 500 == 0 || fromItem.correctionMs >= 1000) {
            this.logger.info(__FUNCTION__, StringFormat(
                "M5 correction saved. runId=%I64d observationId=%I64d symbol=%s bar=%s state=%s analysisMs=%I64d correctionMs=%I64d saveMs=%I64u count=%d",
                this.database.getRunId(), fromSnapshot.observation.id, fromItem.record.symbolName,
                TimeToString(fromItem.record.barTime, TIME_DATE | TIME_SECONDS), fromItem.record.state,
                fromItem.analysisMs, fromItem.correctionMs, GetTickCount64() - started, this.savedCount));
        }

        return true;
    }

    /**
     * 起動終了時にリソースを解放する。
     */
    void close() {
        this.database.close();
        this.releaseAnalysis();
        this.enabled = false;
        this.savedCount = 0;
    }

private:
    /** 観測の補正を記録する場合true。 */
    bool enabled;

    /** 専用DBファイル名。 */
    string fileName;

    /** Commonを使用する場合true。 */
    bool useCommon;

    /** 保存件数。 */
    int savedCount;

    /** 順次処理で再利用する補正分析領域。 */
    ElliotAll *corrected;

    /** 専用DB接続。 */
    ZigZagElliotCorrectionDatabase database;

    /** 収集・保存ログ。 */
    Logger logger;

    /**
     * 補正失敗・終了時に分析領域を解放する。
     */
    void releaseAnalysis() {
        if (this.corrected != NULL) {
            delete this.corrected;
            this.corrected = NULL;
        }
    }
};

#endif // MSTNG_M5_OBSERVATION_CORRECTION_CAPTURE_MQH

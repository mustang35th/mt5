//+------------------------------------------------------------------+
//|                         ZigZagElliotM5ObservationHistoryData.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_HISTORY_DATA_MQH
#define MSTNG_M5_OBSERVATION_HISTORY_DATA_MQH

#include <Mstng\Common\ElliotWaveRowData.mqh>
#include <Mstng\Common\JpyPipConversion.mqh>

/** DB読込とチャート表示で共有する保存観測の最大枠数（上位足は開始時刻ごとに1枠）。 */
const int M5_OBSERVATION_MAX_SLOTS = 2000;

/**
 * 保存波動パネルへ渡す一時間足の保存波動。
 * 不明なフラグは-1、未記録の文字列・日時は空文字・0で保持する。
 */
struct M5ObservationHistoryFrame : public ElliotWaveRowData {
    /** 分析時間足。 */
    int timeFrame;

    /** 最新ポイントの保存サーバー時刻。 */
    datetime pointTime;

    /** 最新ポイントの保存日本時刻。未記録は0。 */
    datetime pointJstTime;

    /**
     * 保存値を未取得状態へ戻す。
     */
    void clear() {
        this.clearWaveValues();
        this.timeFrame = PERIOD_CURRENT;
        this.pointTime = 0;
        this.pointJstTime = 0;
    }
};

/**
 * 同じM5時刻の通貨強弱履歴にある一集計期間の順位と前M5比を保持する。
 */
struct M5ObservationHistoryStrengthPeriod {
    /** 両通貨の順位が有効な場合true。 */
    bool valid;

    /** 同じ参照元の直前M5と比較できた場合true。 */
    bool comparable;

    /** 基軸通貨の順位。未記録は0。 */
    int baseRank;

    /** 決済通貨の順位。未記録は0。 */
    int quoteRank;

    /** 決済通貨順位から基軸通貨順位を引いた値。 */
    int gap;

    /** 現在の順位差から直前M5の順位差を引いた値。 */
    int delta;

    /**
     * 数値と取得状態を未記録へ戻す。
     */
    void clear() {
        this.valid = false;
        this.comparable = false;
        this.baseRank = 0;
        this.quoteRank = 0;
        this.gap = 0;
        this.delta = 0;
    }
};

/**
 * 観測と同じM5時刻の通貨強弱DB履歴を保持する。
 * 観測保存時点のスナップショットとは区別し、強弱DBの取得元を併記する。
 */
struct M5ObservationHistoryStrength {
    /** 通貨強弱の参照設定が有効な場合true。 */
    bool enabled;

    /** 読取結果。未記録・取得失敗・無効などを区別する。 */
    string status;

    /** 基軸通貨名。 */
    string baseCurrency;

    /** 決済通貨名。 */
    string quoteCurrency;

    /** 選択した投票方式の表示名。 */
    string weightLabel;

    /** 実際に選択した通貨強弱履歴のLIVEまたはTESTER。 */
    string sourceMode;

    /** 通貨強弱DB内の集計ID。観測Run IDとは別の識別子。 */
    long runId;

    /** 通貨強弱履歴のM5開始サーバー時刻。 */
    datetime barTime;

    /** 通貨強弱DBの更新Unix時刻。観測取得サーバー時刻とは区別する。 */
    datetime updatedAt;

    /** 長中期の順位と前M5比。 */
    M5ObservationHistoryStrengthPeriod longMedium;

    /** 中短期の順位と前M5比。 */
    M5ObservationHistoryStrengthPeriod mediumShort;

    /**
     * 履歴と取得状態を初期化する。
     */
    void clear() {
        this.enabled = false;
        this.status = "未記録";
        this.baseCurrency = "";
        this.quoteCurrency = "";
        this.weightLabel = "";
        this.sourceMode = "";
        this.runId = 0;
        this.barTime = 0;
        this.updatedAt = 0;
        this.longMedium.clear();
        this.mediumShort.clear();
    }
};

/**
 * 一覧、補正照合、前後移動で使う保存観測の情報。
 * 7時間足・JPY換算・通貨強弱は選択した詳細だけに保持する。
 */
struct M5ObservationSummary {
    /** 保存観測ID。 */
    long id;

    /** 保存Run ID。 */
    long runId;

    /** 補正保存との照合に使う元観測のハッシュ。旧DBの未記録は空文字。 */
    string snapshotHash;

    /** 対象Runまたは補完元RunのUID。旧DBで未取得の場合は空文字。 */
    string runUid;

    /** 元観測との照合が済んだ補正状態。記録なし・読込不可は空文字。 */
    string correctionState;

    /** 補正成功時の対象時間足。未取得の場合はPERIOD_CURRENT。 */
    int correctionTimeFrame;

    /** 対象Runにない同時刻の観測を、設定が一致する過去Runから補完したか。 */
    bool isPreviousRun;

    /** 観測基準M5足のサーバー開始時刻。 */
    datetime barTime;

    /** 保存された観測基準M5足の日本時刻。未記録は0。 */
    datetime jstTime;

    /** 保存された分析取得サーバー時刻。未記録は0。 */
    datetime captureTime;

    /**
     * 一覧の観測を未取得状態へ戻す。
     */
    void clear() {
        this.id = 0;
        this.runId = 0;
        this.snapshotHash = "";
        this.runUid = "";
        this.correctionState = "";
        this.correctionTimeFrame = PERIOD_CURRENT;
        this.isPreviousRun = false;
        this.barTime = 0;
        this.jstTime = 0;
        this.captureTime = 0;
    }
};

/**
 * 選択された観測の詳細とMN1からM5までの固定7足。
 * M1波動や保存されていない日時は再計算で補完しない。
 */
struct M5ObservationHistoryRecord : M5ObservationSummary {
    /** 選択時に別DBから取得した同M5時刻の通貨強弱履歴。 */
    M5ObservationHistoryStrength strength;

    /** 観測保存時のJPY換算情報。 */
    JpyPipConversion jpyConversion;

    /** MN1・W1・D1・H4・H1・M15・M5の固定順。 */
    M5ObservationHistoryFrame frames[7];

    /**
     * 観測を未取得状態へ戻し、7時間足の順序を固定する。
     */
    void clear() {
        M5ObservationSummary::clear();
        this.strength.clear();
        this.jpyConversion.clear();

        int timeFrames[] = {PERIOD_MN1, PERIOD_W1, PERIOD_D1, PERIOD_H4, PERIOD_H1, PERIOD_M15, PERIOD_M5};
        for (int i = 0; i < 7; i++) {
            this.frames[i].clear();
            this.frames[i].timeFrame = timeFrames[i];
        }
    }

    /**
     * 未記録・詳細取得待ちの場合に、選択した一覧の情報だけを表示に引き継ぐ。
     */
    void restoreSummary(const M5ObservationSummary &fromSummary) {
        this.clear();
        this.id = fromSummary.id;
        this.runId = fromSummary.runId;
        this.snapshotHash = fromSummary.snapshotHash;
        this.runUid = fromSummary.runUid;
        this.correctionState = fromSummary.correctionState;
        this.correctionTimeFrame = fromSummary.correctionTimeFrame;
        this.isPreviousRun = fromSummary.isPreviousRun;
        this.barTime = fromSummary.barTime;
        this.jstTime = fromSummary.jstTime;
        this.captureTime = fromSummary.captureTime;
    }
};

/**
 * 選択された保存観測と一致する詳細だけを表示側に渡す。
 */
interface M5ObservationDetailSource {
    /**
     * 一覧取得後に観測が変わっていた場合はfalseを返す。
     */
    bool loadDetail(const M5ObservationSummary &fromSummary, M5ObservationHistoryRecord &fromDetail);
};

#endif // MSTNG_M5_OBSERVATION_HISTORY_DATA_MQH

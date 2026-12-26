//+------------------------------------------------------------------+
//|                                        M5ObservationReadData.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_READ_DATA_MQH
#define MSTNG_M5_OBSERVATION_READ_DATA_MQH

#include <Mstng\Database\Query\M5ObservationReuseRange.mqh>

/**
 * 通常観測の読込条件。設定Runと前回の取得Runを分けて保持する。
 */
struct M5ObservationReadRequest {
    /** 対象銘柄。 */
    string symbol;

    /** 実行元のLIVEまたはTESTER。 */
    string mode;

    /** 参照サーバー。 */
    string server;

    /** 設定Run。0は最新Runに追従する。 */
    long requestedRunId;

    /** 表示範囲の開始時刻。 */
    datetime startTime;

    /** 表示範囲の終了時刻（含まない）。 */
    datetime endTime;

    /** 表示できる観測の上限時刻。 */
    datetime knownTime;

    /** 前回取得したRun。 */
    long cachedRunId;

    /** 末尾差分の開始候補。0は全範囲。 */
    datetime incrementalStart;

    /** 前回の観測ID上限。 */
    long previousMaxId;

    /** 一覧表示用の列だけを取得する場合true。 */
    bool summaryOnly;

    /** LIVEのH1表示で、差分読込を正時から開始する場合true。 */
    bool allowLiveH1Read;

    /** 表示範囲変更時の再利用候補。 */
    M5ObservationReuseRange reuseRange;

    /** 再利用候補と照合するDB更新番号。 */
    long reuseVersion;
};

/**
 * 正常終了時の取得結果。観測配列は複製せず呼出側へ直接返す。
 */
struct M5ObservationReadResult {
    /** 取得したRun。対象なしは0。 */
    long resolvedRunId;

    /** 実際の読込開始時刻。 */
    datetime readStartTime;

    /** 同じ読取トランザクションで取得した観測ID上限。 */
    long maxId;

    /** 表示範囲の重複区間を再利用した場合true。 */
    bool reusedRange;
};

/**
 * 直近の一覧取得に成功した時点の詳細照合条件。一覧の各行が持つRunとは区別する。
 */
struct M5ObservationDetailContext {
    /** 一覧の基準Run。過去Runからの補完もこのRunを基準に再照合する。 */
    long runId;

    /** 一覧取得時の銘柄。 */
    string symbol;

    /** 一覧取得時の実行モード。 */
    string mode;

    /** 一覧取得時のサーバー。 */
    string server;

    /** 一覧取得時に参照できた最終時刻。 */
    datetime knownTime;

    /** 一覧取得時の分析バージョン。 */
    string analysisVersion;

    /** 一覧取得時の分析設定ハッシュ。 */
    string analysisHash;
};

#endif // MSTNG_M5_OBSERVATION_READ_DATA_MQH

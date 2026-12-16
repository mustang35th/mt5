//+------------------------------------------------------------------+
//|                                 ZigZagElliotAlertHistoryData.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_ALERT_HISTORY_DATA_MQH
#define MSTNG_ZIGZAG_ELLIOT_ALERT_HISTORY_DATA_MQH

#include <Mstng\Common\JpyPipConversion.mqh>

#include <Mstng\Database\Entity\Alert\ZigZagElliotAlertCorrectionEntity.mqh>
#include <Mstng\Database\Entity\Alert\ZigZagElliotAlertEntity.mqh>
#include <Mstng\Database\Entity\Alert\ZigZagElliotAlertPointEntity.mqh>
#include <Mstng\Database\Entity\Alert\ZigZagElliotAlertRunEntity.mqh>
#include <Mstng\Database\Entity\Alert\ZigZagElliotAlertTimeFrameEntity.mqh>

/**
 * 保存分析の表示モード。
 */
enum ZigZagElliotAlertHistoryView {
    ALERT_HISTORY_SELECTED = 0,
    ALERT_HISTORY_ORIGINAL = 1,
    ALERT_HISTORY_COMPARISON = 2
};

/**
 * ツールチップ用の一時間足の保存情報。不明な項目は空文字で保持する。
 */
struct ZigZagElliotAlertHistoryWaveSummary {
    /** 重複行を不明として扱うための読取済みフラグ。 */
    bool recorded;

    /** isBuyに対応するBまたはS。 */
    string direction;

    /** EMA200のBまたはS。対象外・方向なしは空。 */
    string emaDirection;

    /** 主波ラベル。 */
    string wave;

    /** 副次波ラベル。 */
    string subWave;

    /** 同じ分析の最新ポイントに保存された再カウント前の主波ラベル。 */
    string originalWave;

    /** 確定は確、未確定は未。 */
    string state;

    /**
     * 未取得の文字列をNULLではなく空文字へ初期化する。
     */
    void clear() {
        this.recorded = false;
        this.direction = "";
        this.emaDirection = "";
        this.wave = "";
        this.subWave = "";
        this.originalWave = "";
        this.state = "";
    }
};

/**
 * 全件表示用の保存ラベルと8時間足の概要を保持する。詳細分析は選択時に読み取る。
 */
struct ZigZagElliotAlertHistoryMarker {
    /** 保存アラートID。 */
    long alertId;

    /** アラートの表示時間足。 */
    ENUM_TIMEFRAMES timeFrame;

    /** 発生足のサーバー時刻。 */
    datetime barTime;

    /** 判定サーバー時刻。 */
    datetime serverTime;

    /** 保存された判定JST。 */
    datetime jstTime;

    /** 元分析の対象時間足の保存始値。 */
    double price;

    /** 保存されたBUYまたはSELL。 */
    string side;

    /** 保存されたENTRY成立フラグ。 */
    int isEntry;

    /** 保存されたENTRY結果。 */
    string entryResult;

    /** 保存された採用文字、未記録時は元文字。 */
    string text;

    /** 保存された補正内容の説明。 */
    string correctionText;

    /** 採用分析を特定した保存状態。 */
    string correctionStatus;

    /** MN1・W1・D1・H4・H1・M15・M5・M1の保存概要。 */
    ZigZagElliotAlertHistoryWaveSummary waves[8];

    /** ラベル表示に必要な保存値を確認できた場合true。 */
    bool available;
};

/**
 * 同じ通貨・時間足の保存アラートから集計したRun選択用の概要。
 * 保存範囲はアラート発生足の最小・最大時刻で、テスター指定期間とは区別する。
 */
struct ZigZagElliotAlertHistoryRun {
    /** 保存Run ID。 */
    long id;

    /** 保存された実行開始日時文字列。現在の時差で再変換しない。 */
    string startedAtText;

    /** 保存元モード。LIVE・TESTER等。 */
    string sourceMode;

    /** 保存時の条件バージョン。 */
    string strategyVersion;

    /** 最初の保存アラート発生足（サーバー時刻）。 */
    datetime firstBarTime;

    /** 最後の保存アラート発生足（サーバー時刻）。 */
    datetime lastBarTime;

    /** 同じ通貨・時間足のAlert件数。 */
    long alertCount;

    /** 同じ通貨・時間足のENTRY成立件数。 */
    long entryCount;
};

/**
 * 一つのアラートに保存された元分析と補正分析を保持する。
 * 現在の相場から再分析した値は保持しない。
 */
class ZigZagElliotAlertHistorySnapshot {
public:
    /** アラート保存時のJPY換算情報。 */
    JpyPipConversion jpyConversion;

    /** 保存されたアラートと最終判定。 */
    ZigZagElliotAlertEntity alert;

    /** 保存元Run。 */
    ZigZagElliotAlertRunEntity run;

    /** 通貨強弱の保存状態。取得済み・未記録・取得不可・フィルターOFF。 */
    string strengthState;

    /** 追加の判定フラグの保存状態。取得済み・未記録・保存値不正。 */
    string judgmentState;

    /** 補正メタデータ。 */
    ZigZagElliotAlertCorrectionEntity correction;

    /** APPLIED、NONE、UNRECORDED、INCOMPLETE。 */
    string correctionStatus;

    /** 補正情報を利用できない理由。 */
    string correctionReason;

    /** 元の保存分析を描画できる場合true。 */
    bool originalAvailable;

    /** 元分析を利用できない理由。 */
    string originalReason;

    /** 元分析の時間足。 */
    ZigZagElliotAlertTimeFrameEntity originalTimeFrames[];

    /** 元分析の最新Waveポイント。 */
    ZigZagElliotAlertPointEntity originalPoints[];

    /** 補正分析の時間足。 */
    ZigZagElliotAlertTimeFrameEntity correctedTimeFrames[];

    /** 補正分析の最新Waveポイント。 */
    ZigZagElliotAlertPointEntity correctedPoints[];

    /**
     * 空の保存分析を初期化する。
     */
    ZigZagElliotAlertHistorySnapshot() {
        this.clear();
    }

    /**
     * 前に選択したアラートの情報をすべて解放する。
     */
    void clear() {
        ZeroMemory(this.alert);
        this.jpyConversion.clear();
        ZeroMemory(this.run);
        this.strengthState = "未記録";
        this.judgmentState = "未記録";
        ZeroMemory(this.correction);
        this.correctionStatus = "UNRECORDED";
        this.correctionReason = "";
        this.originalAvailable = false;
        this.originalReason = "";
        ArrayFree(this.originalTimeFrames);
        ArrayFree(this.originalPoints);
        ArrayFree(this.correctedTimeFrames);
        ArrayFree(this.correctedPoints);
    }
};

#endif

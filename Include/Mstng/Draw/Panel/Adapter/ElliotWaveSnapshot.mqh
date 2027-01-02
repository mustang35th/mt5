//+------------------------------------------------------------------+
//|                                           ElliotWaveSnapshot.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_WAVE_SNAPSHOT_MQH
#define MSTNG_ELLIOT_WAVE_SNAPSHOT_MQH

#include <Mstng\Elliot\ElliotAll.mqh>

/**
 * 1時間足について、波動の表示に必要な値だけを保持する。
 * 分析オブジェクトへの参照は残さず、主波と副波を分けて保存する。
 */
struct ElliotWaveSnapshot {
    /** 波動とポイントの取得済みフラグ。 */
    bool available;

    /** 最新Waveが上昇方向の場合true。オシレーターの売買方向とは区別する。 */
    bool isUptrend;

    /** エントリーの波動条件と同じ最新ポイントの主波ラベル。 */
    string mainLabel;

    /** 詳細表示に使う最新ポイントの副波ラベル。 */
    string subLabel;

    /** 最新Waveが確定している場合true。 */
    bool confirmed;

    /** 最新ポイントがZigZagから補完された場合true。 */
    bool addedPoint;

    /** 最新ポイントのバー開始サーバー時刻。 */
    datetime pointTime;

    /**
     * 未取得状態で生成する。
     */
    ElliotWaveSnapshot() {
        this.reset();
    }

    /**
     * 保持していた波動情報を破棄する。
     */
    void reset() {
        this.available = false;
        this.isUptrend = false;
        this.mainLabel = "";
        this.subLabel = "";
        this.confirmed = false;
        this.addedPoint = false;
        this.pointTime = 0;
    }

    /**
     * 既に分析された時間足の最新波動を値として保存する。
     *
     * @param fromElliot 採用分析の時間足。参照だけを行い、所有しない。
     */
    void capture(Elliot *fromElliot) {
        this.reset();
        if (fromElliot == NULL) {
            return;
        }

        Wave *wave = fromElliot.getLatestWave();
        ZigZagPoint *point = fromElliot.getLatestPoint();
        if (wave == NULL || point == NULL || point.elliotLabel == "") {
            return;
        }

        this.captureValues(wave, point);
    }

    /**
     * 確認済みの波動とポイントを転記する。パネルは主波ラベルが空でも他の列を表示する。
     */
    void captureValues(Wave *fromWave, ZigZagPoint *fromPoint) {
        this.available = true;
        this.isUptrend = fromWave.isUptrend;
        this.mainLabel = fromPoint.elliotLabel;
        this.subLabel = fromPoint.subElliotLabel;
        this.confirmed = fromWave.isConfirmed;
        this.addedPoint = fromPoint.isAddedPoint;
        this.pointTime = fromPoint.barTime;
    }
};

#endif // MSTNG_ELLIOT_WAVE_SNAPSHOT_MQH

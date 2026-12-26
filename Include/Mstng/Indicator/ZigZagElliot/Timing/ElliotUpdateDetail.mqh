//+------------------------------------------------------------------+
//|                                           ElliotUpdateDetail.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_UPDATE_DETAIL_MQH
#define MSTNG_ELLIOT_UPDATE_DETAIL_MQH

/**
 * 同じインジケーターのタイマー内で計測する区間。保存と復元は親区間の内数。
 */
enum ElliotUpdatePart {
    detailAnalysisPrepare,
    detailStrengthWait,
    detailAlertDecision,
    detailAlertSave,
    detailAlertDisplay,
    detailPanelRestore,
    detailStatusRestore,
    detailChangePrepare,
    detailChangeView,
    detailChangeFit,
    detailChangeHorizontal,
    detailChangeWaves,
    detailChangeLayers,
    detailPartCount
};

/**
 * タイマー中の更新処理を呼出階層をまたいで集計する。
 * タイマー開始時に初期化し、最長イベントだけをログ用に退避する。
 * アラート実行には保存と通知、状態欄の復元には復元要求と同時に行う観測更新を含む。
 */
class ElliotUpdateDetail {
public:
    /**
     * タイマー開始時に前回の内訳を消去する。
     */
    static void begin() {
        ArrayInitialize(elapsed, 0);
        active = true;
    }

    /**
     * タイマー以外のイベントは集計しない。
     */
    static void stop() {
        active = false;
    }

    /**
     * 計測中だけ区間の開始時刻を取得する。
     */
    static ulong start() {
        if (!active) {
            return 0;
        }

        return GetMicrosecondCount();
    }

    /**
     * 複数回実行する区間も同じイベントに合算する。
     */
    static void finish(const ElliotUpdatePart fromPart, const ulong fromStart) {
        if (!active || fromStart == 0) {
            return;
        }

        ulong now = GetMicrosecondCount();
        if (now >= fromStart) {
            elapsed[fromPart] += now - fromStart;
        }
    }

    /**
     * 最長イベントの退避用にマイクロ秒を返す。
     */
    static ulong read(const int fromPart) {
        return elapsed[fromPart];
    }

private:
    /** タイマー計測中のみ有効。 */
    static bool active;

    /** 呼出元別の経過時間。 */
    static ulong elapsed[detailPartCount];
};

bool ElliotUpdateDetail::active = false;
ulong ElliotUpdateDetail::elapsed[detailPartCount];

#endif // MSTNG_ELLIOT_UPDATE_DETAIL_MQH

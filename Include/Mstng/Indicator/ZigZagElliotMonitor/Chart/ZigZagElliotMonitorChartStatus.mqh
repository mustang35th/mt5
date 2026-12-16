//+------------------------------------------------------------------+
//|                               ZigZagElliotMonitorChartStatus.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_MONITOR_CHART_STATUS_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_MONITOR_CHART_STATUS_MQH

/** 監視一覧の選定状態と、手動・自動チャート操作の結果。 */
enum ENUM_ZIGZAG_MONITOR_CHART_STATUS {
    ZIGZAG_MONITOR_CHART_NONE,
    ZIGZAG_MONITOR_CHART_TESTER,
    ZIGZAG_MONITOR_CHART_NOT_READY,
    ZIGZAG_MONITOR_CHART_NOT_ENTRY,
    ZIGZAG_MONITOR_CHART_INVALID,
    ZIGZAG_MONITOR_CHART_PROCESSED,
    ZIGZAG_MONITOR_CHART_MANAGEMENT_FAILED,
    ZIGZAG_MONITOR_CHART_LOOKUP_FAILED,
    ZIGZAG_MONITOR_CHART_EXISTING,
    ZIGZAG_MONITOR_CHART_LIMIT,
    ZIGZAG_MONITOR_CHART_OPEN_FAILED,
    ZIGZAG_MONITOR_CHART_OPENED,
    ZIGZAG_MONITOR_CHART_TEMPLATE_ACCEPTED,
    ZIGZAG_MONITOR_CHART_TEMPLATE_FAILED,
    ZIGZAG_MONITOR_CHART_NO_SYMBOL,
    ZIGZAG_MONITOR_CHART_RECHECK_FAILED,
    ZIGZAG_MONITOR_CHART_WAIT,
    ZIGZAG_MONITOR_CHART_OFF,
    ZIGZAG_MONITOR_CHART_EXPIRED,
    ZIGZAG_MONITOR_CHART_EXCLUDED,
    ZIGZAG_MONITOR_CHART_CANDIDATE,
    ZIGZAG_MONITOR_CHART_BEST_OFF
};

/**
 * チャートの表示文と、次回の選定に使う判定を一か所で管理する。
 */
class ZigZagElliotMonitorChartStatus {
public:
    /**
     * 表示状態と手動・優先の表示用接頭辞を同時に更新する。
     */
    void set(const ENUM_ZIGZAG_MONITOR_CHART_STATUS fromStatus, const string fromPrefix = "") {
        this.status = fromStatus;
        this.text = fromPrefix + ZigZagElliotMonitorChartStatus::label(fromStatus);
    }

    /**
     * 前のM1で未選定のまま残った候補だけを識別する。
     */
    bool isWaiting() {
        return this.status == ZIGZAG_MONITOR_CHART_WAIT;
    }

    /**
     * 一覧とログに共通で使用する表示文を返す。
     */
    string getText() {
        return this.text;
    }

    /**
     * テンプレート適用が失敗しても、新規チャート自体は確保済みとして扱う。
     */
    static bool hasChart(const ENUM_ZIGZAG_MONITOR_CHART_STATUS fromStatus) {
        return fromStatus == ZIGZAG_MONITOR_CHART_EXISTING || fromStatus == ZIGZAG_MONITOR_CHART_OPENED
            || fromStatus == ZIGZAG_MONITOR_CHART_TEMPLATE_ACCEPTED || fromStatus == ZIGZAG_MONITOR_CHART_TEMPLATE_FAILED;
    }

    /**
     * 内部状態に対応する日本語の表示文を返す。
     */
    static string label(const ENUM_ZIGZAG_MONITOR_CHART_STATUS fromStatus) {
        switch (fromStatus) {
            case ZIGZAG_MONITOR_CHART_NONE: return "—";
            case ZIGZAG_MONITOR_CHART_TESTER: return "テスター対象外";
            case ZIGZAG_MONITOR_CHART_NOT_READY: return "未初期化";
            case ZIGZAG_MONITOR_CHART_NOT_ENTRY: return "対象外";
            case ZIGZAG_MONITOR_CHART_INVALID: return "入力不正";
            case ZIGZAG_MONITOR_CHART_PROCESSED: return "処理済み";
            case ZIGZAG_MONITOR_CHART_MANAGEMENT_FAILED: return "管理失敗";
            case ZIGZAG_MONITOR_CHART_LOOKUP_FAILED: return "参照失敗";
            case ZIGZAG_MONITOR_CHART_EXISTING: return "既存表示";
            case ZIGZAG_MONITOR_CHART_LIMIT: return "上限";
            case ZIGZAG_MONITOR_CHART_OPEN_FAILED: return "起動失敗";
            case ZIGZAG_MONITOR_CHART_OPENED: return "表示済み";
            case ZIGZAG_MONITOR_CHART_TEMPLATE_ACCEPTED: return "テンプレ受付";
            case ZIGZAG_MONITOR_CHART_TEMPLATE_FAILED: return "テンプレ失敗";
            case ZIGZAG_MONITOR_CHART_NO_SYMBOL: return "銘柄なし";
            case ZIGZAG_MONITOR_CHART_RECHECK_FAILED: return "起動直前の再確認で見送り";
            case ZIGZAG_MONITOR_CHART_WAIT: return "選定待ち";
            case ZIGZAG_MONITOR_CHART_OFF: return "自動表示OFF";
            case ZIGZAG_MONITOR_CHART_EXPIRED: return "前回M1見送り";
            case ZIGZAG_MONITOR_CHART_EXCLUDED: return "選定除外（気配・足・spread）";
            case ZIGZAG_MONITOR_CHART_CANDIDATE: return "候補（非選定）";
            case ZIGZAG_MONITOR_CHART_BEST_OFF: return "優先候補（自動表示OFF）";
        }

        return "—";
    }

private:
    /** 表示文の変更に依存しない状態。 */
    ENUM_ZIGZAG_MONITOR_CHART_STATUS status;

    /** 手動・優先の接頭辞を含む表示文。 */
    string text;
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_MONITOR_CHART_STATUS_MQH

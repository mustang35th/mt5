//+------------------------------------------------------------------+
//|                                      ZigZagElliotEntryPolicy.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_ENTRY_POLICY_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_ENTRY_POLICY_MQH

#include <Mstng\Common\H1RangeWarning.mqh>

/** 通常版・Monitorとも補正前の同一シグナルの初回だけを通知対象にする。 */
const int ZZE_ENTRY_SIGNAL_COUNT = 1;

/** 判定時とMonitorの表示直前で共有する上限（pips）。 */
const double ZZE_M1_SPREAD_LIMIT_PIPS = 3.0;
const double ZZE_M5_SPREAD_LIMIT_PIPS = 5.0;

/** 通常版とMonitorでH4の実測EMA200方向一致をM1シグナルの必須条件にする。 */
const bool ZZE_M1_H4_EMA200_FILTER_ENABLED = true;

/** 通常版とMonitorのM1初回シグナルで、同方向のH1親波の値幅をENTRY条件に使う。 */
const bool ZZE_M1_H1_RANGE_FILTER_ENABLED = true;

/** 銘柄・親波番号ごとの通常pipsの上限。統計方式（P50・P75・P90）から選ぶ。 */
const H1RangeWarningMode ZZE_M1_H1_RANGE_FILTER_MODE = H1_RANGE_WARNING_P50;

/** 通常版M5でH4の実測EMA200方向一致をシグナルの必須条件にする。 */
const bool ZZE_M5_H4_EMA200_FILTER_ENABLED = true;

/** 通常版M5の初回シグナルで、同方向のH1親波の値幅をENTRY条件に使う。 */
const bool ZZE_M5_H1_RANGE_FILTER_ENABLED = true;

/** 通常版M5の銘柄・親波番号別の閾値。M1とは独立して選択する。 */
const H1RangeWarningMode ZZE_M5_H1_RANGE_FILTER_MODE = H1_RANGE_WARNING_P50;

/** 通常版M15はH1とH4の実測EMA200方向を確認する。 */
const bool ZZE_M15_H4_EMA200_FILTER_ENABLED = true;

/** 通常版M15の初回シグナルで同方向のH1親波の値幅を制限する。 */
const bool ZZE_M15_H1_RANGE_FILTER_ENABLED = true;

/** 通常版M15のENTRY・パネル・メールで共有する銘柄・親波番号別の閾値。 */
const H1RangeWarningMode ZZE_M15_H1_RANGE_FILTER_MODE = H1_RANGE_WARNING_P50;

/** 通常版H1の初回シグナルで、同方向のH1親波の値幅を制限する。 */
const bool ZZE_H1_H1_RANGE_FILTER_ENABLED = true;

/** 通常版H1のENTRY・波動パネル・保存に使う銘柄・親波番号別の閾値。 */
const H1RangeWarningMode ZZE_H1_H1_RANGE_FILTER_MODE = H1_RANGE_WARNING_P50;

/**
 * 通常版の売買判定とRun保存で共有する、時間足ごとのエントリー条件。
 * Monitorは通常版M1・M5と同じ設定を使用する。
 */
struct ZigZagElliotEntryPolicy {
    /** シグナル成立前にH4実測EMA200の方向一致を要求する。 */
    bool requireH4Ema200;

    /** 初回成立後にH1親波の値幅を制限する。 */
    bool limitH1Range;

    /** H1親波の統計閾値方式。 */
    H1RangeWarningMode rangeMode;

    /**
     * Monitorと通常版で判定を比較し、自動表示の設定を共有できる時間足。
     */
    static bool supportsMonitor(const ENUM_TIMEFRAMES fromFrame) {
        return fromFrame == PERIOD_M1 || fromFrame == PERIOD_M5;
    }

    /**
     * M1・M5のスプレッド上限をpipsで返す。対象外では判定を許可しない。
     */
    static double spreadLimit(const ENUM_TIMEFRAMES fromFrame) {
        if (fromFrame == PERIOD_M1) {
            return ZZE_M1_SPREAD_LIMIT_PIPS;
        }

        if (fromFrame == PERIOD_M5) {
            return ZZE_M5_SPREAD_LIMIT_PIPS;
        }

        return -1.0;
    }

    /**
     * 上限ちょうどを許可する。再取得した気配の差分には浮動小数点誤差だけを許容する。
     */
    static bool acceptsSpread(const ENUM_TIMEFRAMES fromFrame, const double fromSpread) {
        return MathIsValidNumber(fromSpread) && fromSpread >= 0.0
            && fromSpread <= spreadLimit(fromFrame) + 0.000000001;
    }

    /**
     * 判定・表示用のH1値幅注意方式を返す。対象外の表示足でも中央値を使用する。
     */
    static H1RangeWarningMode resolveRangeMode(const ENUM_TIMEFRAMES fromTimeFrame) {
        ZigZagElliotEntryPolicy policy;
        if (policy.load(fromTimeFrame)) {
            return policy.rangeMode;
        }

        return H1_RANGE_WARNING_P50;
    }

    /**
     * 通常版の対象時間足に対応するエントリー設定を読み込む。
     * @return 対象外の足では設定を変更せずfalseを返す。
     */
    bool load(const ENUM_TIMEFRAMES fromTimeFrame) {
        switch (fromTimeFrame) {
            case PERIOD_M1:
                this.loadM1();
                break;
            case PERIOD_M5:
                this.loadM5();
                break;
            case PERIOD_M15:
                this.loadM15();
                break;
            case PERIOD_H1:
                this.loadH1();
                break;
            default:
                return false;
        }

        return true;
    }

    /**
     * M1の判定・保存に使う全項目を設定する。
     */
    void loadM1() {
        this.requireH4Ema200 = ZZE_M1_H4_EMA200_FILTER_ENABLED;
        this.limitH1Range = ZZE_M1_H1_RANGE_FILTER_ENABLED;
        this.rangeMode = ZZE_M1_H1_RANGE_FILTER_MODE;
    }

    /**
     * M5の判定・保存に使う全項目を設定する。
     */
    void loadM5() {
        this.requireH4Ema200 = ZZE_M5_H4_EMA200_FILTER_ENABLED;
        this.limitH1Range = ZZE_M5_H1_RANGE_FILTER_ENABLED;
        this.rangeMode = ZZE_M5_H1_RANGE_FILTER_MODE;
    }

    /**
     * 通常版M15の判定・保存に使う全項目を設定する。
     */
    void loadM15() {
        this.requireH4Ema200 = ZZE_M15_H4_EMA200_FILTER_ENABLED;
        this.limitH1Range = ZZE_M15_H1_RANGE_FILTER_ENABLED;
        this.rangeMode = ZZE_M15_H1_RANGE_FILTER_MODE;
    }

    /**
     * 通常版H1ではH4・H1の実測EMA200を確認し、初回成立後にH1親波の値幅を判定する。
     */
    void loadH1() {
        this.requireH4Ema200 = true;
        this.limitH1Range = ZZE_H1_H1_RANGE_FILTER_ENABLED;
        this.rangeMode = ZZE_H1_H1_RANGE_FILTER_MODE;
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_ENTRY_POLICY_MQH

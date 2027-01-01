//+------------------------------------------------------------------+
//|                                           ElliotTableRowData.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_TABLE_ROW_DATA_MQH
#define MSTNG_DRAW_ELLIOT_TABLE_ROW_DATA_MQH

#include <Mstng\Common\ElliotWaveRowData.mqh>

/**
 * 現在の分析結果と保存済み観測が共有する、一時間足分の表表示データ。
 * 値の取得・分析は行わず、不明な状態と取得済みのゼロを区別して保持する。
 */
struct ElliotTableRowData : public ElliotWaveRowData {
    /** 表示する時間足名。 */
    string timeFrameLabel;

    /** 最新点の副次波番号。ラベルだけを保持する保存データは-1。 */
    int subWaveIndex;

    /** H1エントリー用のH4親値幅注意。対象外は空文字。 */
    string parentRangeWarningText;

    /** 表示中のH1・H4副次波に対する注意文。対象外は空文字。 */
    string subWaveWarningText;

    /** この行の値幅を注意色で表示する場合true。 */
    bool rangeWarning;

    /** 値幅注意の取得元と根拠。 */
    string rangeWarningText;

    /**
     * 表示元データが未取得の状態で初期化する。
     */
    ElliotTableRowData() {
        this.clear();
    }

    /**
     * 取得済み状態を解除し、方向・判定を不明へ戻す。
     */
    void clear() {
        this.clearWaveValues();
        this.timeFrameLabel = "";
        this.subWaveIndex = -1;
        this.parentRangeWarningText = "";
        this.subWaveWarningText = "";
        this.rangeWarning = false;
        this.rangeWarningText = "";
    }

    /**
     * 方向と確定状態を設定する。保存時に不明だった値はそのまま引き継ぐ。
     */
    void setWaveState(const bool fromHasData, const int fromIsBuy, const int fromIsUptrend,
            const int fromIsConfirmed, const int fromIsAdded) {
        this.hasData = fromHasData;
        this.isBuy = fromIsBuy;
        this.isUptrend = fromIsUptrend;
        this.isConfirmed = fromIsConfirmed;
        this.isAdded = fromIsAdded;
    }

    /**
     * 主波・副波・元波と判定に使う番号を設定する。保存行にない副波番号は不明とする。
     */
    void setWaveLabels(const string fromMainWave, const string fromSubWave, const string fromOriginalWave,
            const int fromOriginalWaveIndex, const int fromPreviousMotiveSubElliotIndex, const int fromSubWaveIndex = -1) {
        this.mainWave = fromMainWave;
        this.subWave = fromSubWave;
        this.originalWave = fromOriginalWave;
        this.originalWaveIndex = fromOriginalWaveIndex;
        this.previousMotiveSubElliotIndex = fromPreviousMotiveSubElliotIndex;
        this.subWaveIndex = fromSubWaveIndex;
    }

    /**
     * 最新点の値幅・比率・価格を設定する。保存行は項目別に取得有無を指定する。
     */
    void setPointValues(const double fromPipsDiff, const double fromFibonacciPercent,
            const double fromFibonacciExpansionPercent, const double fromRate,
            const bool fromHasPipsDiff = true, const bool fromHasFibonacciPercent = true,
            const bool fromHasFibonacciExpansionPercent = true, const bool fromHasRate = true) {
        this.pointPipsDiff = fromPipsDiff;
        this.hasPointPipsDiff = fromHasPipsDiff;
        this.pointFibonacciPercent = fromFibonacciPercent;
        this.hasPointFibonacciPercent = fromHasFibonacciPercent;
        this.pointFibonacciExpansionPercent = fromFibonacciExpansionPercent;
        this.hasPointFibonacciExpansionPercent = fromHasFibonacciExpansionPercent;
        this.pointRate = fromRate;
        this.hasPointRate = fromHasRate;
    }
};

/**
 * 表の表示色と補正DBの互換色を保持する。
 * 分析方向と波動方向を独立して扱い、表示先から配色を指定できる。
 */
struct ElliotTablePalette {
    /** BUY分析方向の色。 */
    color upColor;

    /** SELL分析方向の色。 */
    color downColor;

    /** 未確定BUY波動の色。 */
    color unconfirmedUpColor;

    /** 未確定SELL波動の色。 */
    color unconfirmedDownColor;

    /** 補完ポイントの色。 */
    color addedColor;

    /** 未記録・不明・静かな値動きの色。 */
    color unknownColor;

    /** NONE・通常の値動きの色。 */
    color neutralColor;

    /** 活発な値動きの色。 */
    color movementActiveColor;

    /** 補正DBの保存形式と互換性を保つ旧上昇波動色。 */
    color waveUpColor;

    /** 補正DBの保存形式と互換性を保つ旧下降波動色。 */
    color waveDownColor;

    /**
     * チャートと保存波動パネルで使用する標準配色を設定する。
     */
    ElliotTablePalette() {
        this.upColor = clrAqua;
        this.downColor = clrHotPink;
        this.unconfirmedUpColor = clrDodgerBlue;
        this.unconfirmedDownColor = clrMagenta;
        this.addedColor = clrWhite;
        this.unknownColor = clrSilver;
        this.neutralColor = clrWhite;
        this.movementActiveColor = clrDodgerBlue;
        this.waveUpColor = clrDeepSkyBlue;
        this.waveDownColor = clrPlum;
    }
};

#endif // MSTNG_DRAW_ELLIOT_TABLE_ROW_DATA_MQH

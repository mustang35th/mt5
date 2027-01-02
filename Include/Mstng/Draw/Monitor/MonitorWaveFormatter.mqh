//+------------------------------------------------------------------+
//|                                         MonitorWaveFormatter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_MONITOR_WAVE_FORMATTER_MQH
#define MSTNG_MONITOR_WAVE_FORMATTER_MQH

#include <Mstng\Common\AlertCorrectionTimeFrame.mqh>
#include <Mstng\Draw\Monitor\MonitorTimeFormatter.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Scan\ZigZagElliotMonitorSymbolState.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorFrame.mqh>

/**
 * 上位足と監視足の波動と補正情報の文字列・色・詳細を組み立てる。
 */
class MonitorWaveFormatter {
public:
    /**
     * 単一セルとツールチップで共用する波動一覧の全文を返す。
     */
    static string getWaveCellText(const ZigZagElliotMonitorWaveSnapshot &fromWaves) {
        if (!fromWaves.analyzed) {
            return "未分析";
        }

        if (!fromWaves.adopted) {
            return "未採用";
        }

        string text = MonitorWaveFormatter::getWaveText(fromWaves.upper) + " / " + MonitorWaveFormatter::getWaveText(fromWaves.current);
        if (fromWaves.correctionTimeFrame != PERIOD_CURRENT) {
            text += " 補";
        }

        return text;
    }

    /**
     * 波番号や補正波文字を変えず、実際の波動方向の矢印を付ける。
     */
    static string getWaveText(const ZigZagElliotMonitorWaveInfo &fromWave) {
        if (!fromWave.available || fromWave.mainLabel == "") {
            return "—";
        }

        if (fromWave.isUptrend) {
            return "▲" + fromWave.mainLabel;
        }

        return "▼" + fromWave.mainLabel;
    }

    /**
     * 現在足の取得済み波動だけを方向色にし、過去・確認中・未取得は灰色にする。
     */
    static color getWaveColor(const ZigZagElliotMonitorWaveInfo &fromWave, const bool fromFresh) {
        if (!fromFresh || !fromWave.available || fromWave.mainLabel == "") {
            return C'119,132,148';
        }

        if (fromWave.isUptrend) {
            return clrAqua;
        }

        return clrHotPink;
    }

    /**
     * 採用状態、両足の詳細、補正対象と分析時刻を説明する。
     */
    static string getWaveTooltip(ZigZagElliotMonitorSymbolState *fromState, const bool fromActive,
            const datetime fromCurrentBarTime) {
        string text = fromState.canonicalSymbolName + " / 波動 " + MonitorFrame::waves()
            + "\n表示：" + MonitorWaveFormatter::getWaveCellText(fromState.result.waves);
        if (!fromState.result.waves.analyzed) {
            text += "\n今回の波動分析結果はまだありません。";
        } else if (!fromState.result.waves.adopted) {
            text += "\n分析結果は判定へ採用されていません。";
        } else {
            text += MonitorWaveFormatter::getWaveDetails(fromState.result.waves.upper, MonitorFrame::upperLabel())
                + MonitorWaveFormatter::getWaveDetails(fromState.result.waves.current, MonitorFrame::label());
            if (fromState.result.waves.correctionTimeFrame != PERIOD_CURRENT) {
                string correctionTimeFrame = AlertCorrectionTimeFrame::label(fromState.result.waves.correctionTimeFrame,
                    fromState.result.waves.secondCorrectionTimeFrame);
                text += "\n補正対象：" + correctionTimeFrame
                    + "\n補正後に採用された分析の波動を表示しています。元方向の分析ではありません。";
            } else {
                text += "\n方向補正なしで採用された分析の波動です。";
            }
        }

        text += "\n分析対象" + MonitorFrame::label() + "：" + MonitorTimeFormatter::formatServerTime(fromState.result.waves.targetBarTime)
            + " SRV / " + MonitorTimeFormatter::formatJapanTime(fromState.result.waves.targetBarTime) + " JST"
            + "\n確認時刻：" + MonitorTimeFormatter::formatServerTime(fromState.result.evaluatedAtSrv)
            + " SRV / " + MonitorTimeFormatter::formatJapanTime(fromState.result.evaluatedAtSrv) + " JST";
        if (fromState.result.waves.targetBarTime > 0
                && fromState.result.waves.targetBarTime != fromCurrentBarTime) {
            text += "\n前回の分析結果です。現在の対象" + MonitorFrame::label() + "："
                + MonitorTimeFormatter::formatServerTime(fromCurrentBarTime) + " SRV";
        }

        if (fromActive) {
            text += "\n現在確認中です。表示は保存済みの分析結果で、今回の確認はまだ完了していません。";
        }

        return text;
    }

    /**
     * 1時間足の主波・副波、確定・補完状態とポイント時刻を全文で返す。
     */
    static string getWaveDetails(const ZigZagElliotMonitorWaveInfo &fromWave, const string fromTimeFrame) {
        if (!fromWave.available) {
            return "\n" + fromTimeFrame + "：—（波動未取得）";
        }

        string subLabel = fromWave.subLabel;
        if (subLabel == "") {
            subLabel = "—";
        }

        string confirmation = "未確定";
        if (fromWave.confirmed) {
            confirmation = "確定";
        }

        string addedPoint = "なし";
        if (fromWave.addedPoint) {
            addedPoint = "あり";
        }

        return "\n" + fromTimeFrame + "：" + MonitorWaveFormatter::getWaveText(fromWave)
            + " / 副波：" + subLabel + " / " + confirmation + " / 補完ポイント：" + addedPoint
            + "\n" + fromTimeFrame + "ポイント：" + MonitorTimeFormatter::formatServerTime(fromWave.pointTime)
            + " SRV / " + MonitorTimeFormatter::formatJapanTime(fromWave.pointTime) + " JST";
    }
};

#endif // MSTNG_MONITOR_WAVE_FORMATTER_MQH

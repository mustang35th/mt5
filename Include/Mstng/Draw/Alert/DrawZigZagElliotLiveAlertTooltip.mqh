//+------------------------------------------------------------------+
//|                             DrawZigZagElliotLiveAlertTooltip.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ZIGZAG_ELLIOT_LIVE_ALERT_TOOLTIP_MQH
#define MSTNG_DRAW_ZIGZAG_ELLIOT_LIVE_ALERT_TOOLTIP_MQH

#include <Mstng\Common\AlertCorrectionTimeFrame.mqh>
#include <Mstng\Draw\Alert\DrawZigZagElliotAlertMarkers.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\ExpertAdvisor\Alert\Mtf3In3AlertResult.mqh>

/**
 * 通常アラートの採用分析を、DB表示と同じツールチップへ変換する。
 * 判定時点の値だけを文字列として保持し、DB接続や相場の再分析は行わない。
 */
class DrawZigZagElliotLiveAlertTooltip {
public:
    /**
     * 描画済みの通常M5・M15・H1ラベルへ判定時点の概要を付ける。
     *
     * @param fromObjectName 描画済みオブジェクト名。
     * @param fromSource 元分析。判定日時はここから取得する。
     * @param fromJudgment 全条件に採用した分析。補正時は補正後。
     * @param fromResult 最終エントリー判定結果。
     * @param fromCorrectionTimeFrame 補正対象足。補正なしはPERIOD_CURRENT。
     * @return 設定に成功した場合true。
     */
    static bool apply(const string fromObjectName, ElliotAll *fromSource,
            ElliotAll *fromJudgment, const Mtf3In3AlertResult &fromResult,
            const ENUM_TIMEFRAMES fromCorrectionTimeFrame) {
        if (fromSource == NULL || fromJudgment == NULL
                || !fromJudgment.isAnalysisSucceeded || !fromResult.isAlert
                || (fromSource.marketContext.timeFrame != PERIOD_M5
                    && fromSource.marketContext.timeFrame != PERIOD_M15
                    && fromSource.marketContext.timeFrame != PERIOD_H1)
                || ObjectFind(0, fromObjectName) < 0) {
            return false;
        }

        ZigZagElliotAlertHistoryMarker marker;
        initializeMarker(fromSource, fromResult, marker);
        if (!applyCorrection(fromSource, fromJudgment, fromCorrectionTimeFrame, marker)) {
            return false;
        }

        fillWaves(fromJudgment, marker);
        DrawZigZagElliotAlertMarkers formatter(0, "");

        return ObjectSetString(0, fromObjectName, OBJPROP_TOOLTIP, formatter.formatTooltip(marker));
    }

private:
    /**
     * 発生時刻と判定結果を設定し、未補正の状態から組み立てる。
     */
    static void initializeMarker(ElliotAll *fromSource, const Mtf3In3AlertResult &fromResult,
            ZigZagElliotAlertHistoryMarker &fromMarker) {
        ZeroMemory(fromMarker);
        fromMarker.timeFrame = fromSource.marketContext.timeFrame;
        fromMarker.serverTime = fromSource.tradeTimeInfo.serverTime;
        fromMarker.jstTime = fromSource.tradeTimeInfo.jstTime;
        fromMarker.side = direction(fromResult.isBuy);
        fromMarker.isEntry = (int)fromResult.isEntry;
        fromMarker.entryResult = fromResult.entryResult;
        fromMarker.correctionStatus = "NONE";
        fromMarker.correctionText = "";
    }

    /**
     * 補正対象の組合せと元分析・採用分析を照合して方向の変化を設定する。
     */
    static bool applyCorrection(ElliotAll *fromSource, ElliotAll *fromJudgment,
            const ENUM_TIMEFRAMES fromCorrectionTimeFrame, ZigZagElliotAlertHistoryMarker &fromMarker) {
        if (fromCorrectionTimeFrame == PERIOD_CURRENT) {
            return true;
        }

        if (!AlertCorrectionTimeFrame::isAllowed(fromMarker.timeFrame, fromCorrectionTimeFrame)) {
            return false;
        }

        Elliot *original = fromSource.getElliot(fromCorrectionTimeFrame);
        Elliot *corrected = fromJudgment.getElliot(fromCorrectionTimeFrame);
        if (original == NULL || corrected == NULL || fromJudgment == fromSource) {
            return false;
        }

        fromMarker.correctionStatus = "APPLIED";
        string frameLabel = "H1";
        if (fromCorrectionTimeFrame == PERIOD_H4) {
            frameLabel = "H4";
        } else if (fromCorrectionTimeFrame == PERIOD_D1) {
            frameLabel = "D1";
        } else if (fromCorrectionTimeFrame == PERIOD_M15) {
            frameLabel = "M15";
        }
        fromMarker.correctionText = frameLabel + " " + direction(original.isBuy)
            + "→" + direction(corrected.isBuy);

        return true;
    }

    /**
     * 月足から判定足までを既存の表示順で設定する。
     */
    static void fillWaves(ElliotAll *fromJudgment, ZigZagElliotAlertHistoryMarker &fromMarker) {
        ENUM_TIMEFRAMES frames[] = {
            PERIOD_MN1, PERIOD_W1, PERIOD_D1, PERIOD_H4, PERIOD_H1, PERIOD_M15, PERIOD_M5
        };
        for (int i = 0; i < ArraySize(frames); i++) {
            fromMarker.waves[i].clear();
            if ((fromMarker.timeFrame == PERIOD_H1 && i > 4)
                    || (fromMarker.timeFrame == PERIOD_M15 && i > 5)) {
                continue;
            }

            Elliot *elliot = fromJudgment.getElliot(frames[i]);
            if (elliot != NULL) {
                fillWave(elliot, frames[i], fromMarker.waves[i]);
            }
        }
    }

    /**
     * 一つの時間足の売買・EMA200・確定状態・波動ラベルを転記する。
     */
    static void fillWave(Elliot *fromElliot, const ENUM_TIMEFRAMES fromTimeFrame,
            ZigZagElliotAlertHistoryWaveSummary &fromWave) {
        fromWave.direction = "S";
        if (fromElliot.isBuy) {
            fromWave.direction = "B";
        }

        if (fromTimeFrame != PERIOD_MN1) {
            if (fromElliot.oscillator.ema200.isBuy && !fromElliot.oscillator.ema200.isSell) {
                fromWave.emaDirection = "B";
            } else if (!fromElliot.oscillator.ema200.isBuy && fromElliot.oscillator.ema200.isSell) {
                fromWave.emaDirection = "S";
            }
        }

        Wave *wave = fromElliot.getLatestWave();
        ZigZagPoint *point = fromElliot.getLatestPoint();
        if (wave != NULL) {
            fromWave.state = "未";
            if (wave.isConfirmed) {
                fromWave.state = "確";
            }
        }

        if (point != NULL) {
            fromWave.wave = point.elliotLabel;
            fromWave.originalWave = point.orgElliotLabel;
            if (point.subElliotIndex > 0) {
                fromWave.subWave = point.subElliotLabel;
            }
        }
    }

    /**
     * 売買方向を補正説明用の文字列へ変換する。
     */
    static string direction(const bool fromIsBuy) {
        if (fromIsBuy) {
            return "BUY";
        }

        return "SELL";
    }
};

#endif

//+------------------------------------------------------------------+
//|                                    ElliotPanelWarningBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PANEL_WARNING_BUILDER_MQH
#define MSTNG_ELLIOT_PANEL_WARNING_BUILDER_MQH

#include <Mstng\Analysis\ElliotWaveStatistics.mqh>
#include <Mstng\Common\H1SubwaveWarning.mqh>
#include <Mstng\Draw\Panel\ElliotPanelData.mqh>
#include <Mstng\Draw\Panel\ElliotPanelH4RangeReference.mqh>

/**
 * 波動パネルの表示対象に応じて、H1・H4の副次波注意とH4値幅注意を組み立てる。
 */
class ElliotPanelWarningBuilder {
public:
    /**
     * 元・補正後を選択した後の表示用コピーへ注意を付ける。保存内容や次回表示には残さない。
     */
    void applyWaveWarnings(ElliotPanelData &fromData, const bool fromSavedObservation) {
        int timeFrame = fromData.sourceTimeFrame;
        if (fromSavedObservation) {
            timeFrame = PERIOD_M5;
        }

        if (MQLInfoString(MQL_PROGRAM_NAME) != "ZigZagElliot") {
            return;
        }

        int target = PERIOD_H1;
        string frame = "H1";
        if (timeFrame == PERIOD_H1) {
            target = PERIOD_H4;
            frame = "H4";
        } else if (!H1SubwaveWarning::isTarget(timeFrame)) {
            return;
        }

        for (int i = 0; i < fromData.rowCount && i < 8; i++) {
            if (fromData.frames[i].timeFrame != target || !fromData.frames[i].row.hasData) {
                continue;
            }

            if (target == PERIOD_H4) {
                this.h4WarningStatistics.selectSymbol(fromData.symbolName, PERIOD_H4);
                string warning = ElliotPanelH4RangeReference::warningText(fromData.frames[i].row, this.h4WarningStatistics);
                if (StringLen(warning) > 0) {
                    fromData.frames[i].row.parentRangeWarningText = warning;
                    this.prependWarning(fromData, "H4値幅注意（P50以上）");
                }
            }

            string mainWave = fromData.frames[i].row.mainWave;
            string subWave = fromData.frames[i].row.subWave;
            int index = H1SubwaveWarning::warningIndex(fromData.frames[i].row.subWaveIndex, subWave);
            if (index == 0 || StringLen(mainWave) == 0) {
                return;
            }

            this.prependWarning(fromData, frame + "副次波注意：" + mainWave + "." + subWave);
            fromData.frames[i].row.subWaveWarningText = "【" + frame + "副次波注意】\n親波動：" + mainWave
                + "\n副次波：" + subWave + "（第" + IntegerToString(index) + "波）"
                + "\n注意基準：" + H1SubwaveWarning::thresholdText()
                + "\n波動の進行に注意\n副次波によるENTRY制限なし";

            return;
        }
    }

private:
    /** H1で表示するH4値幅注意の銘柄別統計。統計欄の表示足とは独立して保持する。 */
    ElliotWaveStatistics h4WarningStatistics;

    /**
     * 既存の状態と他の注意を保持し、表示用データの先頭に追加する。
     */
    void prependWarning(ElliotPanelData &fromData, const string fromText) {
        if (StringLen(fromData.status) == 0) {
            fromData.status = fromText;

            return;
        }

        fromData.status = fromText + " / " + fromData.status;
    }
};

#endif // MSTNG_ELLIOT_PANEL_WARNING_BUILDER_MQH

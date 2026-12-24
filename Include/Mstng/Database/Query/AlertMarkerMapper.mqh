//+------------------------------------------------------------------+
//|                                            AlertMarkerMapper.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ALERT_MARKER_MAPPER_MQH
#define MSTNG_ALERT_MARKER_MAPPER_MQH

#include <Mstng\Database\Core\SqliteColumnReader.mqh>
#include <Mstng\Database\Query\AlertCorrectionValidator.mqh>
#include <Mstng\Indicator\ZigZagElliotAlertHistory\ZigZagElliotAlertHistoryData.mqh>

/**
 * 一覧検索の結合行を表示用マーカーに変換する。重複した時間足の波動は採用しない。
 */
class AlertMarkerMapper {
public:
    /**
     * 一覧のラベル用保存値を検証する。採用文字が欠損した補正を元分析で代用しない。
     */
    static void readMarker(const int fromRequest, const long fromAlertId, ZigZagElliotAlertHistoryMarker &fromMarker,
            const ENUM_TIMEFRAMES fromTimeFrame) {
        ZeroMemory(fromMarker);
        for (int i = 0; i < ArraySize(fromMarker.waves); i++) {
            fromMarker.waves[i].clear();
        }

        fromMarker.alertId = fromAlertId;
        fromMarker.timeFrame = fromTimeFrame;
        fromMarker.correctionStatus = "UNRECORDED";

        if (!SqliteColumnReader::readTimeValue(fromRequest, 2, fromMarker.barTime)
                || !SqliteColumnReader::readTimeValue(fromRequest, 3, fromMarker.serverTime)
                || !SqliteColumnReader::readTimeValue(fromRequest, 4, fromMarker.jstTime)
                || !SqliteColumnReader::readTextValue(fromRequest, 5, fromMarker.side)
                || !SqliteColumnReader::readFlag(fromRequest, 6, fromMarker.isEntry)
                || !SqliteColumnReader::readTextValue(fromRequest, 7, fromMarker.entryResult)
                || !SqliteColumnReader::readTextValue(fromRequest, 8, fromMarker.text)
                || !SqliteColumnReader::readDoubleValue(fromRequest, 9, fromMarker.price)
                || fromMarker.barTime <= 0 || fromMarker.serverTime <= 0
                || fromMarker.price <= 0 || fromMarker.price == EMPTY_VALUE
                || (fromMarker.side != "BUY" && fromMarker.side != "SELL")) {
            return;
        }

        if (DatabaseColumnType(fromRequest, 10) == DATABASE_FIELD_TYPE_NULL) {
            if (fromTimeFrame == PERIOD_H1) {
                fromMarker.correctionStatus = "NONE";
                fromMarker.correctionText = "補正なし・元分析採用";
                fromMarker.available = fromMarker.text != "";

                return;
            }

            fromMarker.correctionText = "補正情報未記録・元分析";
            if (fromMarker.text != "") {
                fromMarker.text += " [元分析]";
                fromMarker.available = true;
            }
            return;
        }

        string status = "";
        string selectedAnalysis = "";
        string selectedText = "";
        string originalDirection = "";
        string correctedDirection = "";
        int correctionTimeFrame = 0;
        if (!SqliteColumnReader::readTextValue(fromRequest, 10, status)
                || !SqliteColumnReader::readTextValue(fromRequest, 11, selectedText)
                || !SqliteColumnReader::readIntValue(fromRequest, 12, correctionTimeFrame)
                || !SqliteColumnReader::readTextValue(fromRequest, 13, originalDirection)
                || !SqliteColumnReader::readTextValue(fromRequest, 14, correctedDirection)
                || !SqliteColumnReader::readTextValue(fromRequest, 15, selectedAnalysis) || selectedText == "") {
            return;
        }

        if (status == "NONE" && selectedAnalysis == "ORIGINAL" && correctionTimeFrame == 0
                && originalDirection == "" && correctedDirection == "") {
            fromMarker.correctionText = "補正なし・元分析採用";
        } else if (status == "APPLIED" && selectedAnalysis == "CORRECTED"
                && AlertCorrectionValidator::isCorrectionTimeFrameValid(fromTimeFrame, correctionTimeFrame)
                && (originalDirection == "BUY" || originalDirection == "SELL")
                && originalDirection != correctedDirection && correctedDirection == fromMarker.side) {
            string frame = "H1";
            if (correctionTimeFrame == PERIOD_H4) {
                frame = "H4";
            } else if (correctionTimeFrame == PERIOD_D1) {
                frame = "D1";
            } else if (correctionTimeFrame == PERIOD_M15) {
                frame = "M15";
            }
            fromMarker.correctionText = frame + " " + originalDirection + "→" + correctedDirection;
        } else {
            return;
        }

        fromMarker.correctionStatus = status;
        fromMarker.text = selectedText;
        fromMarker.available = true;
    }

    /**
     * 選択した元または補正テーブルの一行だけから概要を読む。
     */
    static void readMarkerWave(const int fromRequest, ZigZagElliotAlertHistoryMarker &fromMarker) {
        if (!fromMarker.available) {
            return;
        }

        int timeFrame = 0;
        if (!SqliteColumnReader::readIntValue(fromRequest, 16, timeFrame)) {
            return;
        }

        int frames[] = {PERIOD_MN1, PERIOD_W1, PERIOD_D1, PERIOD_H4, PERIOD_H1, PERIOD_M15, PERIOD_M5, PERIOD_M1};
        int index = -1;
        for (int i = 0; i < ArraySize(frames); i++) {
            if (frames[i] == timeFrame) {
                index = i;
                break;
            }
        }

        if (index < 0) {
            return;
        }

        if (fromMarker.waves[index].recorded) {
            fromMarker.waves[index].clear();
            fromMarker.waves[index].recorded = true;

            return;
        }

        fromMarker.waves[index].recorded = true;
        int flag = 0;
        if (SqliteColumnReader::readFlag(fromRequest, 17, flag)) {
            fromMarker.waves[index].direction = "S";
            if (flag == 1) {
                fromMarker.waves[index].direction = "B";
            }
        }
        int emaBuy = 0;
        int emaSell = 0;
        if (timeFrame != PERIOD_MN1 && SqliteColumnReader::readFlag(fromRequest, 18, emaBuy)
                && SqliteColumnReader::readFlag(fromRequest, 19, emaSell)) {
            if (emaBuy == 1 && emaSell == 0) {
                fromMarker.waves[index].emaDirection = "B";
            } else if (emaBuy == 0 && emaSell == 1) {
                fromMarker.waves[index].emaDirection = "S";
            }
        }
        SqliteColumnReader::readTextValue(fromRequest, 20, fromMarker.waves[index].wave);
        SqliteColumnReader::readTextValue(fromRequest, 24, fromMarker.waves[index].originalWave);
        int subIndex = 0;
        if (SqliteColumnReader::readIntValue(fromRequest, 21, subIndex) && subIndex > 0) {
            SqliteColumnReader::readTextValue(fromRequest, 22, fromMarker.waves[index].subWave);
        }
        if (SqliteColumnReader::readFlag(fromRequest, 23, flag)) {
            fromMarker.waves[index].state = "未";
            if (flag == 1) {
                fromMarker.waves[index].state = "確";
            }
        }
    }
};

#endif // MSTNG_ALERT_MARKER_MAPPER_MQH

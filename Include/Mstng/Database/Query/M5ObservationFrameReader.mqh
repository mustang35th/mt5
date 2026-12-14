//+------------------------------------------------------------------+
//|                                     M5ObservationFrameReader.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_FRAME_READER_MQH
#define MSTNG_M5_OBSERVATION_FRAME_READER_MQH

#include <Mstng\Database\Query\M5ObservationColumn.mqh>
#include <Mstng\Database\Query\M5ObservationColumnReader.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>

/**
 * 保存M5観測の時間足行を検証し、該当する枠へ波動情報を復元する。
 * マーカーのみの読込では詳細列と親波列を参照しない。
 */
class M5ObservationFrameReader {
public:
    /**
     * 保存された時間足と順序を検証し、欠損と重複を区別する。
     */
    static bool readFrame(const int fromRequest, M5ObservationHistoryRecord &fromRecord, string &fromError,
            const bool fromMarkersOnly) {
        long frameId = 0;
        long timeFrame = 0;
        long order = 0;
        long anchorFlag = 0;
        if (!M5ObservationColumnReader::readLongValue(fromRequest, M5_OBS_COL_FRAME_ID, frameId) || frameId <= 0
                || !M5ObservationColumnReader::readLongValue(fromRequest, M5_OBS_COL_TIME_FRAME, timeFrame)
                || !M5ObservationColumnReader::readLongValue(fromRequest, M5_OBS_COL_FRAME_ORDER, order) || order < 0 || order > 6
                || fromRecord.frames[(int)order].timeFrame != timeFrame
                || fromRecord.frames[(int)order].hasData
                || !M5ObservationColumnReader::readLongValue(fromRequest, M5_OBS_COL_ANCHOR_FLAG, anchorFlag)
                || (order == 6 && anchorFlag != 1) || (order != 6 && anchorFlag != 0)) {
            fromError = "M5観測の時間足行が重複または不正です。";

            return false;
        }

        return restoreFrame(fromRequest, fromRecord.frames[(int)order], fromError, fromMarkersOnly);
    }

private:
    /**
     * 親観測で初期化した時間足へ直接復元し、取得対象の検証後に取得済みとする。
     */
    static bool restoreFrame(const int fromRequest, M5ObservationHistoryFrame &frame, string &fromError,
            const bool fromMarkersOnly) {
        long subIndex = 0;
        if (!M5ObservationColumnReader::readTextValue(fromRequest, M5_OBS_COL_MAIN_WAVE, frame.mainWave) || frame.mainWave == ""
                || !M5ObservationColumnReader::readLongValue(fromRequest, M5_OBS_COL_SUB_INDEX, subIndex) || subIndex < 0
                || !M5ObservationColumnReader::readTextValue(fromRequest, M5_OBS_COL_SUB_WAVE, frame.subWave)
                || !M5ObservationColumnReader::readFlag(fromRequest, M5_OBS_COL_UP_TREND, frame.isUptrend)
                || !M5ObservationColumnReader::readFlag(fromRequest, M5_OBS_COL_BUY, frame.isBuy)
                || !M5ObservationColumnReader::readFlag(fromRequest, M5_OBS_COL_CONFIRMED, frame.isConfirmed)
                || !M5ObservationColumnReader::readTimeValue(fromRequest, M5_OBS_COL_POINT_TIME, frame.pointTime) || frame.pointTime <= 0) {
            fromError = "M5観測の波動ラベル・方向・確定状態が不正です。";

            return false;
        }

        if (subIndex == 0) {
            frame.subWave = "";
        } else if (frame.subWave == "") {
            fromError = "M5観測の副次波ラベルが不足しています。";

            return false;
        }
        if (DatabaseColumnType(fromRequest, M5_OBS_COL_ORIGINAL_WAVE) != DATABASE_FIELD_TYPE_NULL
                && !M5ObservationColumnReader::readTextValue(fromRequest, M5_OBS_COL_ORIGINAL_WAVE, frame.originalWave)) {
            fromError = "M5観測の元主波ラベルが不正です。";

            return false;
        }

        if (DatabaseColumnType(fromRequest, M5_OBS_COL_ADDED) != DATABASE_FIELD_TYPE_NULL
                && !M5ObservationColumnReader::readFlag(fromRequest, M5_OBS_COL_ADDED, frame.isAdded)) {
            fromError = "M5観測の補完ポイント状態が不正です。";

            return false;
        }

        if (DatabaseColumnType(fromRequest, M5_OBS_COL_POINT_RATE) != DATABASE_FIELD_TYPE_NULL) {
            if (!M5ObservationColumnReader::readDoubleValue(fromRequest, M5_OBS_COL_POINT_RATE, frame.pointRate) || frame.pointRate <= 0.0) {
                fromError = "M5観測のポイント価格が不正です。";

                return false;
            }

            frame.hasPointRate = true;
        }

        if (!fromMarkersOnly && !readFrameDetails(fromRequest, frame, fromError)) {
            return false;
        }

        if (!fromMarkersOnly && !readParentWave(fromRequest, frame)) {
            fromError = "M5観測の親波区間・比率が不正です。";

            return false;
        }

        frame.hasData = true;

        return true;
    }

    /**
     * 表形式の詳細表示に使う任意列を取得し、旧DBの欠損を未記録のまま保持する。
     */
    static bool readFrameDetails(const int fromRequest, M5ObservationHistoryFrame &fromFrame,
            string &fromError) {
        if (!M5ObservationColumnReader::readOptionalFlag(fromRequest, M5_OBS_COL_EMA200_BUY, fromFrame.isEma200Buy)
                || !M5ObservationColumnReader::readOptionalFlag(fromRequest, M5_OBS_COL_EMA200_SELL, fromFrame.isEma200Sell)) {
            fromError = "M5観測のEMA200方向が不正です。";

            return false;
        }

        if (!M5ObservationColumnReader::readOptionalFlag(fromRequest, M5_OBS_COL_MOVEMENT_VALID, fromFrame.isPriceMovementValid)
                || !M5ObservationColumnReader::readOptionalInteger(fromRequest, M5_OBS_COL_MOVEMENT_LEVEL, 3, fromFrame.priceMovementLevel)
                || !M5ObservationColumnReader::readOptionalDouble(fromRequest, M5_OBS_COL_ACTIVITY_RATIO, fromFrame.priceMovementActivityRatio,
                    fromFrame.hasPriceMovementActivityRatio)
                || (fromFrame.hasPriceMovementActivityRatio && fromFrame.priceMovementActivityRatio < 0.0)) {
            fromError = "M5観測の値動き判定が不正です。";

            return false;
        }

        if (!M5ObservationColumnReader::readOptionalInteger(fromRequest, M5_OBS_COL_ORIGINAL_INDEX, INT_MAX, fromFrame.originalWaveIndex)
                || !M5ObservationColumnReader::readOptionalInteger(fromRequest, M5_OBS_COL_PREVIOUS_MOTIVE_SUB_INDEX, 3, fromFrame.previousMotiveSubElliotIndex)
                || fromFrame.previousMotiveSubElliotIndex == 2
                || !M5ObservationColumnReader::readOptionalDouble(fromRequest, M5_OBS_COL_PIPS_DIFF, fromFrame.pointPipsDiff, fromFrame.hasPointPipsDiff)
                || !M5ObservationColumnReader::readOptionalDouble(fromRequest, M5_OBS_COL_FIBONACCI, fromFrame.pointFibonacciPercent,
                    fromFrame.hasPointFibonacciPercent)
                || !M5ObservationColumnReader::readOptionalDouble(fromRequest, M5_OBS_COL_FIBONACCI_EXPANSION, fromFrame.pointFibonacciExpansionPercent,
                    fromFrame.hasPointFibonacciExpansionPercent)
                || !M5ObservationColumnReader::readOptionalTime(fromRequest, M5_OBS_COL_POINT_JST_TIME, fromFrame.pointJstTime)) {
            fromError = "M5観測の元波動・値幅・フィボナッチ・日本時刻が不正です。";

            return false;
        }

        if (!M5ObservationColumnReader::readOptionalSignedInteger(fromRequest, M5_OBS_COL_GMMA_TREND, fromFrame.gmmaTrendCount,
                fromFrame.hasGmmaTrendCount)
                || !M5ObservationColumnReader::readOptionalSignedInteger(fromRequest, M5_OBS_COL_GMMA_CROSS, fromFrame.gmmaCrossCount,
                    fromFrame.hasGmmaCrossCount)) {
            fromError = "M5観測のGMMA継続数が不正です。";

            return false;
        }

        return true;
    }

    /**
     * 任意の親波12列を保存値のまま読む。旧DB・旧行のNULLを現在値で補完しない。
     */
    static bool readParentWave(const int fromRequest, M5ObservationHistoryFrame &fromFrame) {
        fromFrame.clearParentWave();
        if (DatabaseColumnType(fromRequest, M5_OBS_COL_PARENT_STATUS) == DATABASE_FIELD_TYPE_NULL) {
            return true;
        }

        if (!M5ObservationColumnReader::readTextValue(fromRequest, M5_OBS_COL_PARENT_STATUS, fromFrame.parentInfoStatus)) {
            return false;
        }

        if (fromFrame.parentInfoStatus == "NOT_APPLICABLE" || fromFrame.parentInfoStatus == "UNAVAILABLE") {
            return true;
        }

        long waveIndex = 0;
        long direction = -1;
        string ratioStatus = "";
        if (fromFrame.parentInfoStatus != "AVAILABLE"
                || !M5ObservationColumnReader::readLongValue(fromRequest, M5_OBS_COL_PARENT_INDEX, waveIndex) || waveIndex < 1 || waveIndex > INT_MAX
                || !M5ObservationColumnReader::readTextValue(fromRequest, M5_OBS_COL_PARENT_LABEL, fromFrame.parentWaveLabel) || fromFrame.parentWaveLabel == ""
                || !M5ObservationColumnReader::readLongValue(fromRequest, M5_OBS_COL_PARENT_UP_TREND, direction) || direction < -1 || direction > 1
                || !M5ObservationColumnReader::readDoubleValue(fromRequest, M5_OBS_COL_PARENT_PIPS, fromFrame.parentPipsDiff) || fromFrame.parentPipsDiff < 0.0
                || !M5ObservationColumnReader::readTextValue(fromRequest, M5_OBS_COL_PARENT_RATIO_STATUS, ratioStatus)
                || !M5ObservationColumnReader::readTimeValue(fromRequest, M5_OBS_COL_PARENT_START_TIME, fromFrame.parentStartTime) || fromFrame.parentStartTime <= 0
                || !M5ObservationColumnReader::readTimeValue(fromRequest, M5_OBS_COL_PARENT_END_TIME, fromFrame.parentEndTime)
                || fromFrame.parentEndTime <= fromFrame.parentStartTime
                || !M5ObservationColumnReader::readDoubleValue(fromRequest, M5_OBS_COL_PARENT_START_RATE, fromFrame.parentStartRate) || fromFrame.parentStartRate <= 0.0
                || !M5ObservationColumnReader::readDoubleValue(fromRequest, M5_OBS_COL_PARENT_END_RATE, fromFrame.parentEndRate) || fromFrame.parentEndRate <= 0.0) {
            return false;
        }

        fromFrame.parentWaveIndex = (int)waveIndex;
        fromFrame.parentIsUptrend = (int)direction;
        if (waveIndex == 1) {
            if (ratioStatus != "NOT_APPLICABLE") {
                return false;
            }
        } else {
            string ratioType = "";
            string expectedType = "FE";
            if (waveIndex % 2 == 0) {
                expectedType = "F";
            }

            if (!M5ObservationColumnReader::readTextValue(fromRequest, M5_OBS_COL_PARENT_RATIO_TYPE, ratioType) || ratioType != expectedType
                    || (ratioStatus != "AVAILABLE" && ratioStatus != "UNAVAILABLE")) {
                return false;
            }

            if (ratioStatus == "AVAILABLE") {
                if (!M5ObservationColumnReader::readDoubleValue(fromRequest, M5_OBS_COL_PARENT_RATIO, fromFrame.parentRatio) || fromFrame.parentRatio < 0.0) {
                    return false;
                }

                fromFrame.hasParentRatio = true;
            }
        }

        fromFrame.hasParentWave = true;

        return true;
    }
};

#endif // MSTNG_M5_OBSERVATION_FRAME_READER_MQH

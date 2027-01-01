//+------------------------------------------------------------------+
//|                                ZigZagElliotH1StudyReportAxis.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_H1STUDY_REPORT_AXIS_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_H1STUDY_REPORT_AXIS_MQH

/** H1研究の集計方向数。 */
const int studySideScopeCount = 3;

/** H1研究の評価期間の種類数。 */
const int studyHorizonCount = 4;

/**
 * 配列位置に対応する集計方向を取得する。
 *
 * @param fromIndex 方向配列位置。
 * @return ALL、BUY、SELLのいずれか。範囲外の場合は空文字。
 */
string getStudySideScope(const int fromIndex) {
    if (fromIndex == 0) {
        return "ALL";
    }

    if (fromIndex == 1) {
        return "BUY";
    }

    if (fromIndex == 2) {
        return "SELL";
    }

    return "";
}

/**
 * 配列位置に対応する評価H1本数を取得する。
 *
 * @param fromIndex 評価期間配列位置。
 * @return 6、12、24または48。範囲外の場合は0。
 */
int getStudyHorizonH1Bars(const int fromIndex) {
    if (fromIndex == 0) {
        return 6;
    }

    if (fromIndex == 1) {
        return 12;
    }

    if (fromIndex == 2) {
        return 24;
    }

    if (fromIndex == 3) {
        return 48;
    }

    return 0;
}

/**
 * H1本数に対応する配列位置を返す。対象外は-1。
 */
int getStudyHorizonIndex(const int fromHorizonH1Bars) {
    for (int i = 0; i < studyHorizonCount; i++) {
        if (getStudyHorizonH1Bars(i) == fromHorizonH1Bars) {
            return i;
        }
    }

    return -1;
}

/**
 * 保存済みRun、CSV、SQLの評価期間一覧を同じ順序で組み立てる。
 */
string getStudyHorizonsText(const string fromSeparator = ",") {
    string result = "";
    for (int i = 0; i < studyHorizonCount; i++) {
        if (i > 0) {
            result += fromSeparator;
        }

        result += IntegerToString(getStudyHorizonH1Bars(i));
    }

    return result;
}

/** 保存済みRunの照合とCSV出力に使う評価期間一覧。 */
const string studyHorizonsText = getStudyHorizonsText();

#endif // MSTNG_ZIG_ZAG_ELLIOT_H1STUDY_REPORT_AXIS_MQH

//+------------------------------------------------------------------+
//|                               M5ObservationComparisonBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_COMPARISON_BUILDER_MQH
#define MSTNG_M5_OBSERVATION_COMPARISON_BUILDER_MQH

#include <Mstng\Common\ElliotCorrectionState.mqh>
#include <Mstng\Database\Query\M5ObservationIdentity.mqh>
#include <Mstng\Database\ZigZagElliotCorrectionDatabase.mqh>
#include <Mstng\Draw\Panel\ElliotPanelData.mqh>
#include <Mstng\Draw\Panel\Table\ElliotTableFormatter.mqh>
#include <Mstng\Util\TimeUtil.mqh>

/**
 * 選択した保存M5観測の補正前後と表示理由を組み立てる。
 * DBの開閉・照合・再試行の管理は呼び出し元で行う。
 */
class M5ObservationComparisonBuilder {
public:
    /**
     * 前回の補正前後を破棄し、照合可能な観測の場合だけtrueを返す。
     */
    static bool prepare(const M5ObservationSummary &fromRecord, const string fromSymbol,
            ElliotPanelComparisonData &fromComparison) {
        fromComparison.clear();
        fromComparison.symbolName = fromSymbol;
        fromComparison.timeFrame = PERIOD_M5;
        fromComparison.barTime = fromRecord.barTime;

        if (fromRecord.id <= 0) {
            fromComparison.reason = "補正記録なし：元観測が未収録です。";
            return false;
        }

        if (!M5ObservationIdentity::hasCorrectionKey(fromRecord)) {
            fromComparison.reason = "補正記録なし：元観測の保存ハッシュまたはRun UIDがなく照合できません。";
            return false;
        }

        fromComparison.reason = "補正記録なし";

        return true;
    }

    /**
     * 補正DBのファイル未検出と接続失敗を区別する。
     */
    static string databaseError(const string fromMode, const bool fromMissing) {
        if (fromMissing) {
            return fromMode + "補正DBが見つかりません。ファイル名とCommon設定を確認してください。";
        }

        return fromMode + "補正DBを開けません。ファイル名とCommon設定を確認してください。";
    }

    /**
     * 元観測のRun UID・保存内容の照合待ちを示す。
     */
    static string waitingVerification() {
        return "補正情報の照合待ち：元観測のRun・保存内容を確認できません。";
    }

    /**
     * 読込結果を準備済みの比較データに反映する。補正適用時だけ比較を有効にする。
     */
    static void applyReadResult(const int fromResult, const ZigZagElliotCorrectionRecord &fromRecord,
            ElliotPanelComparisonData &fromComparison) {
        if (fromResult < 0) {
            fromComparison.reason = "補正DBの読込失敗：観測との関連情報または前後の保存値を復元できません。";
            return;
        }

        if (fromResult == 0) {
            fromComparison.reason = "補正記録なし：選択したRun・観測ID・保存内容に一致する記録がありません。";
            return;
        }

        fromComparison.reason = fromRecord.reason;
        string label = "補正あり ";
        if (fromRecord.secondCorrectionTimeFrame != PERIOD_CURRENT) {
            fromComparison.secondCorrectionTimeFrame = fromRecord.secondCorrectionTimeFrame;
            label = "2足検証 " + TimeUtil::convertTimeFrameToString((ENUM_TIMEFRAMES)fromRecord.correctionTimeFrame)
                + "・" + TimeUtil::convertTimeFrameToString((ENUM_TIMEFRAMES)fromRecord.secondCorrectionTimeFrame);
            if (fromRecord.state != ElliotCorrectionState::APPLIED) {
                fromComparison.reason = label + " 失敗 / " + fromRecord.reason;

                return;
            }
        } else if (fromRecord.state == ElliotCorrectionState::APPLIED) {
            label += TimeUtil::convertTimeFrameToString((ENUM_TIMEFRAMES)fromRecord.correctionTimeFrame);
        }

        if (fromRecord.state == ElliotCorrectionState::APPLIED) {
            fromComparison.available = true;
            fromComparison.original = fromRecord.original;
            fromComparison.corrected = fromRecord.corrected;
            fromComparison.correctionTimeFrame = fromRecord.correctionTimeFrame;

            fromComparison.reason = normalM5Condition(fromRecord) + " / " + label + " "
                + ElliotTableFormatter::directionChangeText(fromRecord.originalDirection == 1,
                    fromRecord.correctedDirection == 1) + " / 観測専用：ENTRY未判定";
        } else if (fromRecord.state == ElliotCorrectionState::INPUT_INVALID) {
            fromComparison.reason = "補正判定不能：必要な時間足の分析方向が未取得です。";
        }
    }

private:
    /**
     * 補正に成功した観測の元波動だけで、通常版M5の補正方向・EMA200条件を照合する。
     * 表示行数や補正後の選択には依存せず、未記録の値は現在値で補完しない。
     */
    static string normalM5Condition(const ZigZagElliotCorrectionRecord &fromRecord) {
        string prefix = "通常版M5補正：";
        int h4 = fromRecord.original.findFrameIndex(PERIOD_H4);
        int h1 = fromRecord.original.findFrameIndex(PERIOD_H1);
        if (h4 < 0 || h1 < 0 || !hasConsistentDirections(fromRecord)) {
            return prefix + "判定不能（元方向の不足・不整合）";
        }

        int direction = fromRecord.correctedDirection;
        int h4Match = matchEma200(fromRecord.original.frames[h4].row, direction);
        int h1Match = matchEma200(fromRecord.original.frames[h1].row, direction);
        string result = "一致";
        if (h4Match < 0 || h1Match < 0) {
            result = "判定不能";
        } else if (h4Match == 0 || h1Match == 0) {
            result = "不一致";
        }

        return prefix + result + "（EMA200 H4 "
            + ElliotTableFormatter::cellText(fromRecord.original.frames[h4].row, 2, fromRecord.original.digits)
            + "・H1 " + ElliotTableFormatter::cellText(fromRecord.original.frames[h1].row, 2, fromRecord.original.digits) + "）";
    }

    /**
     * M5の元方向と補正先が同じで、逆方向の上位足が保存された1足・2足と一致するか確認する。
     */
    static bool hasConsistentDirections(const ZigZagElliotCorrectionRecord &fromRecord) {
        int direction = fromRecord.correctedDirection;
        int m5 = fromRecord.original.findFrameIndex(PERIOD_M5);
        if (m5 < 0 || !fromRecord.original.frames[m5].row.hasData
                || (direction != 0 && direction != 1) || fromRecord.original.frames[m5].row.isBuy != direction
                || fromRecord.originalDirection != 1 - direction) {
            return false;
        }

        int frames[] = {PERIOD_D1, PERIOD_H4, PERIOD_H1, PERIOD_M15};
        int first = PERIOD_CURRENT;
        int second = PERIOD_CURRENT;
        for (int i = 0; i < 4; i++) {
            int index = fromRecord.original.findFrameIndex(frames[i]);
            if (index < 0 || !fromRecord.original.frames[index].row.hasData) {
                return false;
            }

            int original = fromRecord.original.frames[index].row.isBuy;
            if (original == direction) {
                continue;
            }

            if (original != 1 - direction || second != PERIOD_CURRENT) {
                return false;
            }

            if (first == PERIOD_CURRENT) {
                first = frames[i];
            } else {
                second = frames[i];
            }
        }

        return first != PERIOD_CURRENT && first == fromRecord.correctionTimeFrame
            && second == fromRecord.secondCorrectionTimeFrame;
    }

    /**
     * 保存されたEMA200の方向が一致なら1、逆方向・NONEなら0、未記録・不正なら-1を返す。
     */
    static int matchEma200(const ElliotTableRowData &fromRow, const int fromDirection) {
        if (fromRow.isEma200Buy < 0 || fromRow.isEma200Sell < 0
                || fromRow.isEma200Buy > 1 || fromRow.isEma200Sell > 1
                || (fromRow.isEma200Buy == 1 && fromRow.isEma200Sell == 1)) {
            return -1;
        }

        if (fromRow.isEma200Buy == fromDirection && fromRow.isEma200Sell == 1 - fromDirection) {
            return 1;
        }

        return 0;
    }
};

#endif // MSTNG_M5_OBSERVATION_COMPARISON_BUILDER_MQH

//+------------------------------------------------------------------+
//|                                          M5CorrectionOutcome.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_CORRECTION_OUTCOME_MQH
#define MSTNG_M5_CORRECTION_OUTCOME_MQH

#include <Mstng\Common\ElliotCorrectionReason.mqh>
#include <Mstng\Common\ElliotCorrectionState.mqh>
#include <Mstng\Database\ZigZagElliotCorrectionDatabase.mqh>

/**
 * M5補正の保存状態と理由を設定する。通常判定の棄却コードと観測専用の文言を区別する。
 */
class M5CorrectionOutcome {
public:
    /**
     * 分析結果と前後パネルの有無から保存状態を確定し、取得元の診断を引き継ぐ。
     * 観測中の足切替は呼出元で最後に確認し、この結果より優先する。
     */
    static void apply(ZigZagElliotCorrectionRecord &fromRecord, const string fromState,
            const bool fromHasPair, const bool fromObservation, const string fromReason,
            const string fromRejectReason) {
        fromRecord.state = fromState;
        if (fromState == ElliotCorrectionState::APPLIED && !fromHasPair) {
            fromRecord.state = ElliotCorrectionState::SNAPSHOT_UNAVAILABLE;
        }

        fromRecord.reason = resolveReason(fromRecord.state, fromObservation, fromReason);
        if (!fromObservation && fromState == ElliotCorrectionState::NOT_APPLICABLE) {
            if (fromRejectReason == ElliotCorrectionReason::CORRECTION_LIMIT_EXCEEDED) {
                fromRecord.reason = "逆方向の上位足が3足以上のため補正できません。";
            } else {
                string frame = ElliotCorrectionReason::emaLabel(fromRejectReason);
                if (frame != "") {
                    fromRecord.reason = "元の" + frame + " EMA200が売買方向と不一致または取得不可です。";
                }
            }
        }

        if (fromRejectReason != "") {
            fromRecord.reason += " / " + fromRejectReason;
        }
    }

private:
    /**
     * 確定した保存状態に合わせて通常判定・観測の理由文を返す。
     * 観測の分析失敗は取得元に具体的な理由がある場合、その文言を優先する。
     */
    static string resolveReason(const string fromState, const bool fromObservation, const string fromReason) {
        if (fromState == ElliotCorrectionState::ANALYSIS_FAILED) {
            if (!fromObservation) {
                return "補正後の波動分析に失敗しました。";
            }

            if (fromReason == "") {
                return "補正波動の再分析に失敗しました。";
            }

            return fromReason;
        }

        if (fromState == ElliotCorrectionState::NOT_APPLICABLE) {
            if (fromObservation) {
                return "補正対象外：逆方向の上位足が複数あります。";
            }

            return "逆方向の上位足が複数あるため、片足補正の対象外です。";
        }

        if (fromState == ElliotCorrectionState::INPUT_INVALID && !fromObservation) {
            return "補正判定に必要な元分析の方向・時間足情報が不正または不足しています。";
        }

        if (fromState == ElliotCorrectionState::NONE && fromObservation) {
            return "補正なし：対象上位足はM5と同方向です。";
        }

        if (fromState == ElliotCorrectionState::SNAPSHOT_UNAVAILABLE && fromObservation) {
            return "補正前後の表示情報を固定できませんでした。";
        }

        return fromReason;
    }
};

#endif // MSTNG_M5_CORRECTION_OUTCOME_MQH

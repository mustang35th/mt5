//+------------------------------------------------------------------+
//|                                          M5CorrectionOutcome.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_CORRECTION_OUTCOME_MQH
#define MSTNG_M5_CORRECTION_OUTCOME_MQH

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

        fromRecord.reason = fromReason;
        if (fromRecord.state == ElliotCorrectionState::ANALYSIS_FAILED) {
            if (fromObservation) {
                if (fromReason == "") {
                    fromRecord.reason = "補正波動の再分析に失敗しました。";
                }
            } else {
                fromRecord.reason = "補正後の波動分析に失敗しました。";
            }
        } else if (fromRecord.state == ElliotCorrectionState::NOT_APPLICABLE) {
            if (fromObservation) {
                fromRecord.reason = "補正対象外：逆方向の上位足が複数あります。";
            } else {
                fromRecord.reason = "逆方向の上位足が複数あるため、片足補正の対象外です。";
            }
        } else if (fromRecord.state == ElliotCorrectionState::INPUT_INVALID && !fromObservation) {
            fromRecord.reason = "補正判定に必要な元分析の方向・時間足情報が不正または不足しています。";
        } else if (fromRecord.state == ElliotCorrectionState::NONE && fromObservation) {
            fromRecord.reason = "補正なし：対象上位足はM5と同方向です。";
        } else if (fromRecord.state == ElliotCorrectionState::SNAPSHOT_UNAVAILABLE && fromObservation) {
            fromRecord.reason = "補正前後の表示情報を固定できませんでした。";
        }

        if (fromRejectReason != "") {
            fromRecord.reason += " / " + fromRejectReason;
        }
    }
};

#endif // MSTNG_M5_CORRECTION_OUTCOME_MQH

//+------------------------------------------------------------------+
//|                                    M5ObservationRecordBuffer.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_RECORD_BUFFER_MQH
#define MSTNG_M5_OBSERVATION_RECORD_BUFFER_MQH

#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>

/**
 * M5観測の復元先を直接拡張し、確定済みの件数と未使用枠を区別する。
 * 配列は読込元が保持し、ここでは複製しない。
 */
class M5ObservationRecordBuffer {
public:
    /**
     * 直前の読込区間で確定した件数から追記を開始する。
     */
    template<typename ObservationRow>
    void begin(const ObservationRow &fromRecords[]) {
        this.count = ArraySize(fromRecords);
    }

    /**
     * 確定済みの観測件数を返す。
     */
    int getCount() {
        return this.count;
    }

    /**
     * 次の観測を格納する枠を確保する。
     */
    template<typename ObservationRow>
    bool reserveNext(ObservationRow &fromRecords[], string &fromError) {
        if (this.count >= M5_OBSERVATION_MAX_SLOTS) {
            fromError = "表示範囲のM5観測が" + IntegerToString(M5_OBSERVATION_MAX_SLOTS)
                + "件を超えています。チャート表示範囲を狭めてください。";

            return false;
        }

        // 末尾差分は2件まで、以降は256件単位で拡張し、各観測での配列サイズ変更を避ける。
        if (this.count == ArraySize(fromRecords)) {
            int capacity = 2;
            if (this.count >= 2) {
                capacity = MathMin(this.count + 256, M5_OBSERVATION_MAX_SLOTS);
            }

            if (!this.resizeRecords(fromRecords, capacity, fromError)) {
                return false;
            }
        }

        return true;
    }

    /**
     * 親観測の検証が完了した枠を確定する。
     */
    void accept() {
        this.count++;
    }

    /**
     * 復元先の末尾に未使用枠が残っているかを返す。
     */
    template<typename ObservationRow>
    bool needsTrim(const ObservationRow &fromRecords[]) {
        return this.count < ArraySize(fromRecords);
    }

    /**
     * 次の区間に未使用枠を引き継がないよう実件数に揃える。
     */
    template<typename ObservationRow>
    bool trim(ObservationRow &fromRecords[], string &fromError) {
        return this.resizeRecords(fromRecords, this.count, fromError);
    }

private:
    /** 検証済みの親観測件数。 */
    int count;

    /**
     * 復元用の配列をまとめて拡張し、読込完了時は実件数に揃える。
     */
    template<typename ObservationRow>
    bool resizeRecords(ObservationRow &fromRecords[], const int fromSize, string &fromError) {
        if (ArrayResize(fromRecords, fromSize) != fromSize) {
            fromError = "M5観測表示のメモリを確保できません。";

            return false;
        }

        return true;
    }
};

#endif

//+------------------------------------------------------------------+
//|                               ZigZagElliotAlertHistoryFilter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_ALERT_HISTORY_FILTER_MQH
#define MSTNG_ZIGZAG_ELLIOT_ALERT_HISTORY_FILTER_MQH

/**
 * 保存アラートの絞り込み条件を保持する。採用分析の欠損を補正なしで代用しない。
 */
class ZigZagElliotAlertHistoryFilter {
public:
    /**
     * 全件表示で初期化する。
     */
    ZigZagElliotAlertHistoryFilter() {
        this.reset(false);
    }

    /**
     * 条件を解除し、初期表示時だけENTRY入力設定を反映する。
     */
    void reset(const bool fromEntryOnly) {
        this.side = 0;
        this.entry = 0;
        this.wave = 0;
        this.correction = 0;
        if (fromEntryOnly) {
            this.entry = 1;
        }
    }

    /**
     * 対応ボタンの条件を順送りする。解除も検索条件の変更として扱う。
     */
    bool change(const string fromAction) {
        if (fromAction == "FilterSide") {
            this.side = (this.side + 1) % 3;
        } else if (fromAction == "FilterEntry") {
            this.entry = (this.entry + 1) % 3;
        } else if (fromAction == "FilterWave") {
            this.wave = (this.wave + 1) % 5;
        } else if (fromAction == "FilterCorrection") {
            this.correction = (this.correction + 1) % 4;
        } else if (fromAction == "FilterClear") {
            this.reset(false);
        } else {
            return false;
        }

        return true;
    }

    /**
     * 条件の選択肢数を返す。対象外の操作は0。
     */
    int getOptionCount(const string fromAction) {
        if (fromAction == "FilterSide" || fromAction == "FilterEntry") {
            return 3;
        }

        if (fromAction == "FilterWave") {
            return 5;
        }

        if (fromAction == "FilterCorrection") {
            return 4;
        }

        return 0;
    }

    /**
     * 現在選択中の位置を返す。対象外の操作は-1。
     */
    int getSelectedIndex(const string fromAction) {
        if (fromAction == "FilterSide") {
            return this.side;
        }

        if (fromAction == "FilterEntry") {
            return this.entry;
        }

        if (fromAction == "FilterWave") {
            return this.wave;
        }

        if (fromAction == "FilterCorrection") {
            return this.correction;
        }

        return -1;
    }

    /**
     * 選択肢の位置を検証して指定条件だけを直接変更する。
     */
    bool selectOption(const string fromAction, const int fromIndex) {
        if (fromIndex < 0 || fromIndex >= this.getOptionCount(fromAction)) {
            return false;
        }

        if (fromAction == "FilterSide") {
            this.side = fromIndex;
        } else if (fromAction == "FilterEntry") {
            this.entry = fromIndex;
        } else if (fromAction == "FilterWave") {
            this.wave = fromIndex;
        } else if (fromAction == "FilterCorrection") {
            this.correction = fromIndex;
        }

        return true;
    }

    /**
     * 保存された方向・ENTRY・採用M5主波・補正状態をAND条件で判定する。
     * 主波は概要から渡し、元波や副次波を代用しない。
     */
    bool matches(const string fromSide, const int fromEntry,
            const string fromWave, const string fromCorrection) {
        if ((this.side == 1 && fromSide != "BUY") || (this.side == 2 && fromSide != "SELL")) {
            return false;
        }

        if ((this.entry == 1 && fromEntry != 1) || (this.entry == 2 && fromEntry != 0)) {
            return false;
        }

        bool knownCorrection = fromCorrection == "APPLIED" || fromCorrection == "NONE";
        bool knownWave = knownCorrection && fromWave != "";
        if ((this.wave > 0 && this.wave < 4 && !knownWave)
                || (this.wave == 1 && fromWave != "1")
                || (this.wave == 2 && fromWave != "3")
                || (this.wave == 3 && fromWave != "5")
                || (this.wave == 4 && knownWave)) {
            return false;
        }

        if ((this.correction == 1 && fromCorrection != "APPLIED")
                || (this.correction == 2 && fromCorrection != "NONE")
                || (this.correction == 3 && knownCorrection)) {
            return false;
        }

        return true;
    }

    /**
     * 現在の条件、または指定選択肢を表示用の文字列にする。条件自体は変更しない。
     */
    string getLabel(const string fromAction, const int fromIndex = -1) {
        int index = fromIndex;
        if (index == -1) {
            index = this.getSelectedIndex(fromAction);
        }

        if (index < 0 || index >= this.getOptionCount(fromAction)) {
            return "";
        }

        if (fromAction == "FilterSide") {
            if (index == 1) {
                return "方向：BUY";
            }

            if (index == 2) {
                return "方向：SELL";
            }

            return "方向：すべて";
        }

        if (fromAction == "FilterEntry") {
            if (index == 1) {
                return "ENTRY：成立";
            }

            if (index == 2) {
                return "ENTRY：不成立";
            }

            return "ENTRY：すべて";
        }

        if (fromAction == "FilterWave") {
            if (index > 0 && index < 4) {
                return "M5主波：第" + IntegerToString(index * 2 - 1) + "波";
            }

            if (index == 4) {
                return "M5主波：不明";
            }

            return "M5主波：すべて";
        }

        if (index == 1) {
            return "補正：あり";
        }

        if (index == 2) {
            return "補正：なし";
        }

        if (index == 3) {
            return "補正：不明";
        }

        return "補正：すべて";
    }

    /**
     * 選択中の条件を強調するか判定する。
     */
    bool isActive(const string fromAction) {
        return (fromAction == "FilterSide" && this.side != 0)
            || (fromAction == "FilterEntry" && this.entry != 0)
            || (fromAction == "FilterWave" && this.wave != 0)
            || (fromAction == "FilterCorrection" && this.correction != 0);
    }

private:
    /** 0=全件、1=BUY、2=SELL。 */
    int side;

    /** 0=全件、1=成立、2=不成立。 */
    int entry;

    /** 0=全件、1=第1波、2=第3波、3=第5波、4=採用主波不明。 */
    int wave;

    /** 0=全件、1=補正あり、2=補正なし、3=未記録・不完全。 */
    int correction;
};

#endif

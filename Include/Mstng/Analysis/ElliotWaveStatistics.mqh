//+------------------------------------------------------------------+
//|                                         ElliotWaveStatistics.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ANALYSIS_ELLIOT_WAVE_STATISTICS_MQH
#define MSTNG_ANALYSIS_ELLIOT_WAVE_STATISTICS_MQH

#include <Mstng\Analysis\ElliotH4WaveStatisticsData.mqh>
#include <Mstng\Analysis\ElliotWaveStatisticsData.mqh>

/**
 * 表示対象銘柄のH1・H4参考統計を保持する。分析・売買判定・DBアクセスは行わない。
 * 銘柄が変わったときだけ組み込みデータを解析し、現在・保存パネルで共用する。
 */
class ElliotWaveStatistics {
public:
    /**
     * 未選択状態で初期化する。
     */
    ElliotWaveStatistics() {
        this.requestedSymbol = "";
        this.symbol = "";
        this.status = "集計なし";
        this.rowCount = 0;
        this.timeFrame = PERIOD_H1;
    }

    /**
     * 表示銘柄を選び、同一銘柄の再解析を避ける。
     */
    void selectSymbol(const string fromSymbol, const ENUM_TIMEFRAMES fromTimeFrame = PERIOD_H1) {
        if (this.requestedSymbol == fromSymbol && this.timeFrame == fromTimeFrame) {
            return;
        }

        this.requestedSymbol = fromSymbol;
        this.timeFrame = fromTimeFrame;
        this.symbol = fromSymbol;
        StringToUpper(this.symbol);
        this.rowCount = 0;
        this.status = "集計なし";
        string encoded = this.getEncodedRows(this.symbol);
        if (encoded == "") {
            // 接尾辞付きの実在銘柄だけを通貨情報で解決し、名前の部分一致は行わない。
            this.symbol = SymbolInfoString(fromSymbol, SYMBOL_CURRENCY_BASE)
                + SymbolInfoString(fromSymbol, SYMBOL_CURRENCY_PROFIT);
            encoded = this.getEncodedRows(this.symbol);
        }

        if (encoded == "") {
            return;
        }

        this.status = "読込失敗";
        string rows[];
        if (StringSplit(encoded, ';', rows) != 23) {
            return;
        }

        for (int i = 0; i < 23; i++) {
            string fields[];
            if (StringSplit(rows[i], '|', fields) != 8) {
                this.rowCount = 0;

                return;
            }

            this.keys[i] = fields[0] + "|" + fields[1] + "|" + fields[2];
            for (int j = 0; j < i; j++) {
                if (this.keys[j] == this.keys[i]) {
                    this.rowCount = 0;

                    return;
                }
            }

            for (int j = 0; j < 5; j++) {
                this.values[i][j] = fields[j + 3];
            }
        }

        this.rowCount = 23;
        this.status = "";
    }

    /**
     * 対象外とデータ不正を区別した状態を返す。
     */
    string getStatus() { return this.status; }

    /**
     * 選択した時間足の集計期間を返す。
     */
    string getPeriodText() {
        if (this.timeFrame == PERIOD_H4) {
            return ElliotH4WaveStatisticsData::getPeriodText();
        }

        return ElliotWaveStatisticsData::getPeriodText();
    }

    /**
     * H1の従来条件とH4のEXCLUDE条件を明示する。
     */
    string getQuality() {
        if (this.timeFrame == PERIOD_H4) {
            return ElliotH4WaveStatisticsData::getQuality();
        }

        return ElliotWaveStatisticsData::getQuality(this.symbol);
    }

    /**
     * 件数・中央値・平均・P75・P90のセルを返す。0件の統計は欠損表示とする。
     */
    string getCell(const bool fromParent, const int fromParentNumber, const string fromWave, const int fromColumn) {
        int index = this.findRow(fromParent, fromParentNumber, fromWave);
        if (index < 0 || fromColumn < 0 || fromColumn > 4) {
            return "—";
        }

        string value = this.values[index][fromColumn];
        if (StringLen(value) == 0) {
            return "—";
        }

        return value;
    }

    /**
     * P90と採用ルールを説明する。保存日時までの統計とは区別する。
     */
    string getTooltip(const bool fromParent, const int fromParentNumber, const string fromWave) {
        string frame = "H1";
        if (this.timeFrame == PERIOD_H4) {
            frame = "H4 / EXCLUDE";
        }

        string text = frame + " / " + this.getPeriodText()
            + " / 元通貨pips\n全期間の参考統計。保存当時までの統計ではありません。\nP90: "
            + this.getCell(fromParent, fromParentNumber, fromWave, 4) + "\n"
            + this.getQuality();
        if (fromWave == "CHANGED") {
            text += "\nCHANGED: 副次波ラベル・親キー変更を含む別枠。";
        }

        return text;
    }

private:
    /** 選択した統計の時間足。既存呼出元はH1を維持する。 */
    ENUM_TIMEFRAMES timeFrame;

    /** 最後に要求されたパネルの銘柄名。 */
    string requestedSymbol;

    /** 28ペアの参照キーとなる正規銘柄。 */
    string symbol;

    /** 表示用の読込状態。正常時は空文字。 */
    string status;

    /** 正常に読み込んだ行数。 */
    int rowCount;

    /** 種別・親番号・波番号で識別するキー。 */
    string keys[23];

    /** 検証済みの表示値。件数・中央値・平均・P75・P90。 */
    string values[23][5];

    /**
     * 対応する時間足の組み込みデータを取得する。未対応足では代用しない。
     */
    string getEncodedRows(const string fromSymbol) {
        if (this.timeFrame == PERIOD_H4) {
            return ElliotH4WaveStatisticsData::getRows(fromSymbol);
        }
        if (this.timeFrame == PERIOD_H1) {
            return ElliotWaveStatisticsData::getRows(fromSymbol);
        }

        return "";
    }

    /**
     * 最大23件から一致する行を探す。
     */
    int findRow(const bool fromParent, const int fromParentNumber, const string fromWave) {
        string kind = "S";
        if (fromParent) {
            kind = "P";
        }

        string key = kind + "|" + IntegerToString(fromParentNumber) + "|" + fromWave;
        for (int i = 0; i < this.rowCount; i++) {
            if (this.keys[i] == key) {
                return i;
            }
        }

        return -1;
    }
};

#endif // MSTNG_ANALYSIS_ELLIOT_WAVE_STATISTICS_MQH

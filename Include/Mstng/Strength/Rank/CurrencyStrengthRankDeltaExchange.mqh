//+------------------------------------------------------------------+
//|                            CurrencyStrengthRankDeltaExchange.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_RANK_DELTA_EXCHANGE_MQH
#define MSTNG_CURRENCY_STRENGTH_RANK_DELTA_EXCHANGE_MQH

#include <Mstng\Common\M5BarInterval.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthPairRankPoint.mqh>

/**
 * 文字列を含む順位点を端末内の一括転送用に変換した固定長レコード。
 */
struct CurrencyStrengthRankDeltaRow {
    /** 集計ID。 */
    long runId;

    /** M5開始時刻。 */
    datetime barTime;

    /** 保存時刻。 */
    datetime updatedAt;

    /** LIVEは1、TESTERは2。 */
    int source;

    /** 長中期の基軸通貨順位。 */
    int baseLong;

    /** 長中期の決済通貨順位。 */
    int quoteLong;

    /** 中短期の基軸通貨順位。 */
    int baseShort;

    /** 中短期の決済通貨順位。 */
    int quoteShort;

    /**
     * 保存済みの有効な順位点だけを転送する。
     */
    bool pack(const CurrencyStrengthPairRankPoint &fromPoint) {
        this.runId = fromPoint.runId;
        this.barTime = fromPoint.m5BarTime;
        this.updatedAt = fromPoint.updatedAt;
        this.source = 1;
        if (fromPoint.sourceMode == "TESTER") {
            this.source = 2;
        } else if (fromPoint.sourceMode != "LIVE") {
            return false;
        }

        this.baseLong = fromPoint.baseLongMediumTermAverageRank;
        this.quoteLong = fromPoint.quoteLongMediumTermAverageRank;
        this.baseShort = fromPoint.baseMediumShortTermAverageRank;
        this.quoteShort = fromPoint.quoteMediumShortTermAverageRank;

        return this.valid();
    }

    /**
     * 順位や取得元の異常を検出した場合は元のDB検索へ戻す。
     */
    bool valid() const {
        return this.runId > 0 && (this.source == 1 || this.source == 2) && this.barTime % M5_BAR_SECONDS == 0
            && this.baseLong >= 1 && this.baseLong <= 8 && this.quoteLong >= 1 && this.quoteLong <= 8
            && this.baseShort >= 1 && this.baseShort <= 8 && this.quoteShort >= 1 && this.quoteShort <= 8;
    }

    /**
     * 集計ID・保存時刻を含めて元の順位点へ戻す。
     */
    void unpack(CurrencyStrengthPairRankPoint &toPoint) const {
        toPoint.runId = this.runId;
        toPoint.m5BarTime = this.barTime;
        toPoint.updatedAt = this.updatedAt;
        toPoint.sourceMode = "LIVE";
        if (this.source == 2) {
            toPoint.sourceMode = "TESTER";
        }

        toPoint.baseLongMediumTermAverageRank = this.baseLong;
        toPoint.quoteLongMediumTermAverageRank = this.quoteLong;
        toPoint.baseMediumShortTermAverageRank = this.baseShort;
        toPoint.quoteMediumShortTermAverageRank = this.quoteShort;
    }
};

/**
 * 同一チャートの長中期と中短期で直前の検索結果を受け渡す。
 * 端末ローカルの専用ファイルを排他オープンし、競合時は待たずに通常検索へ戻る。
 */
class CurrencyStrengthRankDeltaExchange {
public:
    /**
     * 期間ごとに書込先を分け、別の期間の結果だけを参照する。
     */
    void initialize(const bool fromLong, const string fromFileName, const bool fromSplit,
            const bool fromCommon, const int fromProfile, const int fromWeight, const int fromDays) {
        string path = StringFormat("Mstng\\RankDelta\\v127_%I64d_", ChartID());
        this.output = path + "long.bin";
        this.inputPath = path + "short.bin";
        if (!fromLong) {
            this.output = path + "short.bin";
            this.inputPath = path + "long.bin";
        }

        this.settings = StringFormat("%d,%d,%d,%d,%d,%d,%s", (int)fromSplit, (int)fromCommon,
            fromProfile, fromWeight, fromDays, (int)_Period, fromFileName);
        this.expires = 0;
    }

    /**
     * 保存条件、取得対象と検索範囲が一致する直近の応答だけを受け取る。
     */
    bool receive(const datetime fromStart, const datetime fromEnd, const string fromBase,
            const string fromQuote, CurrencyStrengthPairRankPoint &toPoints[]) {
        this.received = false;
        this.key = StringFormat("%I64d|%I64d|%I64d|%s|%s|%s|%s|%s", (long)fromStart, (long)fromEnd,
            AccountInfoInteger(ACCOUNT_LOGIN), AccountInfoString(ACCOUNT_SERVER), _Symbol, fromBase, fromQuote,
            this.settings);
        if (!FileIsExist(this.inputPath)) {
            return false;
        }

        int handle = FileOpen(this.inputPath, FILE_BIN | FILE_UNICODE | FILE_READ);
        if (handle == INVALID_HANDLE) {
            return false;
        }

        this.received = this.readRows(handle, fromStart, fromEnd, toPoints);
        FileClose(handle);

        return this.received;
    }

    /**
     * 今回だけ相手の結果を使ったか返す。
     */
    bool wasReceived() const { return this.received; }

    /**
     * 正常に取得した非空の結果を一括転送する。共有失敗は自身の表示に影響させない。
     */
    void publish(const CurrencyStrengthPairRankPoint &fromPoints[]) {
        int count = ArraySize(fromPoints);
        CurrencyStrengthRankDeltaRow rows[];
        if (count == 0 || ArrayResize(rows, count) != count) {
            return;
        }

        for (int i = 0; i < count; i++) {
            if (!rows[i].pack(fromPoints[i])) {
                return;
            }
        }

        int handle = FileOpen(this.output, FILE_BIN | FILE_UNICODE | FILE_WRITE);
        if (handle == INVALID_HANDLE) {
            return;
        }

        this.expires = GetTickCount64() + 1500;
        FileWriteLong(handle, (long)this.expires);
        FileWriteLong(handle, (long)TimeLocal());
        FileWriteString(handle, this.key);
        FileWriteInteger(handle, count);
        bool complete = FileWriteArray(handle, rows, 0, count) == (uint)count;
        FileClose(handle);
        if (!complete) {
            this.cleanup(true);
        }
    }

    /**
     * 自身の転送ファイルだけを期限切れ又は終了時に回収する。
     */
    void cleanup(const bool fromForce) {
        if (this.expires == 0 || (!fromForce && GetTickCount64() < this.expires)) {
            return;
        }

        if (FileDelete(this.output) || !FileIsExist(this.output)) {
            this.expires = 0;
        }
    }

private:
    /** 自身の出力先。 */
    string output;

    /** もう一方の期間の出力先。 */
    string inputPath;

    /** DB設定と集計設定。 */
    string settings;

    /** 現在の検索範囲と参照条件。 */
    string key;

    /** 転送ファイルの期限。 */
    ulong expires;

    /** 直近の受信結果。 */
    bool received;

    /**
     * 古い結果、未完了の書込、件数や時系列の破損は採用しない。
     */
    bool readRows(const int fromHandle, const datetime fromStart, const datetime fromEnd,
            CurrencyStrengthPairRankPoint &toPoints[]) {
        ulong deadline = (ulong)FileReadLong(fromHandle);
        datetime saved = (datetime)FileReadLong(fromHandle);
        ulong now = GetTickCount64();
        datetime localTime = TimeLocal();
        if (deadline <= now || deadline - now > 1500 || saved > localTime || localTime - saved > 2
                || FileReadString(fromHandle, StringLen(this.key)) != this.key) {
            return false;
        }

        int count = FileReadInteger(fromHandle);
        CurrencyStrengthRankDeltaRow rows[];
        if (count < 1 || count > (fromEnd - fromStart) / M5_BAR_SECONDS + 1
                || FileSize(fromHandle) != FileTell(fromHandle) + (ulong)count * sizeof(CurrencyStrengthRankDeltaRow)
                || ArrayResize(rows, count) != count || FileReadArray(fromHandle, rows, 0, count) != (uint)count) {
            return false;
        }

        datetime previous = fromStart - 1;
        for (int i = 0; i < count; i++) {
            if (!rows[i].valid() || rows[i].barTime <= previous || rows[i].barTime > fromEnd) {
                return false;
            }

            previous = rows[i].barTime;
        }

        if (ArrayResize(toPoints, count) != count) {
            return false;
        }

        for (int i = 0; i < count; i++) {
            rows[i].unpack(toPoints[i]);
        }

        return true;
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_RANK_DELTA_EXCHANGE_MQH

//+------------------------------------------------------------------+
//|                                           M5ObservationQuery.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_QUERY_MQH
#define MSTNG_M5_OBSERVATION_QUERY_MQH

/**
 * M5観測一覧・詳細のSQLハンドルを単独で所有し、照合行と後続行で共用する。
 */
class M5ObservationQuery {
public:
    /**
     * 未取得状態で開始する。
     */
    M5ObservationQuery() {
        this.request = INVALID_HANDLE;
    }

    /**
     * 途中終了した場合も未解放の要求を残さない。
     */
    ~M5ObservationQuery() {
        this.close();
    }

    /**
     * 準備した要求を引き受ける。
     */
    void attach(const int fromRequest) {
        this.close();
        this.request = fromRequest;
    }

    /**
     * 読取中の要求を返す。呼出側では解放しない。
     */
    int getHandle() const { return this.request; }

    /**
     * 銘柄照合・一覧・詳細の共通パラメーターを同じ順序で設定する。
     */
    bool bindRange(const long fromRunId, const string fromSymbol, const string fromMode,
            const string fromServer, const datetime fromStart, const datetime fromEnd, const datetime fromKnown) {
        return this.request != INVALID_HANDLE && DatabaseBind(this.request, 0, fromRunId)
            && DatabaseBind(this.request, 1, fromSymbol) && DatabaseBind(this.request, 2, fromMode)
            && DatabaseBind(this.request, 3, fromServer) && DatabaseBind(this.request, 4, (long)fromStart)
            && DatabaseBind(this.request, 5, (long)fromEnd) && DatabaseBind(this.request, 6, (long)fromKnown);
    }

    /**
     * 次の区間やトランザクション終了へ進む前に要求を解放する。
     */
    void close() {
        if (this.request != INVALID_HANDLE) {
            DatabaseFinalize(this.request);
            this.request = INVALID_HANDLE;
        }
    }

private:
    /** 準備済みSQL。 */
    int request;
};

#endif // MSTNG_M5_OBSERVATION_QUERY_MQH

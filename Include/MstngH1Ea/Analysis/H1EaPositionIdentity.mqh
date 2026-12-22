//+------------------------------------------------------------------+
//|                                         H1EaPositionIdentity.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGH1EA_ANALYSIS_H1EAPOSITIONIDENTITY_MQH
#define MSTNGH1EA_ANALYSIS_H1EAPOSITIONIDENTITY_MQH

/**
 * 28銘柄の保有・注文・約定を銘柄とMagicの組で識別する。
 */
class H1EaPositionIdentity {
public:
    /**
     * 検証済みのRunを登録する。
     */
    void set(const int fromIndex, const string fromSymbol, const ulong fromMagic) {
        this.symbols[fromIndex] = fromSymbol;
        this.magics[fromIndex] = fromMagic;
    }

    /**
     * 通貨とMagicの組み合わせが対象EAに属するか判定する。
     */
    bool owns(const string fromSymbol, const ulong fromMagic) const {
        for (int i = 0; i < 28; i++) {
            if (this.symbols[i] == fromSymbol && this.magics[i] == fromMagic) {
                return true;
            }
        }

        return false;
    }

private:
    /** 対象通貨。 */
    string symbols[28];

    /** 対象通貨に対応するMagic。 */
    ulong magics[28];
};

#endif

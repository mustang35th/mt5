//+------------------------------------------------------------------+
//|                                           EaVolumeNormalizer.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_RUNTIME_EAVOLUMENORMALIZER_MQH
#define MSTNGEACOMMON_RUNTIME_EAVOLUMENORMALIZER_MQH

/**
 * 取引銘柄の最小・最大ロットと数量刻みに従い、3つのEAで共通の丸めを行う。
 */
class EaVolumeNormalizer {
public:
    /**
     * 設定ロットを許容範囲に収めた後、数量刻みで切り下げる。
     * @return 銘柄の数量条件が有効で、丸めた結果が許容範囲内ならtrue。
     */
    static bool normalize(const string fromSymbol, const double fromLotSize, double &fromVolume) {
        double minimum = SymbolInfoDouble(fromSymbol, SYMBOL_VOLUME_MIN);
        double maximum = SymbolInfoDouble(fromSymbol, SYMBOL_VOLUME_MAX);
        double step = SymbolInfoDouble(fromSymbol, SYMBOL_VOLUME_STEP);
        if (!MathIsValidNumber(minimum) || !MathIsValidNumber(maximum)
                || !MathIsValidNumber(step) || minimum <= 0.0 || maximum < minimum || step <= 0.0) {
            return false;
        }

        double requested = MathMax(minimum, MathMin(maximum, fromLotSize));
        fromVolume = NormalizeDouble(MathFloor(requested / step + 0.00000001) * step, 8);

        return fromVolume >= minimum - 0.00000001 && fromVolume <= maximum + 0.00000001;
    }
};

#endif

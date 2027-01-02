//+------------------------------------------------------------------+
//|                                    ZigZagElliotChartSettings.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_CHART_SETTINGS_MQH
#define MSTNG_ZZE_CHART_SETTINGS_MQH

#include <Mstng\Indicator\ZigZagElliot\Alert\Policy\ZigZagElliotEntryPolicy.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * Monitorの新規自動表示から、通常版の初期化へ設定を一度だけ渡す。
 * テンプレートを変更せず、端末内の一時変数をチャート・時間足・銘柄で限定する。
 */
class ZigZagElliotChartSettings {
public:
    /**
     * テンプレート適用を依頼する前に参照元と比較ログ設定をまとめて予約する。
     * @return 予約取消用の名前。失敗時は空文字。
     */
    static string publish(const long fromChartId, const string fromSymbol, const ENUM_TIMEFRAMES fromFrame,
            const ZigZagElliotConfig &fromConfig) {
        string name = key(fromChartId, fromSymbol, fromFrame);
        int profile = (int)fromConfig.currencyStrengthDatabaseProfile;
        if (name == "" || profile < 0 || profile > 3 || GlobalVariableCheck(name) || !GlobalVariableTemp(name)) {
            return "";
        }

        // 下位2ビットに参照元、その上にログの有無、残りに発行時刻（ミリ秒）を格納する。
        long value = (long)GetTickCount64() * 8 + profile;
        if (fromConfig.decisionLogEnabled) {
            value += 4;
        }

        if (GlobalVariableSet(name, (double)value) == 0) {
            GlobalVariableDel(name);

            return "";
        }

        return name;
    }

    /**
     * 発行後60秒以内の設定を一度だけ採用する。期限切れや取得失敗時は入力値を維持する。
     */
    static bool consume(ZigZagElliotConfig &fromConfig) {
        string name = key(ChartID(), _Symbol, _Period);
        double stored = 0.0;
        if (name == "" || !GlobalVariableCheck(name) || !GlobalVariableGet(name, stored)
                || !MathIsValidNumber(stored) || stored <= 0.0 || stored != MathFloor(stored)) {
            return false;
        }

        // 同一チャートで複数の初期化が競合しても一度しか反映しない。
        if (!GlobalVariableDel(name)) {
            return false;
        }

        long value = (long)stored;
        long age = (long)GetTickCount64() - value / 8;
        if (age < 0 || age >= 60000) {
            return false;
        }

        fromConfig.currencyStrengthDatabaseProfile = (CurrencyStrengthRankDatabaseProfile)(value % 4);
        fromConfig.decisionLogEnabled = (value % 8) >= 4;

        return true;
    }

private:
    /**
     * テスターと対象外の時間足では一時変数を使用しない。
     */
    static string key(const long fromChartId, const string fromSymbol, const ENUM_TIMEFRAMES fromFrame) {
        if (Util::isStrategyTester() || fromChartId <= 0 || fromSymbol == ""
                || !ZigZagElliotEntryPolicy::supportsMonitor(fromFrame)) {
            return "";
        }

        string name = "ZZE.Auto." + IntegerToString(fromChartId) + "." + IntegerToString((int)fromFrame) + "." + fromSymbol;
        if (StringLen(name) > 63) {
            return "";
        }

        return name;
    }
};

#endif // MSTNG_ZZE_CHART_SETTINGS_MQH

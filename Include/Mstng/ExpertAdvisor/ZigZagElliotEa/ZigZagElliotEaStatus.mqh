//+------------------------------------------------------------------+
//|                                         ZigZagElliotEaStatus.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_EA_STATUS_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_EA_STATUS_MQH

#include <Mstng\Log\Logger.mqh>
#include <Mstng\Util\TimeUtil.mqh>

/**
 * 統合EAの稼働状態を表示し、自分で作成したラベルだけを解放する。
 */
class ZigZagElliotEaStatus {
public:
    /**
     * 表示しない場合はオブジェクトを所有しない。
     */
    ZigZagElliotEaStatus() {
        this.statusName = "";
    }

    /**
     * 他のインジケーターのコメントを変更せず、左上に専用ラベルを作る。
     */
    void createStatus() {
        string name = "ZigZagElliotEa.Status." + IntegerToString(ChartID());
        if (ObjectFind(0, name) >= 0 || !ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0)) {
            return;
        }

        this.statusName = name;
        ObjectSetInteger(0, name, OBJPROP_XDISTANCE, 10);
        ObjectSetInteger(0, name, OBJPROP_YDISTANCE, 24);
        ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
        ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 10);
        ObjectSetString(0, name, OBJPROP_FONT, "Meiryo UI");
    }

    /**
     * エントリーの対象範囲と、保護による保留数を表示する。
     */
    void updateStatus(const int fromCount, const int fromPending, const bool fromSupported,
            Logger &fromLogger, const string fromMethod) {
        string scope = _Symbol;
        if (fromCount > 1) {
            scope = "全" + IntegerToString(fromCount) + "通貨";
        }

        string text = "ZigZagElliotEa  " + TimeUtil::convertTimeFrameToString(_Period) + "  " + scope;
        if (!fromSupported) {
            text += "  対応外・新規停止";
        }

        if (fromPending > 0) {
            text += "  旧時間足を管理中 " + IntegerToString(fromPending) + "通貨";
        }

        fromLogger.info(fromMethod, text);
        if (this.statusName != "") {
            color labelColor = clrDeepSkyBlue;
            if (!fromSupported || fromPending > 0) {
                labelColor = clrOrange;
            }

            ObjectSetInteger(0, this.statusName, OBJPROP_COLOR, labelColor);
            ObjectSetString(0, this.statusName, OBJPROP_TEXT, text);
        }
    }

    /**
     * 終了・初期化失敗時に所有中のラベルを解放する。
     */
    void clear() {
        if (this.statusName != "") {
            ObjectDelete(0, this.statusName);
            this.statusName = "";
        }
    }

private:
    /** 作成に成功したラベル名。 */
    string statusName;
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_EA_STATUS_MQH

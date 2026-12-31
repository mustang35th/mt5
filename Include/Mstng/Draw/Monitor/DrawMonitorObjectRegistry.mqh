//+------------------------------------------------------------------+
//|                                    DrawMonitorObjectRegistry.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_MONITOR_OBJECT_REGISTRY_MQH
#define MSTNG_DRAW_MONITOR_OBJECT_REGISTRY_MQH

#include <Mstng\Draw\Monitor\DrawMonitorTextFitCache.mqh>

/**
 * 監視パネルの1オブジェクトへ反映済みの描画値を保持する。
 */
struct DrawZigZagElliotMonitorObject {
    /** 固有接頭辞を含むオブジェクト名。 */
    string objectName;

    /** オブジェクトを作成済みの場合true。 */
    bool created;

    /** 反映済みの左位置。 */
    long positionX;

    /** 反映済みの上位置。 */
    long positionY;

    /** 反映済みの幅。 */
    long width;

    /** 反映済みの高さ。 */
    long height;

    /** 反映済みのフォントサイズ。 */
    long fontSize;

    /** 反映済みの文字色または枠色。 */
    long foreground;

    /** 反映済みの背景色。 */
    long background;

    /** 反映済みの表示文字列。 */
    string text;

    /** 反映済みのツールチップ。 */
    string tooltip;

    /**
     * 作成直後に全可変項目を設定できる状態へ戻す。
     */
    void reset() {
        this.created = false;
        this.positionX = -1;
        this.positionY = -1;
        this.width = -1;
        this.height = -1;
        this.fontSize = -1;
        this.foreground = -1;
        this.background = -1;
        this.text = "未設定の描画値";
        this.tooltip = "未設定の描画値";
    }
};

/**
 * 監視一覧専用の描画要素を名前順に管理し、変更したプロパティだけを反映する。
 */
class DrawMonitorObjectRegistry {
public:
    /** 今回のupdateで描画値を変更した場合true。 */
    bool changed;

    /** 現在描画中の行・見出しで作成・設定反映・文字計測に失敗した場合true。 */
    bool rowDrawFailed;

    /**
     * 監視パネル固有の描画先を設定する。
     */
    void initialize(const long fromChartId, const string fromPrefix) {
        this.chartId = fromChartId;
        this.objectPrefix = fromPrefix;
        this.changed = false;
        this.rowDrawFailed = false;
    }

    /**
     * 初期化中に背景を確保する。
     */
    bool ensurePanel() {
        return this.ensureObject("Panel", OBJ_RECTANGLE_LABEL) >= 0;
    }

    /**
     * パネルと同じ固有接頭辞を持つ要素と計測キャッシュを解放する。
     */
    void clear(const bool fromInitialized) {
        if (fromInitialized && this.objectPrefix != "") {
            ObjectsDeleteAll(this.chartId, this.objectPrefix, -1, -1);
        }

        this.textFitCache.clear();
        ArrayResize(this.objects, 0);
        this.objectPrefix = "";
        this.rowDrawFailed = false;
        this.changed = false;
    }

    /**
     * 削除後の再利用枠も含む管理件数を返す。
     */
    int count() {
        return ArraySize(this.objects);
    }

    /**
     * 指定接頭辞で作成済みの要素名だけを返す。削除候補の判定に使う。
     */
    string getCreatedName(const int fromIndex, const string fromPrefix) {
        if (fromIndex < 0 || fromIndex >= ArraySize(this.objects) || !this.objects[fromIndex].created
                || StringFind(this.objects[fromIndex].objectName, fromPrefix) != 0) {
            return "";
        }

        return this.objects[fromIndex].objectName;
    }

    /**
     * ラベルと同じフォントの文字幅を返す。測定できない場合は-1。
     */
    int measureTextWidth(const string fromText, const int fromFontSize) {
        int width = this.textFitCache.measureTextWidth(fromText, fromFontSize);
        if (this.textFitCache.wasMeasurementFailed()) {
            this.rowDrawFailed = true;
        }

        return width;
    }

    /**
     * 文字ラベルの可変項目だけを更新する。
     */
    void drawLabel(const string fromSuffix, const int fromLeft, const int fromTop,
            const int fromWidth, const int fromFontSize, const color fromColor,
            const string fromText, const string fromTooltip) {
        int objectIndex = this.ensureObject(fromSuffix, OBJ_LABEL);
        if (objectIndex < 0) {
            return;
        }

        string objectName = this.objects[objectIndex].objectName;
        this.setInteger(objectName, OBJPROP_XDISTANCE, fromLeft, this.objects[objectIndex].positionX);
        this.setInteger(objectName, OBJPROP_YDISTANCE, fromTop, this.objects[objectIndex].positionY);
        this.setInteger(objectName, OBJPROP_FONTSIZE, fromFontSize, this.objects[objectIndex].fontSize);
        this.setInteger(objectName, OBJPROP_COLOR, fromColor, this.objects[objectIndex].foreground);
        string text = this.fitText(fromText, fromWidth, fromFontSize);
        if (text == "") {
            text = " ";
        }

        this.setString(objectName, OBJPROP_TEXT, text, this.objects[objectIndex].text);
        this.setString(objectName, OBJPROP_TOOLTIP, fromTooltip, this.objects[objectIndex].tooltip);
    }

    /**
     * 背景矩形の位置・サイズ・色を必要な場合だけ更新する。
     */
    void drawRectangle(const string fromSuffix, const int fromLeft, const int fromTop,
            const int fromWidth, const int fromHeight, const color fromBackground, const color fromBorder) {
        int objectIndex = this.ensureObject(fromSuffix, OBJ_RECTANGLE_LABEL);
        if (objectIndex < 0) {
            return;
        }

        string objectName = this.objects[objectIndex].objectName;
        this.setInteger(objectName, OBJPROP_XDISTANCE, fromLeft, this.objects[objectIndex].positionX);
        this.setInteger(objectName, OBJPROP_YDISTANCE, fromTop, this.objects[objectIndex].positionY);
        this.setInteger(objectName, OBJPROP_XSIZE, fromWidth, this.objects[objectIndex].width);
        this.setInteger(objectName, OBJPROP_YSIZE, fromHeight, this.objects[objectIndex].height);
        this.setInteger(objectName, OBJPROP_BGCOLOR, fromBackground, this.objects[objectIndex].background);
        this.setInteger(objectName, OBJPROP_COLOR, fromBorder, this.objects[objectIndex].foreground);
        this.setString(objectName, OBJPROP_TOOLTIP, "\n", this.objects[objectIndex].tooltip);
    }

    /**
     * ボタンの表示だけを更新する。押下状態の解除はイベント処理側が行う。
     */
    void drawButton(const string fromSuffix, const int fromLeft, const int fromTop,
            const int fromWidth, const string fromText, const color fromBackground, const string fromTooltip,
            const int fromHeight, const int fromFontSize) {
        int objectIndex = this.ensureObject(fromSuffix, OBJ_BUTTON);
        if (objectIndex < 0) {
            return;
        }

        string objectName = this.objects[objectIndex].objectName;
        this.setInteger(objectName, OBJPROP_XDISTANCE, fromLeft, this.objects[objectIndex].positionX);
        this.setInteger(objectName, OBJPROP_YDISTANCE, fromTop, this.objects[objectIndex].positionY);
        this.setInteger(objectName, OBJPROP_XSIZE, fromWidth, this.objects[objectIndex].width);
        this.setInteger(objectName, OBJPROP_YSIZE, fromHeight, this.objects[objectIndex].height);
        this.setInteger(objectName, OBJPROP_FONTSIZE, fromFontSize, this.objects[objectIndex].fontSize);
        this.setInteger(objectName, OBJPROP_BGCOLOR, fromBackground, this.objects[objectIndex].background);
        this.setInteger(objectName, OBJPROP_COLOR, clrWhite, this.objects[objectIndex].foreground);
        this.setString(objectName, OBJPROP_TEXT, this.fitText(fromText, fromWidth - 8, fromFontSize),
            this.objects[objectIndex].text);
        this.setString(objectName, OBJPROP_TOOLTIP, fromTooltip, this.objects[objectIndex].tooltip);
    }

    /**
     * 名前順の登録表で表示ボタンの範囲だけを照合する。削除に失敗した名前は次回も対象に残す。
     */
    bool removeHiddenButtons(const string &fromVisibleNames[]) {
        string prefix = this.objectPrefix + "Open";
        bool success = true;
        for (int i = this.findObjectPosition(prefix); i < ArraySize(this.objects); i++) {
            string name = this.objects[i].objectName;
            if (StringFind(name, prefix) != 0) {
                break;
            }

            if (!this.objects[i].created) {
                continue;
            }

            bool visible = false;
            for (int j = 0; j < ArraySize(fromVisibleNames); j++) {
                if (name == fromVisibleNames[j]) {
                    visible = true;
                    break;
                }
            }

            if (!visible) {
                this.removeObject(name);
                if (this.objects[i].created) {
                    success = false;
                }
            }
        }

        return success;
    }

    /**
     * 所有一覧にある作成済みオブジェクトだけを削除する。
     */
    void removeObject(const string fromObjectName) {
        int objectIndex = this.findObject(fromObjectName);
        if (objectIndex < 0 || !this.objects[objectIndex].created) {
            return;
        }

        if (ObjectDelete(this.chartId, fromObjectName)) {
            this.objects[objectIndex].created = false;
            this.changed = true;
        } else {
            this.rowDrawFailed = true;
        }
    }

private:
    /** 描画先チャートID。 */
    long chartId;

    /** 他の描画と共有しないオブジェクト名接頭辞。 */
    string objectPrefix;

    /** 名前の昇順で保持する反映済みオブジェクトとプロパティ値。 */
    DrawZigZagElliotMonitorObject objects[];

    /** フォントサイズ・列幅ごとの実測幅と省略結果。 */
    DrawMonitorTextFitCache textFitCache;

    /**
     * 全文を測定し、列幅に収まらない場合だけ末尾を省略する。
     */
    string fitText(const string fromText, const int fromWidth, const int fromFontSize) {
        string text = this.textFitCache.fitMonitorText(fromText, fromWidth, fromFontSize);
        if (this.textFitCache.wasMeasurementFailed()) {
            this.rowDrawFailed = true;
        }

        return text;
    }

    /**
     * 固定プロパティを新規作成時だけ設定して、反映値の保持位置を返す。
     */
    int ensureObject(const string fromSuffix, const ENUM_OBJECT fromType) {
        string objectName = this.objectPrefix + fromSuffix;
        int objectIndex = this.findObjectPosition(objectName);
        int objectCount = ArraySize(this.objects);
        bool registered = objectIndex < objectCount && this.objects[objectIndex].objectName == objectName;
        if (registered && this.objects[objectIndex].created) {
            return objectIndex;
        }

        if (!registered) {
            if (ArrayResize(this.objects, objectCount + 1) != objectCount + 1) {
                this.rowDrawFailed = true;

                return -1;
            }

            for (int i = objectCount; i > objectIndex; i--) {
                this.objects[i] = this.objects[i - 1];
            }

            this.objects[objectIndex].objectName = objectName;
        }

        this.objects[objectIndex].reset();
        if (!ObjectCreate(this.chartId, objectName, fromType, 0, 0, 0)) {
            this.rowDrawFailed = true;
            return -1;
        }

        ObjectSetInteger(this.chartId, objectName, OBJPROP_CORNER, CORNER_LEFT_UPPER);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_BACK, false);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_SELECTABLE, false);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_SELECTED, false);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_HIDDEN, true);
        if (fromType == OBJ_RECTANGLE_LABEL) {
            ObjectSetInteger(this.chartId, objectName, OBJPROP_BORDER_TYPE, BORDER_FLAT);
            ObjectSetInteger(this.chartId, objectName, OBJPROP_ZORDER, 0);
        } else {
            ObjectSetString(this.chartId, objectName, OBJPROP_FONT, "Meiryo");
            ObjectSetInteger(this.chartId, objectName, OBJPROP_ZORDER, 2);
            if (fromType == OBJ_LABEL) {
                ObjectSetInteger(this.chartId, objectName, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
            } else {
                ObjectSetInteger(this.chartId, objectName, OBJPROP_STATE, false);
                ObjectSetInteger(this.chartId, objectName, OBJPROP_BORDER_COLOR, C'97,112,132');
            }
        }

        this.objects[objectIndex].created = true;
        this.changed = true;

        return objectIndex;
    }

    /**
     * 所有オブジェクト名を二分探索し、未登録なら-1を返す。
     */
    int findObject(const string fromObjectName) {
        int objectIndex = this.findObjectPosition(fromObjectName);
        if (objectIndex < ArraySize(this.objects) && this.objects[objectIndex].objectName == fromObjectName) {
            return objectIndex;
        }

        return -1;
    }

    /**
     * 名前の昇順一覧から一致位置、または新規挿入位置を返す。
     */
    int findObjectPosition(const string fromObjectName) {
        int leftIndex = 0;
        int rightIndex = ArraySize(this.objects);
        while (leftIndex < rightIndex) {
            int middleIndex = leftIndex + (rightIndex - leftIndex) / 2;
            if (StringCompare(this.objects[middleIndex].objectName, fromObjectName) < 0) {
                leftIndex = middleIndex + 1;
            } else {
                rightIndex = middleIndex;
            }
        }

        return leftIndex;
    }

    /**
     * 整数プロパティに差分がある場合だけ反映する。
     */
    void setInteger(const string fromObjectName, const ENUM_OBJECT_PROPERTY_INTEGER fromProperty,
            const long fromValue, long &fromPrevious) {
        if (fromValue == fromPrevious) {
            return;
        }

        if (ObjectSetInteger(this.chartId, fromObjectName, fromProperty, fromValue)) {
            fromPrevious = fromValue;
            this.changed = true;
        } else {
            this.rowDrawFailed = true;
        }
    }

    /**
     * 文字列プロパティに差分がある場合だけ反映する。
     */
    void setString(const string fromObjectName, const ENUM_OBJECT_PROPERTY_STRING fromProperty,
            const string fromValue, string &fromPrevious) {
        if (fromValue == fromPrevious) {
            return;
        }

        if (ObjectSetString(this.chartId, fromObjectName, fromProperty, fromValue)) {
            fromPrevious = fromValue;
            this.changed = true;
        } else {
            this.rowDrawFailed = true;
        }
    }
};

#endif // MSTNG_DRAW_MONITOR_OBJECT_REGISTRY_MQH

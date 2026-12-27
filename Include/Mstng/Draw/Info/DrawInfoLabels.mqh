//+------------------------------------------------------------------+
//|                                               DrawInfoLabels.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_INFO_LABELS_MQH
#define MSTNG_DRAW_INFO_LABELS_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Draw\Cache\DrawAuditBudget.mqh>
#include <Mstng\Draw\Cache\DrawLayerOrder.mqh>
#include <Mstng\Draw\Info\DrawLabelCheckSchedule.mqh>
#include <Mstng\Draw\Info\DrawZigZagElliotInfoLayout.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 右上情報欄の各ラベルに対応する差分描画用の管理番号。
 */
enum ElliotInfoLabelIndex {
    infoJst,
    infoServer,
    infoExecTime,
    infoSymbolPrefix,
    infoHigh,
    infoLow,
    infoDiff,
    infoDiffJpy,
    infoTimeFrame,
    infoHighTitle,
    infoLowTitle,
    infoDiffTitle,
    infoDiffJpyTitle,
    infoJstTitle,
    infoServerTitle,
    infoServerOffset,
    infoSymbolBase,
    infoSymbolQuote,
    infoSymbolSuffix,
    infoCorrection,
    infoLabelCount
};

/**
 * 右上情報ラベルごとの反映状態と存在確認履歴。
 */
struct DrawInfoLabelState {
    /** 時計6個・銘柄5個・当日レート8個の固定設定・文字反映が成功した場合true。 */
    bool ready;

    /** 削除通知と照合する完全なオブジェクト名。 */
    string name;

    /** 設定済み要素の存在を再確認できた場合true。 */
    bool stable;

    /** 非表示への切替時に削除済みの場合true。 */
    bool removed;

    /** 情報ラベルへ最後に反映した文字。 */
    string text;

    /** 情報ラベルへ最後に反映した説明文。 */
    string tooltip;

    /** ラベルごとの最終確認時刻（ミリ秒）。 */
    ulong lastCheckTick;
};

/**
 * 存在確認後に反映するラベルの初期属性と表示内容。
 */
struct DrawInfoLabelWrite {
    /** 対象ラベルの管理番号。 */
    int index;

    /** 存在確認時のオブジェクト名。 */
    string name;

    /** 未作成のため新規作成する場合true。 */
    bool create;

    /** 文字色。 */
    color drawColor;

    /** フォントサイズ。 */
    int fontSize;

    /** 表示する文字列。 */
    string text;

    /** 情報欄内の横位置。 */
    int left;

    /** 情報欄内の縦位置。 */
    int top;

    /** 説明文。 */
    string tooltip;

    /** 文字列の基準位置。 */
    ENUM_ANCHOR_POINT anchor;

    /**
     * 初回と復旧の反映に使う属性を、存在確認の結果とともに保持する。
     */
    void capture(const int fromIndex, const string &fromName, const bool fromCreate, const color fromColor,
            const int fromFontSize, const string &fromText, const int fromX, const int fromY,
            const string &fromTooltip, const ENUM_ANCHOR_POINT fromAnchor) {
        this.index = fromIndex;
        this.name = fromName;
        this.create = fromCreate;
        this.drawColor = fromColor;
        this.fontSize = fromFontSize;
        this.text = fromText;
        this.left = fromX;
        this.top = fromY;
        this.tooltip = fromTooltip;
        this.anchor = fromAnchor;
    }
};

/**
 * 右上情報欄の固定ラベルの作成・差分反映と削除を管理する。
 */
class DrawInfoLabels {
public:
    /**
     * チャート上のラベルは残したまま、初回描画に備える。
     */
    DrawInfoLabels() {
        this.distributeChecks = !Util::isStrategyTester();
        this.reset();
    }

    /**
     * 余白またはフォントの設定後、次回の描画で固定属性を再反映する。
     */
    void configure(const int fromRightDistance, const string &fromFontFace) {
        this.infoRightDistance = fromRightDistance;
        this.fontFace = fromFontFace;
        for (int i = 0; i < infoLabelCount; i++) {
            this.invalidate(i);
        }
    }

    /**
     * 銘柄名の幅をラベルと同じフォントで計測するために返す。
     */
    string getFontFace() {
        return this.fontFace;
    }

    /**
     * 指定したラベルの座標や色を次回の描画で再設定する。
     */
    void invalidate(const int fromIndex) {
        this.labels[fromIndex].ready = false;
        this.labels[fromIndex].stable = false;
    }

    /**
     * 自分が最後に表示した名前だけを次回更新時の即時確認対象にする。
     */
    void noticeDeletion(const string fromName) {
        for (int i = 0; i < infoLabelCount; i++) {
            if (this.labels[i].ready && this.labels[i].name == fromName) {
                this.invalidate(i);

                return;
            }
        }
    }

    /**
     * 指定したラベルを削除し、再表示時はすべての属性を設定する。
     *
     * @return 存在しない場合または削除要求に成功した場合true
     */
    bool remove(const int fromIndex, const string fromObjectName) {
        this.invalidate(fromIndex);
        this.labels[fromIndex].text = "";
        this.labels[fromIndex].tooltip = "";
        string objectName = this.getInfoLabelObjectName(fromObjectName);

        if (this.distributeChecks && this.labels[fromIndex].removed && this.labels[fromIndex].name == objectName) {
            return true;
        }

        this.labels[fromIndex].name = objectName;
        this.labels[fromIndex].removed = DrawSyncTiming::findObject(0, objectName) < 0 || ObjectDelete(0, objectName);

        return this.labels[fromIndex].removed;
    }

    /**
     * 情報欄専用の固定接頭辞を持つラベルだけを削除し、反映履歴を破棄する。
     */
    void clear() {
        ObjectsDeleteAll(0, this.getInfoLabelObjectName(""), 0, -1);
        this.reset();
    }

    /**
     * 銘柄・高安・値幅と時計の確認を別々に進める。補助表示を保留した回も順番を飛ばさない。
     */
    void beginLabelChecks(const bool fromClock) {
        this.shareCheckTick = this.distributeChecks;
        if (this.shareCheckTick) {
            this.groupTick = GetTickCount64();
        }

        if (fromClock) {
            this.clockGroup = (this.clockGroup + 1) % 3;
        } else {
            this.rateGroup = (this.rateGroup + 1) % 3;
        }
    }

    /**
     * 当日情報または時計の照合完了後に作成・差分設定を指定順に反映する。
     */
    void endLabelChecks() {
        for (int i = 0; i < this.pendingCount; i++) {
            this.writeLabel(this.pending[i]);
        }

        this.pendingCount = 0;
        this.shareCheckTick = false;
    }

    /**
     * 情報ラベルを再利用し、表示文字と説明文をそれぞれ変更時だけ更新する。
     * 各ラベルの色・フォント・サイズ・座標は固定し、初回と再試行時だけ反映する。
     * 手動削除時は再作成し、設定に失敗した場合は次回に全属性を再試行する。
     * 通常チャートの設定済み要素は、存在確認を5秒、確認成功後は15秒以上空けてグループ別に進める。
     *
     * @param fromIndex 時計・銘柄・当日レートの項目名と値に対応するキャッシュ番号
     * @param fromObjectName 接頭辞を除いたラベル名
     * @param fromColor 文字色
     * @param fromFontSize 文字サイズ
     * @param fromText 表示文字
     * @param fromX 情報欄左端からのX位置
     * @param fromY Y座標
     * @param fromTooltip 説明文。空文字の場合は標準の説明を使用する。
     * @param fromAnchor 左揃え・右揃えの基準点
     * @param fromTimingEnabled 更新診断を表示する場合true
     */
    void update(
        int fromIndex,
        string fromObjectName,
        color fromColor,
        int fromFontSize,
        string fromText,
        int fromX,
        int fromY,
        string fromTooltip = "",
        ENUM_ANCHOR_POINT fromAnchor = ANCHOR_LEFT_UPPER,
        bool fromTimingEnabled = false
    ) {
        bool checkExistence = true;
        bool periodic = this.distributeChecks && this.labels[fromIndex].ready;
        if (this.distributeChecks || (fromIndex == infoExecTime && fromTimingEnabled)) {
            ulong currentTick = this.groupTick;
            if (!this.shareCheckTick) {
                currentTick = GetTickCount64();
            }

            bool stableLabel = this.distributeChecks && this.labels[fromIndex].stable;
            checkExistence = this.checkSchedule.due(currentTick, this.labels[fromIndex].lastCheckTick,
                this.labels[fromIndex].ready, this.isCheckGroup(fromIndex), stableLabel, this.stableInterval(fromIndex))
                && this.checkSchedule.begin(currentTick, periodic, this.labels[fromIndex].lastCheckTick);
            if (!checkExistence && this.labels[fromIndex].text == fromText && this.labels[fromIndex].tooltip == fromTooltip) {
                return;
            }
        }

        string objectName = this.getInfoLabelObjectName(fromObjectName);
        this.labels[fromIndex].removed = false;
        if (checkExistence) {
            this.labels[fromIndex].name = objectName;
            this.labels[fromIndex].stable = this.labels[fromIndex].ready;
        }

        bool create = checkExistence && DrawAuditBudget::find(0, objectName, periodic) < 0;
        bool initialize = create || !this.labels[fromIndex].ready;
        if (this.shareCheckTick && this.pendingCount < infoLabelCount) {
            if (initialize || this.labels[fromIndex].text != fromText || this.labels[fromIndex].tooltip != fromTooltip) {
                this.pending[this.pendingCount].capture(fromIndex, objectName, create, fromColor, fromFontSize,
                    fromText, fromX, fromY, fromTooltip, fromAnchor);
                this.pendingCount++;
            }

            return;
        }

        if (!initialize) {
            this.writeLabelText(fromIndex, objectName, fromText, fromTooltip, false);

            return;
        }

        DrawInfoLabelWrite request;
        request.capture(fromIndex, objectName, create, fromColor, fromFontSize, fromText,
            fromX, fromY, fromTooltip, fromAnchor);
        this.writeLabel(request);
    }

private:
    /**
     * 存在確認済みのラベルを反映し、失敗時は次回の全属性設定を要求する。
     */
    void writeLabel(const DrawInfoLabelWrite &fromWrite) {
        if (fromWrite.create) {
            this.invalidate(fromWrite.index);
            DrawLayerOrder::invalidate(frontInfo);
            if (!ObjectCreate(0, fromWrite.name, OBJ_LABEL, 0, 0, 0)) {
                return;
            }
        }

        bool initialize = !this.labels[fromWrite.index].ready;
        if (initialize) {
            if (!ObjectSetInteger(0, fromWrite.name, OBJPROP_CORNER, CORNER_RIGHT_UPPER)
                    || !ObjectSetInteger(0, fromWrite.name, OBJPROP_ANCHOR, fromWrite.anchor)
                    || !ObjectSetInteger(0, fromWrite.name, OBJPROP_COLOR, fromWrite.drawColor)
                    || !ObjectSetString(0, fromWrite.name, OBJPROP_FONT, this.fontFace)
                    || !ObjectSetInteger(0, fromWrite.name, OBJPROP_FONTSIZE, fromWrite.fontSize)
                    || !ObjectSetInteger(0, fromWrite.name, OBJPROP_XDISTANCE,
                        DrawZigZagElliotInfoLayout::getXDistance(this.infoRightDistance, fromWrite.left))
                    || !ObjectSetInteger(0, fromWrite.name, OBJPROP_YDISTANCE, fromWrite.top)) {
                return;
            }
        }

        this.writeLabelText(fromWrite.index, fromWrite.name, fromWrite.text, fromWrite.tooltip, initialize);
    }

    /**
     * 初期設定と通常の差分更新で文字と説明文を反映し、両方の成功後にだけ反映済みとする。
     */
    void writeLabelText(const int fromIndex, const string &fromName, const string &fromText,
            const string &fromTooltip, const bool fromInitialize) {
        this.labels[fromIndex].ready = false;
        if (fromInitialize || this.labels[fromIndex].text != fromText) {
            if (!ObjectSetString(0, fromName, OBJPROP_TEXT, fromText)) {
                return;
            }
        }

        if ((fromInitialize && fromTooltip != "") || this.labels[fromIndex].tooltip != fromTooltip) {
            if (!ObjectSetString(0, fromName, OBJPROP_TOOLTIP, fromTooltip)) {
                return;
            }
        }

        this.labels[fromIndex].text = fromText;
        this.labels[fromIndex].tooltip = fromTooltip;
        this.labels[fromIndex].ready = true;
    }

    /** 右上情報ラベルごとの反映状態と存在確認履歴。 */
    DrawInfoLabelState labels[infoLabelCount];

    /** 当日情報または時計の新規・復旧・変更ラベル。各ラベルは1回だけ指定される。 */
    DrawInfoLabelWrite pending[infoLabelCount];

    /** 反映待ちの件数。 */
    int pendingCount;

    /** 通常タイマーの定期確認だけを他の描画担当と分け合う。 */
    DrawLabelCheckSchedule checkSchedule;

    /** 情報欄の右余白。 */
    int infoRightDistance;

    /** 情報欄のフォント。 */
    string fontFace;

    /** 通常チャートでラベルの存在確認を分散する場合true。 */
    bool distributeChecks;

    /** 銘柄と時間足、高安、値幅を順に巡回する。 */
    int rateGroup;

    /** 通常チャートで一括確認中のみ時刻を共有し、書き込みを照合後まで保留する。 */
    bool shareCheckTick;

    /** 一括更新の開始時刻（ミリ秒）。 */
    ulong groupTick;

    /** 時刻、見出し、時差を順に巡回する。 */
    int clockGroup;

    /**
     * 初回の再確認を通過したラベルだけ、値の更新とは別の間隔で存在を確認する。
     * 削除通知・書込失敗・配置変更で未確認状態に戻った場合は適用しない。
     */
    ulong stableInterval(const int fromIndex) {
        switch (fromIndex) {
            case infoJst:
            case infoServer:
            case infoExecTime:
                return DrawLabelCheckSchedule::valueInterval(15000);
            case infoHigh:
            case infoLow:
            case infoDiff:
            case infoDiffJpy:
                return DrawLabelCheckSchedule::valueInterval(30000);
        }

        return DrawLabelCheckSchedule::fixedInterval(60000);
    }

    /**
     * 診断ラベルは待機時にも単独で更新するため、巡回対象から外して確認する。
     */
    bool isCheckGroup(const int fromIndex) {
        switch (fromIndex) {
            case infoExecTime:
                return true;
            case infoJst:
            case infoServer:
                return this.clockGroup <= 0;
            case infoJstTitle:
            case infoServerTitle:
                return this.clockGroup < 0 || this.clockGroup == 1;
            case infoServerOffset:
                return this.clockGroup < 0 || this.clockGroup == 2;
            case infoHigh:
            case infoHighTitle:
            case infoLow:
            case infoLowTitle:
                return this.rateGroup < 0 || this.rateGroup == 1;
            case infoDiff:
            case infoDiffTitle:
            case infoDiffJpy:
            case infoDiffJpyTitle:
                return this.rateGroup < 0 || this.rateGroup == 2;
        }

        return this.rateGroup <= 0;
    }

    /**
     * 各ラベルの反映履歴と確認時刻を初期化する。
     */
    void reset() {
        this.pendingCount = 0;
        this.shareCheckTick = false;
        this.groupTick = 0;
        this.rateGroup = -1;
        this.clockGroup = -1;
        for (int i = 0; i < infoLabelCount; i++) {
            this.labels[i].lastCheckTick = 0;
            this.labels[i].ready = false;
            this.labels[i].name = "";
            this.labels[i].stable = false;
            this.labels[i].removed = false;
            this.labels[i].text = "";
            this.labels[i].tooltip = "";
        }
    }

    /**
     * 全体描画の削除対象から除外する情報ラベル名を返す。
     *
     * @param fromObjectName 接頭辞を除いたラベル名
     * @return 専用の固定接頭辞を付けたオブジェクト名
     */
    string getInfoLabelObjectName(string fromObjectName) {
        return Constant::PREFIX_FIXED + "ZigZagElliotInfo" + fromObjectName;
    }
};

#endif // MSTNG_DRAW_INFO_LABELS_MQH

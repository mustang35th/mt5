//+------------------------------------------------------------------+
//|                                        DatabaseYearReadState.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_YEAR_READ_STATE_MQH
#define MSTNG_DATABASE_YEAR_READ_STATE_MQH

#include <Mstng\Database\DatabaseYear.mqh>
#include <Mstng\Database\DatabaseYearSearch.mqh>

/**
 * 単独の履歴画面で選択中のDB年と、新年の一致Runを再検索する期限を管理する。
 */
class DatabaseYearReadState {
public:
    /** 選択前は-1、従来の保存先は0。 */
    int selectedYear;

    /**
     * 初期化時は最初のタイマーから年を確認できるようにする。
     */
    void reset() {
        this.selectedYear = -1;
        this.nextYearCheck = 0;
    }

    /**
     * 空の場合だけ前のDBを探し、検索完了時に選択年を確定する。
     * 前年の読込失敗時は元の選択年を維持し、全件空の場合は最後に開けた年を選ぶ。
     */
    int nextAfterRead(DatabaseYearSearch &fromSearch, const int fromYear, const int fromCount,
            const string fromBaseFile, const bool fromCommon, string &fromPath) {
        if (fromCount == 0) {
            int nextYear = fromSearch.nextFile(fromBaseFile, fromCommon, fromPath);
            if (nextYear >= 0) {
                return nextYear;
            }
        }

        this.selectedYear = fromYear;

        return -1;
    }

    /**
     * 終了日時やRunを固定していない履歴だけ、最短1分間隔でサーバー年を再確認する。
     * 未保存の編集がある間は再確認期限を消費しない。
     */
    bool shouldReload(const int fromFirst, const long fromRun, const datetime fromEnd,
            const bool fromEditing = false) {
        if (fromFirst <= 0 || fromRun != 0 || fromEnd != 0 || fromEditing) {
            return false;
        }

        ulong now = GetTickCount64();
        if (now < this.nextYearCheck) {
            return false;
        }

        this.nextYearCheck = now + 60000;

        return DatabaseYear::resolve(TimeCurrent(), fromFirst) > this.selectedYear;
    }

private:
    /** 新年側の対象Runの再確認期限。 */
    ulong nextYearCheck;
};

#endif // MSTNG_DATABASE_YEAR_READ_STATE_MQH

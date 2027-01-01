//+------------------------------------------------------------------+
//|                                           DatabaseYearSearch.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_YEAR_SEARCH_MQH
#define MSTNG_DATABASE_YEAR_SEARCH_MQH

#include <Mstng\Database\DatabaseYear.mqh>

/**
 * 履歴は最新の一致Runを1件選択する。Run IDを明示したときは1ファイルに限定する。
 */
class DatabaseYearSearch {
public:
    /**
     * 終了は排他。指定Runは開始日、指定がなければ終端の属する年に固定する。
     */
    void initialize(const int fromFirst, const datetime fromStart, const datetime fromEnd,
            const long fromRun, const int fromPinned, const datetime fromNow) {
        this.first = fromFirst;
        this.lower = 0;
        if (fromStart > 0) {
            this.lower = DatabaseYear::resolve(fromStart, fromFirst);
        }

        if (fromEnd > 0) {
            this.cursor = DatabaseYear::resolveEnd(fromEnd, fromFirst, true);
        } else {
            this.cursor = DatabaseYear::resolve(fromNow, fromFirst);
        }

        if (fromRun > 0) {
            if (fromPinned >= 0) {
                this.cursor = fromPinned;
            } else if (fromStart > 0) {
                this.cursor = this.lower;
            }

            this.lower = this.cursor;
        }
    }

    /**
     * 直下の旧DBは最後に一度だけ検索する。
     */
    int next() {
        int result = this.cursor;
        if (result < this.lower || result < 0) {
            return -1;
        }

        if (result == 0) {
            this.cursor = -1;
        } else if (result == this.first) {
            this.cursor = 0;
        } else {
            this.cursor--;
        }

        return result;
    }

    /**
     * 年別検索では存在するファイルだけを返す。固定DBのエラーは従来どおりReaderへ委ねる。
     */
    int nextFile(const string fromBaseFile, const bool fromCommon, string &fromPath) {
        for (int year = this.next(); year >= 0; year = this.next()) {
            fromPath = DatabaseYear::path(fromBaseFile, year);
            if (this.first == 0 || DatabaseYear::exists(fromPath, fromCommon)) {
                return year;
            }
        }

        return -1;
    }

private:
    /** 分割開始年。 */
    int first;

    /** 最古の対象年。 */
    int lower;

    /** 次の対象年。 */
    int cursor;
};

#endif // MSTNG_DATABASE_YEAR_SEARCH_MQH

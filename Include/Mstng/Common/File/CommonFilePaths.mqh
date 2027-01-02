//+------------------------------------------------------------------+
//|                                              CommonFilePaths.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_COMMON_FILE_PATHS_MQH
#define MSTNG_COMMON_FILE_PATHS_MQH

/** 検証用の相対パス。ファイル名をそのまま連結できるよう末尾に区切りを付ける。 */
#define MSTNG_PROBE_ROOT "ElliotAsOfProbe\\"
#define MSTNG_PROBE_SNAPSHOT MSTNG_PROBE_ROOT "Snapshot\\"
#define MSTNG_TEMP_ROOT "Temp"
#define MSTNG_SMOKE_DIRECTORY MSTNG_TEMP_ROOT "\\SmokeTest"
#define MSTNG_SMOKE_FOLDER MSTNG_SMOKE_DIRECTORY "\\"
#define MSTNG_PILOT_DIRECTORY MSTNG_TEMP_ROOT "\\Pilot"
#define MSTNG_BUILD_DIRECTORY MSTNG_TEMP_ROOT "\\Build"
#define MSTNG_VERIFICATION_DIRECTORY MSTNG_TEMP_ROOT "\\Verification"

/**
 * 検証用ファイルの出力先を管理する。
 */
class CommonFilePaths {
public:
    /**
     * SQLiteのオープン前に検証用フォルダを作成する。
     */
    static void prepareSmoke(const bool fromCommon) {
        prepareDirectory(MSTNG_SMOKE_DIRECTORY, fromCommon);
    }

    /**
     * スモークテスト専用フォルダ直下の指定接頭辞のファイルだけを許可する。
     */
    static bool isSmokeFile(const string fromFile, const string fromPrefix) {
        if (StringFind(fromFile, MSTNG_SMOKE_FOLDER) != 0 || fromPrefix == "") {
            return false;
        }

        string name = StringSubstr(fromFile, StringLen(MSTNG_SMOKE_FOLDER));

        return StringFind(name, fromPrefix) == 0
            && StringFind(name, "\\") < 0 && StringFind(name, "/") < 0;
    }

    /**
     * 年別分割しない検証専用DBの書込先を用意する。
     */
    static void prepareVerification(const bool fromCommon) {
        prepareDirectory(MSTNG_VERIFICATION_DIRECTORY, fromCommon);
    }

    /**
     * 年別フォルダを使用しない場合に、検証用プリセットの出力先だけを準備する。
     */
    static void prepareStrength(const string fromFile, const bool fromCommon) {
        string file = fromFile;
        StringReplace(file, "/", "\\");
        if (StringFind(file, MSTNG_PILOT_DIRECTORY "\\") == 0) {
            prepareDirectory(MSTNG_PILOT_DIRECTORY, fromCommon);
        } else if (StringFind(file, MSTNG_BUILD_DIRECTORY "\\") == 0) {
            prepareDirectory(MSTNG_BUILD_DIRECTORY, fromCommon);
        } else if (StringFind(file, MSTNG_VERIFICATION_DIRECTORY "\\") == 0) {
            prepareVerification(fromCommon);
        }
    }

private:
    /**
     * 出力先を親から順に準備する。書き込み可否は各ファイルを開く際に検査する。
     */
    static void prepareDirectory(const string fromDirectory, const bool fromCommon) {
        int flags = 0;
        if (fromCommon) {
            flags = FILE_COMMON;
        }

        FolderCreate(MSTNG_TEMP_ROOT, flags);
        FolderCreate(fromDirectory, flags);
    }
};

#endif

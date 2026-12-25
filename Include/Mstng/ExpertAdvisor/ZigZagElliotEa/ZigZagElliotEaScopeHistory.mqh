//+------------------------------------------------------------------+
//|                                   ZigZagElliotEaScopeHistory.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_EA_SCOPE_HISTORY_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_EA_SCOPE_HISTORY_MQH

#include <Mstng\Util\Util.mqh>
#include <MstngEaCommon\Runtime\EaTextUtil.mqh>

/**
 * 同じ端末・口座・チャートで最後に起動した監視銘柄と、保護継続中の銘柄を記録する。
 * 取引の有無は保存せず、起動時に口座・取引DBで改めて確認する。
 */
class ZigZagElliotEaScopeHistory {
public:
    /**
     * 初回は空で開始する。読込失敗や途中で切れた記録を空の履歴として扱わない。
     */
    bool load(string &fromSymbols[]) {
        ArrayFree(fromSymbols);
        this.path = "";
        if (Util::isStrategyTester()) {
            return true;
        }

        string server = AccountInfoString(ACCOUNT_SERVER);
        long login = AccountInfoInteger(ACCOUNT_LOGIN);
        long chart = ChartID();
        if (server == "" || login <= 0 || chart == 0) {
            return false;
        }

        string key = EaTextUtil::hash(server + "|" + IntegerToString(login) + "|" + IntegerToString(chart));
        if (key == "") {
            return false;
        }

        FolderCreate("ZigZagElliotEa");
        FolderCreate("ZigZagElliotEa\\Scope");
        this.path = "ZigZagElliotEa\\Scope\\" + key + ".txt";
        ResetLastError();
        if (!FileIsExist(this.path)) {
            int error = GetLastError();

            return error == 0 || error == ERR_FILE_NOT_EXIST;
        }

        string names = this.readNames(this.path);
        if (names == "") {
            return false;
        }

        return StringSplit(names, '|', fromSymbols) > 0;
    }

    /**
     * 起動成功後と保護完了時だけ更新する。書込失敗時には前回の記録を残す。
     */
    bool save(const string fromNames) {
        if (Util::isStrategyTester()) {
            return true;
        }

        string signature = this.signature(fromNames);
        if (this.path == "" || fromNames == "" || signature == "") {
            return false;
        }

        string temporary = this.path + ".tmp";
        int handle = FileOpen(temporary, FILE_WRITE | FILE_TXT | FILE_UNICODE);
        if (handle == INVALID_HANDLE) {
            return false;
        }

        string text = signature + "\r\n" + fromNames;
        ResetLastError();
        uint written = FileWriteString(handle, text);
        FileFlush(handle);
        FileClose(handle);
        if (written == 0 || GetLastError() != 0 || this.readNames(temporary) != fromNames
                || !FileMove(temporary, 0, this.path, FILE_REWRITE)) {
            FileDelete(temporary);
            return false;
        }

        return true;
    }

private:
    /** 起動時に確定した端末ローカルの保存先。 */
    string path;

    /**
     * 保存済みの記録と置換前の一時ファイルを同じ条件で検証する。
     */
    string readNames(const string fromPath) const {
        int handle = FileOpen(fromPath, FILE_READ | FILE_TXT | FILE_UNICODE);
        if (handle == INVALID_HANDLE) {
            return "";
        }

        string signature = FileReadString(handle);
        string names = FileReadString(handle);
        bool complete = FileTell(handle) == FileSize(handle);
        FileClose(handle);

        if (!complete || signature == "" || names == "" || signature != this.signature(names)) {
            return "";
        }

        return names;
    }

    /**
     * 別口座のファイルや欠損した銘柄列の誤読を検出する。
     */
    string signature(const string fromNames) const {
        return EaTextUtil::hash(this.path + "|" + fromNames);
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_EA_SCOPE_HISTORY_MQH

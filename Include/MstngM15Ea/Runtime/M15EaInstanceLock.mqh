//+------------------------------------------------------------------+
//|                                            M15EaInstanceLock.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM15EA_RUNTIME_INSTANCELOCK_MQH
#define MSTNGM15EA_RUNTIME_INSTANCELOCK_MQH

#include <MstngEaCommon\Runtime\EaTextUtil.mqh>

/**
 * DB障害中も二重管理を防ぐCommonファイルの排他ハンドル。
 * ファイルの存在ではなく共有なしで開いたOSハンドルを正本とする。
 */
class M15EaInstanceLock {
public:
    /**
     * 未取得状態で初期化する。
     */
    M15EaInstanceLock() {
        this.handle = INVALID_HANDLE;
    }

    /**
     * 終了時にハンドルを解放する。残った空ファイルは削除しない。
     */
    ~M15EaInstanceLock() {
        this.release();
    }

    /**
     * 同一口座・シンボル・Magicの管理権を排他的に取得する。
     */
    bool acquire(const string fromScope) {
        if (this.isHeld()) {
            return false;
        }

        string scopeHash = EaTextUtil::hash(fromScope);
        if (StringLen(scopeHash) != 64) {
            return false;
        }

        FolderCreate("MstngM15Ea", FILE_COMMON);
        FolderCreate("MstngM15Ea\\Locks", FILE_COMMON);
        this.handle = FileOpen("MstngM15Ea\\Locks\\" + scopeHash + ".lock",
            FILE_BIN | FILE_READ | FILE_WRITE | FILE_COMMON);

        return this.isHeld();
    }

    /**
     * 排他ハンドルを保持しているか返す。
     */
    bool isHeld() const {
        return this.handle != INVALID_HANDLE;
    }

    /**
     * 排他ハンドルだけを解放する。
     */
    void release() {
        if (this.isHeld()) {
            FileClose(this.handle);
            this.handle = INVALID_HANDLE;
        }
    }

private:
    /** 稼働中保持する共有なしファイルハンドル。 */
    int handle;
};

#endif

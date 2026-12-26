//+------------------------------------------------------------------+
//|                                      DrawObjectAuditSettings.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_OBJECT_AUDIT_SETTINGS_MQH
#define MSTNG_DRAW_OBJECT_AUDIT_SETTINGS_MQH

/** 波動・ZigZagの合計、または各巡回に使う時間の目安（マイクロ秒）。 */
const ulong drawAuditBudgetUs = 5000;

/** 単発の定期確認で予算を縮小する時間（マイクロ秒）。 */
const ulong drawAuditCostlyUs = 1000;

/** 同期照会が重い間の定期確認の合計予算（マイクロ秒）。 */
const ulong drawAuditReducedUs = 2000;

/** 最後の重い照会から通常予算へ戻すまでの時間（マイクロ秒）。 */
const ulong drawAuditCooldownUs = 5000000;

/** 共有上限で延期した担当が確認を再開するまでの時間（ミリ秒）。 */
const ulong drawAuditDeferredRetryMs = 3000;

/** 同じ価格帯の節目線を再確認する間隔（マイクロ秒）。 */
const ulong drawAuditRoundIntervalUs = 1000000;

/** 節目線の巡回1回で確認する本数。 */
const int drawAuditRoundChecks = 2;

/** 確定足で通常ENTRY線がなかった結果を再利用する時間（ミリ秒）。 */
const ulong drawAuditEntryReuseMs = 1000;

/** 安定時の波動パネルのボタン確認に加える時間（ミリ秒）。 */
const int drawAuditPanelButtonMs = 5000;

/** 安定時の波動パネルの見出し確認に加える時間（ミリ秒）。 */
const int drawAuditPanelHeaderMs = 10000;

/** 安定時の波動パネルの文字・表の確認に加える時間（ミリ秒）。 */
const int drawAuditPanelLabelMs = 25000;

/** 同時確認時に先行するZigZag線の持ち時間（マイクロ秒）。 */
const ulong drawAuditLineBudgetUs = 2500;

/** 波動・ZigZagの次の組を確認する間隔（ミリ秒）。 */
const ulong drawAuditWaveSlotMs = 5000;

/** 波動と線を同時に確認する場合の巡回間隔（ミリ秒）。 */
const ulong drawAuditPairedSlotMs = 7500;

/** 多数の波動と線を同時表示したときの巡回間隔（ミリ秒）。 */
const ulong drawAuditLargeWaveSlotMs = 10000;

/** 削除通知のある静止時に波動・線の次の組を確認する間隔（ミリ秒）。 */
const ulong drawAuditQuietWaveSlotMs = 20000;

/** 削除通知が有効で分析・画面とも変化がないときの波動・線の確認間隔（ミリ秒）。 */
const ulong drawAuditIdleWaveSlotMs = 30000;

/** 削除通知のある静止時にパネルのボタン確認へ加える時間（ミリ秒）。 */
const int drawAuditQuietPanelButtonMs = 15000;

/** 削除通知のある静止時にパネルの見出し確認へ加える時間（ミリ秒）。 */
const int drawAuditQuietPanelHeaderMs = 30000;

/** 削除通知のある静止時にパネルの文字確認へ加える時間（ミリ秒）。 */
const int drawAuditQuietPanelLabelMs = 90000;

/** 波動とZigZag線の合計確認数。先行する線は半数まで使用する。 */
const int drawAuditPairChecks = 24;

/** 表示中の保存マーカーのうち優先する直近件数。 */
const int drawAuditRecentCount = 12;

/** 直近マーカーと状態表示の確認間隔（ミリ秒）。 */
const ulong drawAuditRecentMs = 10000;

/** 削除通知が有効な場合の直近マーカー・状態表示の補完確認間隔（ミリ秒）。 */
const ulong drawAuditNotifiedRecentMs = 30000;

/** 選択中のマーカーと状態表示を連続して確認できた後の補完間隔（ミリ秒）。 */
const ulong drawAuditSelectedMs = 60000;

/** 削除通知が有効で直近マーカーを連続して確認できた後の補完間隔（ミリ秒）。 */
const ulong drawAuditStableRecentMs = 120000;

/** 削除通知が有効な場合の過去マーカーの補完確認間隔（ミリ秒）。 */
const ulong drawAuditNotifiedHistoryMs = 90000;

/** 削除通知が有効で過去マーカーを一度確認できた後の補完間隔（ミリ秒）。 */
const ulong drawAuditStableHistoryMs = 180000;

/** 表示数が多く、削除通知と初回確認が有効な過去マーカーの2回目の確認間隔（ミリ秒）。 */
const ulong drawAuditLargeStableHistoryMs = 300000;

/** 削除通知が有効な過去マーカーを長い確認間隔に切り替える連続成功回数。 */
const int drawAuditLongHistoryChecks = 2;

/** 欠落のない過去マーカーの補完確認間隔（ミリ秒）。 */
const ulong drawAuditLongHistoryMs = 600000;

/** 長い間隔でも欠落しなかった過去マーカーを最長間隔に切り替える連続成功回数。 */
const int drawAuditMaxHistoryChecks = 3;

/** 削除通知の取りこぼしに備えた過去マーカーの最長の補完確認間隔（ミリ秒）。 */
const ulong drawAuditMaxHistoryMs = 900000;

/** 過去マーカーの確認間隔（ミリ秒）。 */
const ulong drawAuditHistoryMs = 60000;

/** 通常の過去確認間隔を使う要素数の上限。 */
const int drawAuditHistoryThreshold = 128;

/** 上限を超えた場合の過去確認間隔（ミリ秒）。 */
const ulong drawAuditLargeHistoryMs = 45000;

/** 保存観測の巡回1回で行う存在確認の上限。 */
const int drawAuditMarkerChecks = 8;

/** 重い巡回の直後に次の照会を控える時間（ミリ秒）。 */
const ulong drawAuditSlowPauseMs = 5000;

/** 予算超過後に照会件数を抑える期間（ミリ秒）。 */
const ulong drawAuditRecoveryMs = 20000;

/** 過負荷時に過去の目印を再確認する間隔（ミリ秒）。 */
const ulong drawAuditSlowHistoryMs = 60000;

/** 分散確認の最小間隔（ミリ秒）。 */
const ulong drawAuditMinimumMs = 1000;

/** チャート別の休止枠でも確認を再開する経過時間（ミリ秒）。 */
const ulong drawAuditResumeMs = 2500;

/** 通常巡回で全件を対象にする要素数の上限。 */
const int drawAuditNormalThreshold = 32;

/** 通常巡回で対象を分ける組数。 */
const int drawAuditNormalGroups = 12;

/** 通常の存在確認の基本間隔（ミリ秒）。 */
const int drawAuditNormalMs = 5000;

/** 通常の存在確認をずらす段階数。 */
const int drawAuditNormalSlots = 16;

/** 通常の存在確認を1段階ずらす時間（ミリ秒）。 */
const int drawAuditNormalStepMs = 125;

#endif // MSTNG_DRAW_OBJECT_AUDIT_SETTINGS_MQH

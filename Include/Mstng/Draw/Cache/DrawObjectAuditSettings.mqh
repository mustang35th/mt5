//+------------------------------------------------------------------+
//|                                      DrawObjectAuditSettings.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_OBJECT_AUDIT_SETTINGS_MQH
#define MSTNG_DRAW_OBJECT_AUDIT_SETTINGS_MQH

/** 削除通知の購読状態を再確認する間隔（ミリ秒）。 */
const ulong drawAuditSubscriptionMs = 60000;

/** 波動・ZigZagの合計、または各巡回に使う時間の目安（マイクロ秒）。 */
const ulong drawAuditBudgetUs = 5000;

/** 直近の描画命令が集中したときに定期確認を後回しにする件数。 */
const ulong drawAuditWriteBurst = 32;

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

/** 背面で確定足の通常ENTRY線の照合結果を再利用する上限（ミリ秒）。 */
const ulong drawAuditEntryBackgroundMs = 15000;

/** 削除通知を利用できる背面の安定した表示を確認する最短間隔（ミリ秒）。 */
const ulong drawAuditStableBackgroundMs = 60000;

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

/** 削除通知のある背面・最小化チャートで静止中の波動・線を確認する間隔（ミリ秒）。 */
const ulong drawAuditBackgroundWaveSlotMs = 90000;

/** 削除通知のある静止時にパネルのボタン確認へ加える時間（ミリ秒）。 */
const int drawAuditQuietPanelButtonMs = 15000;

/** 削除通知のある静止時にパネルの見出し確認へ加える時間（ミリ秒）。 */
const int drawAuditQuietPanelHeaderMs = 30000;

/** 削除通知のある静止時にパネルの文字確認へ加える時間（ミリ秒）。 */
const int drawAuditQuietPanelLabelMs = 90000;

/** 波動とZigZag線の合計確認数。先行する線は半数まで使用する。 */
const int drawAuditPairChecks = 24;

/** 安定した背面チャートで線・波動それぞれが一度に行う定期確認の上限。 */
const int drawAuditBackgroundChecks = 4;

/** 削除通知を受信できる背面のZigZag線は、静止判定前も定期照合を分割する。 */
const int drawAuditBackgroundLineChecks = 2;

/** 背面の安定したZigZag線を再確認する組の間隔（ミリ秒）。 */
const ulong drawAuditBackgroundLineSlotMs = 120000;

/** 保存観測の状態欄の確認間隔（ミリ秒）。 */
const ulong drawAuditStatusMs = 10000;

/** 削除通知が有効な場合の保存観測の状態欄の補完確認間隔（ミリ秒）。 */
const ulong drawAuditNotifiedStatusMs = 30000;

/** 保存観測の状態欄を連続して確認できた後の補完間隔（ミリ秒）。 */
const ulong drawAuditStableStatusMs = 180000;

/** 背面で削除通知が有効な安定した保存観測状態欄の確認間隔（ミリ秒）。 */
const ulong drawAuditBackgroundStatusMs = 300000;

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

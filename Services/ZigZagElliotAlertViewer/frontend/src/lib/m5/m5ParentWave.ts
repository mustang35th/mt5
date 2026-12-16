/** Saved same-timeframe parent spans. Never reconstruct from current prices. */
import type { M5TimeFrame } from "../../api/m5Types";
import { m5StoredServerTime } from "./m5CaptureQuality";
import { m5Number } from "./m5TimeFrame";

export interface M5ParentWaveSnapshot {
  parent_info_status?: string | null;
  parent_wave_index?: number | null;
  parent_wave_label?: string | null;
  parent_is_uptrend?: number | null;
  parent_pips_diff?: number | null;
  parent_ratio_status?: string | null;
  parent_ratio_type?: string | null;
  parent_ratio?: number | null;
  parent_start_time?: number | null;
  parent_end_time?: number | null;
  parent_start_rate?: number | null;
  parent_end_rate?: number | null;
}

export const parentWaveExplanation = "同じ時間足で副次波を含む親波の保存値です。上位足ではありません。\n値幅は親起点から観測時点の終点まで。形成中は最終値幅ではありません。\n—：副次波なし／未記録：旧データ／取得不可：親区間不足。";

function missing(row: M5TimeFrame): string | null {
  if (row.parent_info_status == null) return "未記録";
  if (row.parent_info_status === "NOT_APPLICABLE") return "—";
  if (row.parent_info_status !== "AVAILABLE") return "取得不可";
  return null;
}

export function m5ParentWaveLabel(row: M5TimeFrame): string {
  const unavailable = missing(row);
  if (unavailable !== null) return unavailable;
  const direction = row.parent_is_uptrend === 1 ? "▲" : row.parent_is_uptrend === 0 ? "▼" : "";
  return direction + (row.parent_wave_label || "未記録");
}

export function m5ParentRatio(row: M5TimeFrame): string {
  const unavailable = missing(row);
  if (unavailable !== null) return unavailable;
  if (row.parent_ratio_status === "NOT_APPLICABLE") return "対象外";
  if (row.parent_ratio_status !== "AVAILABLE" || !["F", "FE"].includes(row.parent_ratio_type ?? "")
      || typeof row.parent_ratio !== "number" || !Number.isFinite(row.parent_ratio)) return "算出不可";
  return `${row.parent_ratio_type} ${m5Number(row.parent_ratio, 1, "%")}`;
}

export function m5ParentPips(row: M5TimeFrame): string {
  return missing(row) ?? m5Number(row.parent_pips_diff, 1, " pips");
}

export function m5ParentTime(row: M5TimeFrame, end = false): string {
  const value = end ? row.parent_end_time : row.parent_start_time;
  return missing(row) ?? m5StoredServerTime(typeof value === "number" && value > 0 ? value : null);
}

export function m5ParentPrice(row: M5TimeFrame, end = false): string {
  return missing(row) ?? m5Number(end ? row.parent_end_rate : row.parent_start_rate, 5);
}

export function m5ParentTooltip(row: M5TimeFrame): string {
  return `${parentWaveExplanation}\n親波 ${m5ParentWaveLabel(row)} / ${m5ParentRatio(row)} / ${m5ParentPips(row)}\n起点 SRV ${m5ParentTime(row)} / ${m5ParentPrice(row)}\n終点 SRV ${m5ParentTime(row, true)} / ${m5ParentPrice(row, true)}`;
}

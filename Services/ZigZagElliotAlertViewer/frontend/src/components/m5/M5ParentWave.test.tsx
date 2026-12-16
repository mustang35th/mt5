import { cleanup, fireEvent, render, screen, within } from "@testing-library/react";
import { afterEach, expect, it, vi } from "vitest";
import type { M5TimeFrame } from "../../api/m5Types";
import { M5_TIME_FRAMES } from "../../lib/m5/m5TimeFrame";
import { m5ParentPips, m5ParentRatio, m5ParentWaveLabel } from "../../lib/m5/m5ParentWave";
import { M5TimeFrameComparison } from "./M5TimeFrameComparison";
import { M5TimeFrameSnapshotGrid } from "./M5TimeFrameSnapshotGrid";

const parent: M5TimeFrame = {
  latest_elliot_label: "3", latest_sub_elliot_label: "iii", latest_point_pips_diff: 7.2,
  parent_info_status: "AVAILABLE", parent_wave_index: 3, parent_wave_label: "3",
  parent_is_uptrend: 1, parent_pips_diff: 120.5, parent_ratio_type: "FE", parent_ratio: 145.2,
  parent_ratio_status: "AVAILABLE", parent_start_time: 1700000000, parent_end_time: 1700003600,
  parent_start_rate: 150, parent_end_rate: 151.205,
};
afterEach(() => { cleanup(); localStorage.clear(); });

it("distinguishes old data, no subwave, unavailable span/reference and recorded zero", () => {
  expect(m5ParentWaveLabel({})).toBe("未記録");
  expect(m5ParentWaveLabel({ parent_info_status: "NOT_APPLICABLE" })).toBe("—");
  expect(m5ParentPips({ parent_info_status: "UNAVAILABLE" })).toBe("取得不可");
  expect(m5ParentRatio({ ...parent, parent_ratio_status: "UNAVAILABLE", parent_ratio: null })).toBe("算出不可");
  expect(m5ParentPips({ ...parent, parent_pips_diff: 0 })).toBe("0.0 pips");
  expect(m5ParentRatio({ ...parent, parent_ratio: 0, parent_ratio_type: "F" })).toBe("F 0.0%");
  expect(m5ParentRatio({ ...parent, parent_wave_index: 1, parent_ratio_status: "NOT_APPLICABLE" })).toBe("対象外");
  expect(m5ParentWaveLabel({ ...parent, parent_is_uptrend: 0 })).toBe("▼3");
});

it("shows identical saved parent values in normal and full-screen views with endpoint details", () => {
  const rows = M5_TIME_FRAMES.map(({ id, label }, order) => ({ ...parent, time_frame: id, time_frame_text: label, time_frame_order: order }));
  rows[0] = { ...rows[0], parent_info_status: null };
  rows[1] = { ...rows[1], parent_info_status: "NOT_APPLICABLE" };
  const normal = render(<M5TimeFrameComparison timeFrames={rows} />);
  let table = screen.getByRole("table");
  expect(within(table).getAllByText("120.5 pips")).toHaveLength(5);
  expect(within(table).getAllByText("FE 145.2%")).toHaveLength(5);
  fireEvent.click(screen.getByRole("button", { name: "親波" }));
  expect(screen.getAllByText("151.20500")).toHaveLength(5);
  normal.unmount();
  render(<M5TimeFrameSnapshotGrid timeFrames={rows} expanded onExpandedChange={vi.fn()} scrollPosition={{ current: { left: 0, top: 0 } }} />);
  table = screen.getByRole("table");
  expect(within(table).getAllByText("120.5 pips")).toHaveLength(5);
  expect(within(table).getAllByText("FE 145.2%")).toHaveLength(5);
  expect(within(table).getAllByText("151.20500")).toHaveLength(5);
  expect(within(table).getAllByText("7.2 pips")).toHaveLength(7);
  expect(within(table).getAllByText("▲3")[0].parentElement).toHaveClass("m5-buy");
  expect(table.textContent).not.toContain("NaN");
});

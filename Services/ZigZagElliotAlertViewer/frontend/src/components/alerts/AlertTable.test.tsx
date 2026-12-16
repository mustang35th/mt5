import { fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";
import type { AlertAnalysisTimeFrame, AlertListItem } from "../../api/types";
import {
  GRID_DENSITY_STORAGE_KEY,
  GRID_LAYOUT_STORAGE_KEY,
  writeGridColumnLayout,
} from "../../lib/preferences/gridPreferences";
import {
  AlertTable,
  GRID_PINNED_LEFT_COLUMN_IDS,
  GRID_PINNED_RIGHT_COLUMN_IDS,
} from "./AlertTable";

function alertWithAlignment(id: number, aligned: boolean | null): AlertListItem {
  return {
    id,
    run_id: 3,
    source_mode: "LIVE",
    jst_time_text: "2026.07.31 01:00:00",
    server_time_text: "2026.07.30 19:00:00",
    symbol_name: "AUDUSD",
    is_gmo_target: id !== 2,
    time_frame_text: "H1",
    strategy: "MTF_3in3",
    side: "BUY",
    ...(id === 1 ? {
      is_ema200_available: true,
      is_ema200_buy: true,
      is_ema200_sell: false,
      mn1_is_ema200_available: true,
      mn1_is_ema200_buy: false,
      mn1_is_ema200_sell: false,
      w1_is_ema200_available: true,
      w1_is_ema200_buy: false,
      w1_is_ema200_sell: true,
      d1_is_ema200_available: true,
      d1_is_ema200_buy: false,
      d1_is_ema200_sell: true,
      h4_is_ema200_available: true,
      h4_is_ema200_buy: false,
      h4_is_ema200_sell: false,
      h1_is_ema200_available: true,
      h1_is_ema200_buy: true,
      h1_is_ema200_sell: false,
    } : id === 2 ? {
      is_ema200_available: true,
      is_ema200_buy: false,
      is_ema200_sell: true,
    } : {}),
    signal_count: 1,
    entry_count: 1,
    is_entry: true,
    entry_result: "ENTRY",
    current_elliot_label: "3-3-1",
    risk_pips: 50,
    spread_pips: 1.2,
    h1_structure_rank: "S",
    is_h1_structure_late: false,
    alert_title: "test <img onerror=alert(1)>",
    mn1_side: "BUY",
    w1_side: "BUY",
    d1_side: "BUY",
    h4_side: "BUY",
    h1_side: "BUY",
    is_w1_aligned: aligned,
    w1_confirmation_mode: id === 3 ? "OFF" : "DIRECTION_OR_EMA200",
    w1_confirmation_state: id === 1 ? "STRONG" : id === 2 ? "EMA_CONFLICT" : "NOT_EVALUATED",
    is_w1_confirmation_available: id !== 3,
    is_w1_confirmation_valid: id !== 3,
    is_w1_direction_matched: id === 1 || id === 2,
    w1_ema200_direction: id === 1 ? "BUY" : id === 2 ? "SELL" : "NONE",
    is_w1_ema200_matched: id === 1,
    is_w1_confirmation_passed: id === 1 || id === 2,
    is_w1_confirmation_legacy: id === 3,
    h1_direction_alignment_mode: id === 1
      ? "W1_TO_H1_WITH_MN1_OR_EMA200_REQUIRED"
      : id === 2
        ? "MN1_TO_H1_OBSERVE"
        : "D1_TO_H1",
    h1_direction_alignment_state: id === 1
      ? "EMA200_FALLBACK_BUY"
      : id === 2
        ? "MN1_MISMATCH"
        : "NOT_EVALUATED",
    is_h1_direction_alignment_available: id !== 3,
    is_h1_direction_alignment_valid: id !== 3,
    h1_direction_alignment_direction: id === 3 ? "NONE" : "BUY",
    is_h1_mn1_direction_matched: false,
    is_h1_w1_direction_matched: id === 1 || id === 2,
    is_h1_direction_alignment_passed: id === 1,
    is_h1_direction_alignment_legacy: id === 3,
  };
}

describe("AlertTable", () => {
  beforeEach(() => {
    localStorage.clear();
  });

  it("renders compact W1 confirmation states and escapes DB text", async () => {
    const onOpenComparison = vi.fn();
    const onOpenDetail = vi.fn();
    const onSort = vi.fn();
    const view = render(
      <AlertTable
        items={[
          { ...alertWithAlignment(1, true), is_entry_evaluated: true,
            is_currency_strength_available: true, base_currency: "AUD", quote_currency: "USD",
            base_long_medium_rank: 1, quote_long_medium_rank: 6,
            base_medium_short_rank: 2, quote_medium_short_rank: 7,
            long_medium_rank_difference: 5, medium_short_rank_difference: 5,
            close_ema200_diff_pips: 33.99868384499127, max_close_ema200_diff_pips: 25 },
          alertWithAlignment(2, false), alertWithAlignment(3, null),
        ]}
        loading={false}
        highlightedIds={new Set([2])}
        sort="jst_time"
        order="desc"
        onSort={onSort}
        onOpenComparison={onOpenComparison}
        onOpenDetail={onOpenDetail}
      />,
    );
    expect(await screen.findByText("両方一致")).toBeInTheDocument();
    expect(screen.getByText("方向一致・EMA逆")).toBeInTheDocument();
    expect(screen.getAllByText("Legacy / 未記録")).toHaveLength(2);
    expect(screen.getAllByText("OR")).toHaveLength(2);
    expect(screen.getByText("EMA200補完BUY")).toHaveClass("good");
    expect(screen.getByText("W1～H1一致＋MN1またはW1 EMA200・必須"))
      .toBeInTheDocument();
    expect(screen.getByRole("columnheader", { name: "H1方向ルール" })).toBeInTheDocument();
    expect(screen.getByText("STRONG / EMA BUY")).toBeInTheDocument();
    expect(screen.getByText("EMA_CONFLICT / EMA SELL")).toBeInTheDocument();
    expect(screen.getByText("方向 不明 / EMA NONE")).toBeInTheDocument();
    expect(view.container.querySelectorAll(".w1-confirmation-badges-compact")).toHaveLength(3);
    const confirmationHeader = screen.getByRole("columnheader", { name: "W1確認" });
    fireEvent.click(within(confirmationHeader).getByRole("button", { name: "W1確認" }));
    expect(onSort).toHaveBeenCalledWith("w1_confirmation_state");
    const sideHeader = screen.getByRole("columnheader", { name: "方向" });
    fireEvent.click(within(sideHeader).getByRole("button", { name: "方向" }));
    expect(onSort).toHaveBeenLastCalledWith("side");
    expect(screen.getAllByText("LIVE")).toHaveLength(3);
    expect(screen.getAllByLabelText("アラート方向 BUY")).toHaveLength(3);
    const firstRow = view.container.querySelector<HTMLElement>('.ag-row[row-id="1"]');
    const secondRow = view.container.querySelector<HTMLElement>('.ag-row[row-id="2"]');
    const thirdRow = view.container.querySelector<HTMLElement>('.ag-row[row-id="3"]');
    expect(firstRow).not.toBeNull();
    expect(secondRow).not.toBeNull();
    expect(thirdRow).not.toBeNull();
    expect(within(firstRow?.querySelector('.ag-cell[col-id="side"]') as HTMLElement)
      .getByLabelText("EMA200判定 BUY")).toHaveTextContent("EMA200 ↑ BUY");
    expect(within(secondRow?.querySelector('.ag-cell[col-id="side"]') as HTMLElement)
      .getByLabelText("EMA200判定 SELL")).toHaveTextContent("EMA200 ↓ SELL");
    expect(within(thirdRow?.querySelector('.ag-cell[col-id="side"]') as HTMLElement)
      .getByLabelText("EMA200判定 記録なし")).toHaveTextContent("EMA200 記録なし");
    expect(screen.getAllByLabelText("GMO取引 対象")).toHaveLength(2);
    expect(screen.queryByLabelText("GMO取引 対象外")).not.toBeInTheDocument();
    expect(screen.getAllByText("test <img onerror=alert(1)>")).toHaveLength(3);
    expect(document.querySelector("img")).toBeNull();
    expect(screen.getByRole("columnheader", { name: "時間足" })).toBeInTheDocument();
    expect(screen.getByRole("columnheader", { name: "EMA200距離" })).toBeInTheDocument();
    expect(screen.getByRole("columnheader", { name: "値動き" })).toBeInTheDocument();
    expect(screen.getByRole("columnheader", { name: "通貨強弱" })).toBeInTheDocument();
    const strengthCell = firstRow?.querySelector('.ag-cell[col-id="currency_strength"]');
    expect(strengthCell).toHaveTextContent("BUY一致");
    expect(strengthCell).toHaveTextContent("長中期");
    expect(strengthCell).toHaveTextContent("中短期");
    expect(strengthCell).toHaveTextContent("差+5");
    expect(secondRow?.querySelector('.ag-cell[col-id="currency_strength"]')).toHaveTextContent("未記録");
    expect(firstRow?.querySelector('.ag-cell[col-id="ema200_distance"]')).toHaveTextContent("34.0 pips");
    expect(firstRow?.querySelector('.ag-cell[col-id="ema200_distance"]')).toHaveTextContent("超過");
    expect(firstRow?.querySelector('.ag-cell[col-id="price_movement"]')).toHaveTextContent("未記録");
    expect(screen.getByRole("columnheader", { name: "操作" })).toBeInTheDocument();
    await waitFor(() => {
      const timeFrameCells = view.container.querySelectorAll('.ag-cell[col-id="time_frame"]');
      expect(timeFrameCells).toHaveLength(3);
      for (const cell of timeFrameCells) expect(cell).toHaveTextContent("H1");
      const symbolCells = view.container.querySelectorAll('.ag-cell[col-id="symbol_name"]');
      for (const cell of symbolCells) {
        expect(cell).toHaveTextContent("Run 3");
        expect(cell).not.toHaveTextContent("H1");
      }
    });
    const mn1Cell = firstRow?.querySelector<HTMLElement>('.ag-cell[col-id="tf_mn1"]');
    const w1Cell = firstRow?.querySelector<HTMLElement>('.ag-cell[col-id="tf_w1"]');
    const d1Cell = firstRow?.querySelector<HTMLElement>('.ag-cell[col-id="tf_d1"]');
    const h4Cell = firstRow?.querySelector<HTMLElement>('.ag-cell[col-id="tf_h4"]');
    const h1Cell = firstRow?.querySelector<HTMLElement>('.ag-cell[col-id="tf_h1"]');
    expect(within(mn1Cell as HTMLElement).getByLabelText("MN1 分析方向 BUY"))
      .toBeInTheDocument();
    expect(within(mn1Cell as HTMLElement).getByLabelText(/EMA200判定 対象外/))
      .toHaveTextContent("EMA200 SKIP");
    expect(within(w1Cell as HTMLElement).getByLabelText("EMA200判定 SELL"))
      .toHaveTextContent("EMA200 ↓ SELL");
    expect(within(d1Cell as HTMLElement).getByLabelText("EMA200判定 SELL"))
      .toHaveTextContent("EMA200 ↓ SELL");
    expect(within(h4Cell as HTMLElement).getByLabelText("EMA200判定 NONE"))
      .toHaveTextContent("EMA200 NONE");
    const currentTimeFrameGroup = within(h1Cell as HTMLElement).getByRole("group", {
      name: "H1 分析方向とEMA200判定（現在のアラート時間足）",
    });
    expect(currentTimeFrameGroup).toHaveClass("current-time-frame-analysis-cell");
    expect(currentTimeFrameGroup).toHaveAttribute("aria-current", "true");
    expect(within(currentTimeFrameGroup).getByText("現在足")).toBeInTheDocument();
    expect(within(currentTimeFrameGroup).getByLabelText("H1 分析方向 BUY"))
      .toBeInTheDocument();
    expect(within(currentTimeFrameGroup).getByLabelText("EMA200判定 BUY"))
      .toBeInTheDocument();
    await waitFor(() => expect(document.querySelector('.ag-row[row-id="2"]')).toHaveClass("alert-row-new"));
    const detailButton = screen.getAllByRole("button", { name: "AUDUSD BUY 2026.07.31 01:00:00 の詳細を表示" })[0];
    fireEvent.click(detailButton);
    expect(onOpenDetail).toHaveBeenCalledWith(1, detailButton);
    const comparisonButton = screen.getAllByRole("button", {
      name: "AUDUSD BUY 2026.07.31 01:00:00 のTIMEFRAME COMPARISONを表示",
    })[0];
    fireEvent.click(comparisonButton);
    expect(onOpenComparison).toHaveBeenCalledWith(1, comparisonButton);
  });

  it("requests server sorting without changing the current page row order", async () => {
    const onSort = vi.fn();
    const first = { ...alertWithAlignment(11, true), symbol_name: "USDJPY" };
    const second = { ...alertWithAlignment(12, false), symbol_name: "AUDUSD" };
    const view = render(
      <AlertTable
        items={[first, second]}
        loading={false}
        sort="jst_time"
        order="desc"
        onSort={onSort}
        onOpenComparison={vi.fn()}
        onOpenDetail={vi.fn()}
      />,
    );

    const dateHeader = await screen.findByRole("columnheader", { name: /JST日時/ });
    expect(view.container.querySelector(".ag-layout-normal")).toBeInTheDocument();
    expect(view.container.querySelector(".ag-layout-auto-height")).toBeNull();
    expect(view.container.querySelector(".ag-header")).toHaveStyle({ height: "33px" });
    expect(dateHeader).toHaveAttribute("aria-sort", "descending");
    const timeFrameHeader = screen.getByRole("columnheader", { name: "時間足" });
    fireEvent.click(within(timeFrameHeader).getByRole("button", { name: "時間足" }));
    expect(onSort).toHaveBeenCalledWith("time_frame");
    const symbolHeader = screen.getByRole("columnheader", { name: "通貨" });
    fireEvent.click(within(symbolHeader).getByRole("button", { name: "通貨" }));
    expect(onSort).toHaveBeenCalledWith("symbol_name");

    fireEvent.focus(symbolHeader);
    fireEvent.keyDown(symbolHeader, { key: "Enter" });
    expect(onSort).toHaveBeenCalledTimes(3);
    const movementHeader = screen.getByRole("columnheader", { name: "値動き" });
    expect(within(movementHeader).queryByRole("button")).not.toBeInTheDocument();
    fireEvent.click(movementHeader);
    fireEvent.keyDown(movementHeader, { key: "Enter" });
    expect(onSort).toHaveBeenCalledTimes(3);
    await waitFor(() => {
      const rows = Array.from(view.container.querySelectorAll<HTMLElement>(".ag-row[row-id]"));
      expect(rows).toHaveLength(2);
      expect(rows[0]).toHaveTextContent("USDJPY");
      expect(rows[1]).toHaveTextContent("AUDUSD");
    });
  });

  it("persists density and column visibility while keeping fixed columns pinned", async () => {
    const firstView = render(
      <AlertTable
        items={[alertWithAlignment(21, true)]}
        loading={false}
        sort="jst_time"
        order="desc"
        onSort={vi.fn()}
        onOpenComparison={vi.fn()}
        onOpenDetail={vi.fn()}
      />,
    );

    await waitFor(() => {
      expect(firstView.container.querySelector('.ag-header-cell[col-id="jst_time"]'))
        .toBeInTheDocument();
    });
    expect(GRID_PINNED_LEFT_COLUMN_IDS).toEqual(["jst_time", "symbol_name", "time_frame", "side"]);
    expect(GRID_PINNED_RIGHT_COLUMN_IDS).toEqual(["detail"]);

    fireEvent.click(screen.getByRole("button", { name: "コンパクト表示" }));
    expect(firstView.container.querySelector(".alert-grid")).toHaveClass("density-compact");
    expect(firstView.container.querySelector(".ag-header")).toHaveStyle({ height: "29px" });
    expect(localStorage.getItem(GRID_DENSITY_STORAGE_KEY)).toBe("compact");

    fireEvent.click(screen.getByRole("button", { name: "表示列" }));
    for (const timeFrame of ["MN1", "W1", "D1", "H4", "H1"]) {
      expect(await screen.findByRole("menuitemcheckbox", {
        name: new RegExp(`${timeFrame} 方向 / EMA200`),
      })).toHaveAttribute("aria-checked", "true");
    }
    const w1TimeFrameColumnItem = await screen.findByRole("menuitemcheckbox", {
      name: /W1 方向 \/ EMA200/,
    });
    expect(w1TimeFrameColumnItem).toHaveAttribute("aria-checked", "true");
    fireEvent.click(w1TimeFrameColumnItem);
    fireEvent.click(screen.getByRole("menuitemcheckbox", { name: "EMA200距離" }));
    fireEvent.click(screen.getByRole("menuitemcheckbox", { name: "通貨強弱" }));
    fireEvent.click(screen.getByRole("menuitemcheckbox", { name: "値動き" }));
    await waitFor(() => {
      expect(screen.queryByRole("columnheader", { name: "W1" })).not.toBeInTheDocument();
      expect(screen.queryByRole("columnheader", { name: "EMA200距離" })).not.toBeInTheDocument();
      expect(screen.queryByRole("columnheader", { name: "通貨強弱" })).not.toBeInTheDocument();
      expect(screen.queryByRole("columnheader", { name: "値動き" })).not.toBeInTheDocument();
      const storedText = localStorage.getItem(GRID_LAYOUT_STORAGE_KEY);
      expect(storedText).not.toBeNull();
      const stored = JSON.parse(storedText || "{}") as {
        columns?: Array<{ colId: string; hide: boolean }>;
      };
      expect(stored.columns?.find((column) => column.colId === "tf_w1")?.hide).toBe(true);
      expect(stored.columns?.find((column) => column.colId === "ema200_distance")?.hide).toBe(true);
      expect(stored.columns?.find((column) => column.colId === "currency_strength")?.hide).toBe(true);
      expect(stored.columns?.find((column) => column.colId === "price_movement")?.hide).toBe(true);
    });

    firstView.unmount();
    const restoredView = render(
      <AlertTable
        items={[alertWithAlignment(22, true)]}
        loading={false}
        sort="jst_time"
        order="desc"
        onSort={vi.fn()}
        onOpenComparison={vi.fn()}
        onOpenDetail={vi.fn()}
      />,
    );
    await waitFor(() => {
      expect(restoredView.container.querySelector(".alert-grid")).toHaveClass("density-compact");
      expect(screen.queryByRole("columnheader", { name: "W1" })).not.toBeInTheDocument();
      expect(screen.queryByRole("columnheader", { name: "EMA200距離" })).not.toBeInTheDocument();
      expect(screen.getByRole("button", { name: "列を初期化" })).toBeEnabled();
      expect(screen.queryByRole("columnheader", { name: "通貨強弱" })).not.toBeInTheDocument();
      expect(screen.queryByRole("columnheader", { name: "値動き" })).not.toBeInTheDocument();
    });

    fireEvent.click(screen.getByRole("button", { name: "列を初期化" }));
    await waitFor(() => {
      expect(localStorage.getItem(GRID_LAYOUT_STORAGE_KEY)).toBeNull();
    });
    fireEvent.click(screen.getByRole("button", { name: "表示列" }));
    expect(await screen.findByRole("menuitemcheckbox", { name: /W1 方向 \/ EMA200/ }))
      .toHaveAttribute("aria-checked", "true");
    expect(screen.getByRole("menuitemcheckbox", { name: "EMA200距離" }))
      .toHaveAttribute("aria-checked", "true");
    expect(screen.getByRole("menuitemcheckbox", { name: "通貨強弱" }))
      .toHaveAttribute("aria-checked", "true");
    expect(screen.getByRole("menuitemcheckbox", { name: "値動き" }))
      .toHaveAttribute("aria-checked", "true");
    expect(restoredView.container.querySelector(".alert-grid")).toHaveClass("density-compact");
  });

  it("restores column width and order without letting server sort reset them", async () => {
    writeGridColumnLayout(localStorage, [
      { colId: "jst_time", width: 190, hide: true },
      { colId: "symbol_name", width: 140, hide: false },
      { colId: "side", width: 90, hide: false },
      { colId: "entry_result", width: 165, hide: false },
      { colId: "tf_h1", width: 180, hide: false },
      { colId: "source_mode", width: 110, hide: false },
      { colId: "judgement", width: 300, hide: false },
      { colId: "h1_structure_rank", width: 145, hide: false },
      { colId: "time_frame_sides", width: 270, hide: false },
      { colId: "is_w1_aligned", width: 115, hide: false },
      { colId: "risk_pips", width: 135, hide: false },
      { colId: "detail", width: 90, hide: false },
    ]);
    const alert = alertWithAlignment(31, true);
    const view = render(
      <AlertTable
        items={[alert]}
        loading={false}
        sort="jst_time"
        order="desc"
        onSort={vi.fn()}
        onOpenComparison={vi.fn()}
        onOpenDetail={vi.fn()}
      />,
    );

    await waitFor(() => {
      expect(screen.getByRole("button", { name: "列を初期化" })).toBeEnabled();
      expect(screen.getByRole("columnheader", { name: /JST日時/ })).toBeInTheDocument();
      expect(screen.getByRole("columnheader", { name: "時間足" })).toBeInTheDocument();
      expect(view.container.querySelector<HTMLElement>('[col-id="entry_result"]'))
        .toHaveStyle({ width: "165px" });
      expect(view.container.querySelector<HTMLElement>('[role="columnheader"][col-id="is_w1_aligned"]'))
        .toHaveStyle({ width: "210px" });
      const sideHeader = view.container.querySelector<HTMLElement>(
        '[role="columnheader"][col-id="side"]',
      );
      expect(Number.parseInt(sideHeader?.style.width || "0", 10)).toBeGreaterThanOrEqual(120);
      for (const colId of ["tf_mn1", "tf_w1", "tf_d1", "tf_h4", "tf_h1"]) {
        expect(view.container.querySelector<HTMLElement>(
          `[role="columnheader"][col-id="${colId}"]`,
        )).toHaveStyle({ width: "184px" });
      }
      expect(view.container.querySelector('[col-id="time_frame_sides"]')).not.toBeInTheDocument();
    });
    const initialColumnIds = Array.from(
      view.container.querySelectorAll<HTMLElement>('[role="columnheader"][col-id]'),
      (element) => element.getAttribute("col-id"),
    );
    expect(initialColumnIds.indexOf("entry_result"))
      .toBeLessThan(initialColumnIds.indexOf("source_mode"));
    expect(initialColumnIds.indexOf("symbol_name"))
      .toBeLessThan(initialColumnIds.indexOf("time_frame"));
    expect(initialColumnIds.indexOf("time_frame"))
      .toBeLessThan(initialColumnIds.indexOf("side"));
    expect(initialColumnIds.indexOf("currency_strength"))
      .toBe(initialColumnIds.indexOf("side") + 1);
    expect(initialColumnIds.indexOf("ema200_distance"))
      .toBe(initialColumnIds.indexOf("currency_strength") + 1);
    expect(initialColumnIds.indexOf("price_movement"))
      .toBe(initialColumnIds.indexOf("ema200_distance") + 1);
    const migratedTimeFrameColumnIds = ["tf_mn1", "tf_w1", "tf_d1", "tf_h4", "tf_h1", "tf_m15", "tf_m5"];
    expect(initialColumnIds.filter((colId) => migratedTimeFrameColumnIds.includes(colId || "")))
      .toEqual(migratedTimeFrameColumnIds);
    expect(initialColumnIds.indexOf("h1_structure_rank"))
      .toBeLessThan(initialColumnIds.indexOf("tf_mn1"));
    expect(initialColumnIds.indexOf("tf_h1"))
      .toBeLessThan(initialColumnIds.indexOf("is_w1_aligned"));
    const migratedStoredLayout = JSON.parse(
      localStorage.getItem(GRID_LAYOUT_STORAGE_KEY) || "{}",
    ) as { columns?: Array<{ colId: string; width: number; hide: boolean }> };
    expect(migratedStoredLayout.columns?.some(
      (column) => column.colId === "time_frame_sides",
    )).toBe(false);
    expect(migratedStoredLayout.columns?.find((column) => column.colId === "ema200_distance"))
      .toEqual({ colId: "ema200_distance", width: 160, hide: false });
    expect(migratedStoredLayout.columns?.find((column) => column.colId === "currency_strength"))
      .toEqual({ colId: "currency_strength", width: 220, hide: false });
    expect(migratedStoredLayout.columns?.find((column) => column.colId === "price_movement"))
      .toEqual({ colId: "price_movement", width: 155, hide: false });
    expect(migratedStoredLayout.columns?.filter(
      (column) => migratedTimeFrameColumnIds.includes(column.colId),
    )).toEqual(migratedTimeFrameColumnIds.map((colId) => ({
      colId,
      width: 184,
      hide: false,
    })));

    view.rerender(
      <AlertTable
        items={[alert]}
        loading={false}
        sort="symbol_name"
        order="desc"
        onSort={vi.fn()}
        onOpenComparison={vi.fn()}
        onOpenDetail={vi.fn()}
      />,
    );
    await waitFor(() => {
      expect(view.container.querySelector<HTMLElement>('[col-id="entry_result"]'))
        .toHaveStyle({ width: "165px" });
      const updatedColumnIds = Array.from(
        view.container.querySelectorAll<HTMLElement>('[role="columnheader"][col-id]'),
        (element) => element.getAttribute("col-id"),
      );
      expect(updatedColumnIds.indexOf("entry_result"))
        .toBeLessThan(updatedColumnIds.indexOf("source_mode"));
    });
  });

  it("adds M15 and M5 context and marks M5 as current for legacy alerts", async () => {
    const alert = { ...alertWithAlignment(41, true), time_frame_text: "M5" };
    const view = render(
      <AlertTable
        items={[alert]}
        loading={false}
        sort="jst_time"
        order="desc"
        onSort={vi.fn()}
        onOpenComparison={vi.fn()}
        onOpenDetail={vi.fn()}
      />,
    );

    expect(await screen.findByRole("columnheader", { name: "MN1" })).toBeInTheDocument();
    expect(screen.getByRole("columnheader", { name: "H1" })).toBeInTheDocument();
    expect(view.container.querySelectorAll(".time-frame-analysis-cell")).toHaveLength(7);
    const currentCell = view.container.querySelector('.ag-cell[col-id="tf_m5"]');
    expect(currentCell?.querySelector(".current-time-frame-analysis-cell")).toHaveAttribute("aria-current", "true");
    expect(within(currentCell as HTMLElement).getByText("現在足")).toBeInTheDocument();
    expect(within(currentCell as HTMLElement).getByLabelText("M5 分析方向 未記録")).toBeInTheDocument();
    expect(screen.getByText("元分析（補正未記録）")).toBeInTheDocument();
  });
});


function snapshotTimeFrame(timeFrame: string, overrides: Partial<AlertAnalysisTimeFrame> = {}): AlertAnalysisTimeFrame {
  return {
    time_frame_text: timeFrame, side: "BUY", is_ema200_available: true,
    is_ema200_buy: true, is_ema200_sell: false,
    latest_elliot_label: "2", latest_sub_elliot_label: null,
    is_wave_uptrend: false, is_wave_confirmed: true,
    org_elliot_label: "2", org_elliot_index: 2,
    is_fibonacci_available: true, fibonacci_percent: 61.8,
    is_fibonacci_expansion_available: true, fibonacci_expansion_percent: 161.8,
    ...overrides,
  };
}

function renderSnapshotAlert(alert: AlertListItem) {
  return render(<AlertTable items={[alert]} loading={false} sort="jst_time" order="desc"
    onSort={vi.fn()} onOpenComparison={vi.fn()} onOpenDetail={vi.fn()} />);
}

function snapshotAlert(overrides: Partial<AlertListItem> = {}): AlertListItem {
  return { ...alertWithAlignment(1, true), time_frame_text: "M15", analysis_snapshot: {
    status: "NONE", correction_time_frame_text: null,
    timeframes: ["MN1", "W1", "D1", "H4", "H1", "M15"].map((frame) => snapshotTimeFrame(frame)),
  }, ...overrides };
}

describe("AlertTable saved analysis snapshot", () => {
  beforeEach(() => localStorage.clear());

  it.each(["H1", "M15", "M1"])("uses only the adopted %s movement snapshot for the alert time frame", async (timeFrame) => {
    const movement = snapshotTimeFrame(timeFrame, {
      price_movement_status: "VALID",
      is_price_movement_valid: true,
      price_movement_level: 3,
      price_movement_average_range_pips: 7.1,
      price_movement_reference_atr_pips: 5,
      price_movement_activity_ratio: 1.42,
      is_price_movement_spread_valid: true,
      price_movement_range_spread_ratio: 7.9,
      price_movement_reference_bar_time: 1795470300,
    });
    const view = renderSnapshotAlert(snapshotAlert({ time_frame_text: timeFrame, analysis_snapshot: {
      status: "APPLIED", correction_time_frame_text: "H1",
      timeframes: [snapshotTimeFrame("H4", {
        ...movement, time_frame_text: "H4", price_movement_level: 1, price_movement_activity_ratio: 0.41,
      }), movement],
    } }));

    await screen.findByRole("columnheader", { name: "値動き" });
    const cell = view.container.querySelector('.ag-cell[col-id="price_movement"]') as HTMLElement;
    expect(cell).toHaveTextContent("活発");
    expect(cell).toHaveTextContent("1.42");
    expect(cell).not.toHaveTextContent("静か");
    expect(cell).not.toHaveTextContent("0.41");
  });

  it.each(["INCOMPLETE", "missing", "duplicate"])("shows unknown movement for %s adopted data without using another frame", async (scenario) => {
    const recorded = snapshotTimeFrame("M15", {
      price_movement_status: "VALID", is_price_movement_valid: true,
      price_movement_level: 3, price_movement_activity_ratio: 1.42,
      price_movement_average_range_pips: 7.1, price_movement_reference_atr_pips: 5,
      is_price_movement_spread_valid: true, price_movement_range_spread_ratio: 7.9,
      price_movement_reference_bar_time: 1795470300,
    });
    const timeframes = scenario === "missing" ? [{ ...recorded, time_frame_text: "H1" }]
      : scenario === "duplicate" ? [recorded, recorded] : [recorded];
    const view = renderSnapshotAlert(snapshotAlert({ analysis_snapshot: {
      status: scenario === "INCOMPLETE" ? "INCOMPLETE" : "APPLIED",
      correction_time_frame_text: "H1", timeframes,
    } }));

    await screen.findByRole("columnheader", { name: "値動き" });
    const cell = view.container.querySelector('.ag-cell[col-id="price_movement"]') as HTMLElement;
    expect(cell).toHaveTextContent("未記録／判定不能");
    expect(cell).not.toHaveTextContent("活発");
    expect(cell).not.toHaveTextContent("1.42");
  });

  it("keeps a saved movement column's custom order, width and hidden preference", async () => {
    writeGridColumnLayout(localStorage, [
      { colId: "entry_result", width: 170, hide: false },
      { colId: "price_movement", width: 205, hide: true },
      { colId: "ema200_distance", width: 190, hide: false },
      { colId: "currency_strength", width: 235, hide: false },
    ]);
    const view = renderSnapshotAlert(snapshotAlert());
    await waitFor(() => expect(screen.getByRole("button", { name: "列を初期化" })).toBeEnabled());
    expect(view.container.querySelector('[role="columnheader"][col-id="price_movement"]')).toBeNull();
    const stored = JSON.parse(localStorage.getItem(GRID_LAYOUT_STORAGE_KEY) || "{}");
    expect(stored.columns.find((column: { colId: string }) => column.colId === "price_movement"))
      .toEqual({ colId: "price_movement", width: 205, hide: true });
    expect(stored.columns.filter((column: { colId: string }) => [
      "entry_result", "price_movement", "ema200_distance", "currency_strength",
    ].includes(column.colId)).map((column: { colId: string }) => column.colId))
      .toEqual(["entry_result", "price_movement", "ema200_distance", "currency_strength"]);

    fireEvent.click(screen.getByRole("button", { name: "表示列" }));
    const movementOption = await screen.findByRole("menuitemcheckbox", { name: "値動き" });
    expect(movementOption).toHaveAttribute("aria-checked", "false");
    fireEvent.click(movementOption);
    await waitFor(() => expect(view.container.querySelector(
      '[role="columnheader"][col-id="price_movement"]',
    )).toHaveStyle({ width: "205px" }));
  });

  it("renders adopted correction fields together and keeps wave direction distinct from analysis side", async () => {
    const corrected = snapshotTimeFrame("D1", { side: "SELL", is_ema200_buy: false, is_ema200_sell: true,
      latest_elliot_label: "1", latest_sub_elliot_label: "3", org_elliot_label: "3", org_elliot_index: 3,
      is_wave_uptrend: true, is_wave_confirmed: false });
    const view = renderSnapshotAlert(snapshotAlert({ analysis_snapshot: {
      status: "APPLIED", correction_time_frame_text: "D1",
      timeframes: [corrected, snapshotTimeFrame("M15", { is_ema200_buy: false, is_ema200_sell: true,
        latest_elliot_label: "5", org_elliot_label: "5" })],
    } }));
    expect(await screen.findByText("採用分析 · D1補正")).toBeInTheDocument();
    const cell = view.container.querySelector('.ag-cell[col-id="tf_d1"]') as HTMLElement;
    expect(within(cell).getByLabelText("D1 分析方向 SELL")).toHaveClass("sell");
    expect(within(cell).queryByLabelText("D1 分析方向 BUY")).not.toBeInTheDocument();
    expect(within(cell).getByLabelText("EMA200判定 SELL")).toBeInTheDocument();
    expect(within(cell).getByLabelText("波動方向 上昇").parentElement).toHaveClass("buy");
    expect(within(cell).getByLabelText("1.3[3]")).toHaveTextContent("1.3[3]");
    expect(within(cell).getByText("形成中")).toBeInTheDocument();
    expect(within(cell).getByText("FE 161.8%")).toBeInTheDocument();
    expect(within(cell).queryByText("F 61.8%")).not.toBeInTheDocument();
    const pinnedSide = view.container.querySelector('.ag-cell[col-id="side"]') as HTMLElement;
    expect(within(pinnedSide).getByLabelText("EMA200判定 SELL")).toBeInTheDocument();
    expect(within(pinnedSide).getByLabelText("アラート方向 BUY")).toBeInTheDocument();
    expect(view.container.querySelector('.ag-cell[col-id="h1_structure_rank"]')).toHaveTextContent("wave 5");
    expect(view.container.querySelector('.ag-cell[col-id="tf_m15"] [aria-current="true"]')).toBeInTheDocument();
    expect(view.container.querySelector('.ag-cell[col-id="tf_m5"]')).toHaveTextContent("対象外");
    const missingH4 = view.container.querySelector('.ag-cell[col-id="tf_h4"]') as HTMLElement;
    expect(within(missingH4).getByLabelText("H4 分析方向 未記録")).toBeInTheDocument();
    expect(within(missingH4).getByLabelText("EMA200判定 記録なし")).toBeInTheDocument();
  });

  it.each(["NONE", "UNRECORDED"] as const)("shows original source status %s without inventing missing flags", async (status) => {
    const view = renderSnapshotAlert(snapshotAlert({ analysis_snapshot: { status, correction_time_frame_text: null,
      timeframes: [snapshotTimeFrame("M15", { is_wave_uptrend: null, is_wave_confirmed: null,
        is_ema200_buy: null, is_ema200_sell: null, org_elliot_index: null })],
    } }));
    expect(await screen.findByText(status === "NONE" ? "採用分析 · 補正なし" : "元分析（補正未記録）"))
      .toBeInTheDocument();
    const cell = view.container.querySelector('.ag-cell[col-id="tf_m15"]') as HTMLElement;
    expect(within(cell).queryByLabelText(/波動方向/)).not.toBeInTheDocument();
    expect(within(cell).getByText("確定未記録")).toBeInTheDocument();
    expect(within(cell).getByLabelText("EMA200判定 記録なし")).toBeInTheDocument();
    expect(within(cell).getByText("F / FE 未記録")).toBeInTheDocument();
  });

  it("does not blend flattened original values into an incomplete adopted correction", async () => {
    const view = renderSnapshotAlert(snapshotAlert({ analysis_snapshot: {
      status: "INCOMPLETE", correction_time_frame_text: "H1", timeframes: [],
    } }));
    expect(await screen.findByText("補正情報不足")).toBeInTheDocument();
    const cell = view.container.querySelector('.ag-cell[col-id="tf_h1"]') as HTMLElement;
    expect(within(cell).getByLabelText("H1 分析方向 未記録")).toBeInTheDocument();
    expect(within(cell).getByLabelText("EMA200判定 記録なし")).toBeInTheDocument();
    expect(within(cell).getByText("F / FE 未記録")).toBeInTheDocument();
    expect(within(cell).queryByText("BUY")).not.toBeInTheDocument();
    const pinnedSide = view.container.querySelector('.ag-cell[col-id="side"]') as HTMLElement;
    expect(within(pinnedSide).getByLabelText("EMA200判定 記録なし")).toBeInTheDocument();
    expect(view.container.querySelector('.ag-cell[col-id="h1_structure_rank"]')).toHaveTextContent("wave 未記録");
  });

  it.each([
    { index: 0, available: true, value: 0, expected: "F / FE 対象外" },
    { index: 1, available: true, value: 100, expected: "F / FE 対象外" },
    { index: 2, available: true, value: 61.8, expected: "F 61.8%" },
    { index: 3, available: true, value: 161.8, expected: "FE 161.8%" },
    { index: 2, available: false, value: 61.8, expected: "F 未記録" },
    { index: 3, available: null, value: 161.8, expected: "FE 未記録" },
    { index: 2, available: true, value: 0, expected: "F 未記録" },
    { index: 3, available: true, value: -1, expected: "FE 未記録" },
    { index: 3, available: true, value: Number.POSITIVE_INFINITY, expected: "FE 未記録" },
    { index: null, available: true, value: 161.8, expected: "F / FE 未記録" },
  ])("uses saved original index $index with available $available and value $value for Fibonacci", async ({ index, available, value, expected }) => {
    const view = renderSnapshotAlert(snapshotAlert({ analysis_snapshot: { status: "NONE", correction_time_frame_text: null,
      timeframes: [snapshotTimeFrame("M15", { latest_elliot_label: "1", org_elliot_index: index,
        is_fibonacci_available: available, fibonacci_percent: value,
        is_fibonacci_expansion_available: available, fibonacci_expansion_percent: value })],
    } }));
    await screen.findByText("採用分析 · 補正なし");
    const cell = view.container.querySelector('.ag-cell[col-id="tf_m15"]') as HTMLElement;
    expect(within(cell).getByText(expected)).toBeInTheDocument();
  });

  it("distinguishes out-of-scope lower frames and does not hide known M1 context", async () => {
    const view = renderSnapshotAlert(snapshotAlert({ time_frame_text: "H1" }));
    await screen.findByText("採用分析 · 補正なし");
    expect(view.container.querySelector('.ag-cell[col-id="tf_m15"]')).toHaveTextContent("対象外");
    expect(view.container.querySelector('.ag-cell[col-id="tf_m5"]')).toHaveTextContent("対象外");
    view.unmount();
    const m1 = renderSnapshotAlert(snapshotAlert({ time_frame_text: "M1", analysis_snapshot: {
      status: "NONE", correction_time_frame_text: null,
      timeframes: [snapshotTimeFrame("M1", { latest_elliot_label: "7", org_elliot_label: "7",
        is_ema200_buy: false, is_ema200_sell: true })],
    } }));
    await screen.findByText("採用分析 · 補正なし");
    expect(m1.container.querySelectorAll(".time-frame-analysis-cell")).toHaveLength(7);
    expect(m1.container.querySelector(".snapshot-outside-analysis")).toBeNull();
    const m1Side = m1.container.querySelector('.ag-cell[col-id="side"]') as HTMLElement;
    expect(within(m1Side).getByLabelText("EMA200判定 SELL")).toBeInTheDocument();
    expect(m1.container.querySelector('.ag-cell[col-id="h1_structure_rank"]')).toHaveTextContent("wave 7");
    expect(screen.queryByRole("columnheader", { name: "M1" })).not.toBeInTheDocument();
  });

  it("migrates saved five-column layouts while preserving custom order, width, hidden fields and density", async () => {
    localStorage.setItem(GRID_DENSITY_STORAGE_KEY, "compact");
    writeGridColumnLayout(localStorage, [
      { colId: "tf_h4", width: 125, hide: false },
      { colId: "tf_d1", width: 205, hide: true },
      { colId: "tf_mn1", width: 215, hide: false },
      { colId: "tf_w1", width: 210, hide: false },
      { colId: "tf_h1", width: 225, hide: false },
      { colId: "entry_result", width: 130, hide: false },
    ]);
    const view = renderSnapshotAlert(snapshotAlert());
    await screen.findByText("採用分析 · 補正なし");
    expect(view.container.querySelector(".alert-grid")).toHaveClass("density-compact");
    expect(view.container.querySelector('.ag-row[row-id="1"]')).toHaveStyle({ height: "72px" });
    expect(view.container.querySelector('[role="columnheader"][col-id="tf_h4"]')).toHaveStyle({ width: "176px" });
    expect(view.container.querySelector('[role="columnheader"][col-id="tf_d1"]')).toBeNull();
    expect(view.container.querySelector('[role="columnheader"][col-id="tf_mn1"]')).toHaveStyle({ width: "215px" });
    expect(view.container.querySelector('[role="columnheader"][col-id="tf_w1"]')).toHaveStyle({ width: "210px" });
    expect(view.container.querySelector('[role="columnheader"][col-id="tf_h1"]')).toHaveStyle({ width: "225px" });
    const stored = JSON.parse(localStorage.getItem(GRID_LAYOUT_STORAGE_KEY) || "{}");
    const tf = stored.columns.filter((column: { colId: string }) => column.colId.startsWith("tf_"));
    expect(tf.map((column: { colId: string }) => column.colId)).toEqual([
      "tf_h4", "tf_d1", "tf_mn1", "tf_w1", "tf_h1", "tf_m15", "tf_m5",
    ]);
    expect(tf[1]).toEqual({ colId: "tf_d1", width: 205, hide: true });
    fireEvent.click(screen.getByRole("button", { name: "表示列" }));
    for (const timeFrame of ["M15", "M5"]) {
      expect(await screen.findByRole("menuitemcheckbox", { name: new RegExp(`${timeFrame} 方向 / EMA200`) }))
        .toHaveAttribute("aria-checked", "true");
    }
  });
});

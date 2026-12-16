import { useCallback, useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { createPortal } from "react-dom";
import {
  ClientSideRowModelModule,
  colorSchemeDarkBlue,
  ColumnApiModule,
  ColumnAutoSizeModule,
  RowStyleModule,
  themeQuartz,
  type ColDef,
  type ColumnMovedEvent,
  type ColumnResizedEvent,
  type ColumnVisibleEvent,
  type GridApi,
  type GridReadyEvent,
  type ICellRendererParams,
  type RowClassParams,
} from "ag-grid-community";
import { AgGridReact, type CustomHeaderProps } from "ag-grid-react";
import { useMediaQuery } from "@mui/material";
import type { AlertAnalysisTimeFrame, AlertListItem, AlertSort, SortOrder } from "../../api/types";
import { displayValue, elliottDirectionSymbol, formatElliottLabel, formatNumber, sideClass } from "../../lib/format/format";
import {
  clearGridColumnLayout,
  type GridColumnLayoutItem,
  type GridDensity,
  readGridColumnLayout,
  readGridDensity,
  writeGridColumnLayout,
  writeGridDensity,
} from "../../lib/preferences/gridPreferences";
import { Ema200SignalBadge } from "../signals/Ema200SignalBadge";
import { CurrencyStrengthCell } from "../strength/CurrencyStrengthCell";
import { Ema200DistanceCell } from "../signals/Ema200DistanceCell";
import { ElliottLabelText } from "../signals/ElliottLabelText";
import "./AlertTable.css";
import { GmoTargetBadge } from "../signals/GmoTargetBadge";
import { GridControls, type GridColumnOption } from "../common/GridControls";
import { H1DirectionAlignmentBadge } from "../signals/H1DirectionAlignmentBadge";
import { PriceMovementCell } from "../signals/PriceMovementCell";
import { W1ConfirmationBadge } from "../signals/W1ConfirmationBadge";

interface AlertTableProps {
  items: AlertListItem[];
  loading: boolean;
  highlightedIds?: ReadonlySet<number>;
  sort: AlertSort;
  order: SortOrder;
  styleNonce?: string;
  gridControlsTarget?: HTMLElement | null;
  onSort: (sort: AlertSort) => void;
  onOpenComparison: (alertId: number, fromTrigger: HTMLButtonElement) => void;
  onOpenDetail: (alertId: number, fromTrigger: HTMLButtonElement) => void;
}

interface ServerSortHeaderParameters {
  sortKey: AlertSort;
  activeSort: AlertSort;
  order: SortOrder;
  onSort: (sort: AlertSort) => void;
}

type ServerSortHeaderProps = CustomHeaderProps<AlertListItem> & ServerSortHeaderParameters;

const GRID_MODULES = [
  ClientSideRowModelModule,
  ColumnApiModule,
  ColumnAutoSizeModule,
  RowStyleModule,
];

const TIME_FRAME_ANALYSIS_COLUMN_IDS = [
  "tf_mn1",
  "tf_w1",
  "tf_d1",
  "tf_h4",
  "tf_h1",
  "tf_m15",
  "tf_m5",
] as const;
const LEGACY_TIME_FRAME_SIDES_COLUMN_ID = "time_frame_sides";
const TIME_FRAME_ANALYSIS_COLUMN_WIDTH = 184;
const TIME_FRAME_ANALYSIS_MIN_WIDTH = 176;

const GRID_COLUMN_IDS = [
  "jst_time",
  "symbol_name",
  "time_frame",
  "side",
  "currency_strength",
  "ema200_distance",
  "price_movement",
  "source_mode",
  "judgement",
  "h1_structure_rank",
  ...TIME_FRAME_ANALYSIS_COLUMN_IDS,
  "h1_direction_alignment",
  "is_w1_aligned",
  "risk_pips",
  "entry_result",
  "detail",
] as const;

const GRID_LAYOUT_COLUMN_ID_SET: ReadonlySet<string> = new Set([
  ...GRID_COLUMN_IDS,
  LEGACY_TIME_FRAME_SIDES_COLUMN_ID,
]);
export const GRID_PINNED_LEFT_COLUMN_IDS = [
  "jst_time",
  "symbol_name",
  "time_frame",
  "side",
] as const;
export const GRID_PINNED_RIGHT_COLUMN_IDS = ["detail"] as const;
const FIXED_COLUMN_IDS: ReadonlySet<string> = new Set([
  ...GRID_PINNED_LEFT_COLUMN_IDS,
  ...GRID_PINNED_RIGHT_COLUMN_IDS,
]);
const TIME_FRAME_COLUMN_WIDTH = 80;
const ema200DistanceColumnWidth = 160;
const priceMovementColumnWidth = 155;
const currencyStrengthColumnWidth = 220;

const CONFIGURABLE_COLUMNS: ReadonlyArray<Omit<GridColumnOption, "visible">> = [
  { colId: "currency_strength", label: "通貨強弱" },
  { colId: "ema200_distance", label: "EMA200距離" },
  { colId: "price_movement", label: "値動き" },
  { colId: "source_mode", label: "実行モード" },
  { colId: "judgement", label: "判定" },
  { colId: "h1_structure_rank", label: "構造・波動" },
  { colId: "tf_mn1", label: "MN1 方向 / EMA200 / 波動 / F" },
  { colId: "tf_w1", label: "W1 方向 / EMA200 / 波動 / F" },
  { colId: "tf_d1", label: "D1 方向 / EMA200 / 波動 / F" },
  { colId: "tf_h4", label: "H4 方向 / EMA200 / 波動 / F" },
  { colId: "tf_h1", label: "H1 方向 / EMA200 / 波動 / F" },
  { colId: "tf_m15", label: "M15 方向 / EMA200 / 波動 / F" },
  { colId: "tf_m5", label: "M5 方向 / EMA200 / 波動 / F" },
  { colId: "h1_direction_alignment", label: "H1方向ルール" },
  { colId: "is_w1_aligned", label: "W1確認" },
  { colId: "risk_pips", label: "Risk / Spread" },
  { colId: "entry_result", label: "ENTRY" },
];

const TIME_FRAME_ANALYSIS_COLUMNS = [
  {
    colId: "tf_mn1",
    timeFrame: "MN1",
    sideField: "mn1_side",
    availableField: "mn1_is_ema200_available",
    buyField: "mn1_is_ema200_buy",
    sellField: "mn1_is_ema200_sell",
  },
  {
    colId: "tf_w1",
    timeFrame: "W1",
    sideField: "w1_side",
    availableField: "w1_is_ema200_available",
    buyField: "w1_is_ema200_buy",
    sellField: "w1_is_ema200_sell",
  },
  {
    colId: "tf_d1",
    timeFrame: "D1",
    sideField: "d1_side",
    availableField: "d1_is_ema200_available",
    buyField: "d1_is_ema200_buy",
    sellField: "d1_is_ema200_sell",
  },
  {
    colId: "tf_h4",
    timeFrame: "H4",
    sideField: "h4_side",
    availableField: "h4_is_ema200_available",
    buyField: "h4_is_ema200_buy",
    sellField: "h4_is_ema200_sell",
  },
  {
    colId: "tf_h1",
    timeFrame: "H1",
    sideField: "h1_side",
    availableField: "h1_is_ema200_available",
    buyField: "h1_is_ema200_buy",
    sellField: "h1_is_ema200_sell",
  },
  { colId: "tf_m15", timeFrame: "M15", sideField: null, availableField: null, buyField: null, sellField: null },
  { colId: "tf_m5", timeFrame: "M5", sideField: null, availableField: null, buyField: null, sellField: null },
] as const;

type TimeFrameAnalysisColumn = (typeof TIME_FRAME_ANALYSIS_COLUMNS)[number];

function migrateLegacyTimeFrameColumns(
  fromLayout: GridColumnLayoutItem[],
): GridColumnLayoutItem[] {
  if (!fromLayout.some((column) => column.colId === LEGACY_TIME_FRAME_SIDES_COLUMN_ID)) {
    return fromLayout;
  }
  const newColumnIds: ReadonlySet<string> = new Set(TIME_FRAME_ANALYSIS_COLUMN_IDS);
  return fromLayout.flatMap((column) => {
    if (newColumnIds.has(column.colId)) return [];
    if (column.colId !== LEGACY_TIME_FRAME_SIDES_COLUMN_ID) return [column];
    return TIME_FRAME_ANALYSIS_COLUMN_IDS.map((colId) => ({
      colId,
      width: TIME_FRAME_ANALYSIS_COLUMN_WIDTH,
      hide: column.hide,
    }));
  });
}

/** Add missing analysis columns and widen old narrow cells while preserving order and visibility. */
function includeLowerTimeFrameColumns(fromLayout: GridColumnLayoutItem[]): GridColumnLayoutItem[] {
  const analysisIds: ReadonlySet<string> = new Set(TIME_FRAME_ANALYSIS_COLUMN_IDS);
  const result = fromLayout.map((column) => analysisIds.has(column.colId)
    ? { ...column, width: Math.max(column.width, TIME_FRAME_ANALYSIS_MIN_WIDTH) } : column);
  for (const colId of ["tf_m15", "tf_m5"]) {
    if (result.some((column) => column.colId === colId)) continue;
    let insertIndex = result.findIndex((column) => column.colId === "h1_structure_rank") + 1;
    for (let i = 0; i < result.length; i++) {
      if (analysisIds.has(result[i].colId)) insertIndex = i + 1;
    }
    result.splice(insertIndex, 0, { colId, width: TIME_FRAME_ANALYSIS_COLUMN_WIDTH, hide: false });
  }
  return result;
}

function includeTimeFrameColumn(
  fromLayout: GridColumnLayoutItem[],
): GridColumnLayoutItem[] {
  if (fromLayout.some((column) => column.colId === "time_frame")) return fromLayout;
  const symbolIndex = fromLayout.findIndex((column) => column.colId === "symbol_name");
  const insertIndex = symbolIndex < 0 ? fromLayout.length : symbolIndex + 1;
  const timeFrameColumn = {
    colId: "time_frame",
    width: TIME_FRAME_COLUMN_WIDTH,
    hide: false,
  };
  return [
    ...fromLayout.slice(0, insertIndex),
    timeFrameColumn,
    ...fromLayout.slice(insertIndex),
  ];
}

/**
 * Add the saved EMA200 distance beside direction while preserving existing preferences.
 */
function includeEma200DistanceColumn(fromLayout: GridColumnLayoutItem[]): GridColumnLayoutItem[] {
  if (fromLayout.some((column) => column.colId === "ema200_distance")) {
    return fromLayout;
  }

  const insertIndex = fromLayout.findIndex((column) => column.colId === "side") + 1;
  const distanceColumn = {
    colId: "ema200_distance",
    width: ema200DistanceColumnWidth,
    hide: false,
  };

  return [
    ...fromLayout.slice(0, insertIndex),
    distanceColumn,
    ...fromLayout.slice(insertIndex),
  ];
}

/** Add the saved strength beside direction without changing existing column preferences. */
function includeCurrencyStrengthColumn(fromLayout: GridColumnLayoutItem[]): GridColumnLayoutItem[] {
  if (fromLayout.some((column) => column.colId === "currency_strength")) {
    return fromLayout;
  }

  const insertIndex = fromLayout.findIndex((column) => column.colId === "side") + 1;

  return [
    ...fromLayout.slice(0, insertIndex),
    { colId: "currency_strength", width: currencyStrengthColumnWidth, hide: false },
    ...fromLayout.slice(insertIndex),
  ];
}

/** Add movement beside the saved EMA200 distance without changing existing preferences. */
function includePriceMovementColumn(fromLayout: GridColumnLayoutItem[]): GridColumnLayoutItem[] {
  if (fromLayout.some((column) => column.colId === "price_movement")) {
    return fromLayout;
  }

  const insertIndex = fromLayout.findIndex((column) => column.colId === "ema200_distance") + 1;

  return [
    ...fromLayout.slice(0, insertIndex),
    { colId: "price_movement", width: priceMovementColumnWidth, hide: false },
    ...fromLayout.slice(insertIndex),
  ];
}

const alertGridTheme = themeQuartz
  .withPart(colorSchemeDarkBlue)
  .withParams({
    accentColor: "#59d8c2",
    backgroundColor: "#0b151c",
    borderColor: "#263946",
    dataBackgroundColor: "#0f1a22",
    fontFamily: "Segoe UI, Yu Gothic UI, Meiryo, sans-serif",
    fontSize: 12,
    foregroundColor: "#edf5f5",
    headerBackgroundColor: "#0b151c",
    headerTextColor: "#8ba0aa",
    rowHoverColor: "rgba(89, 216, 194, 0.055)",
    spacing: 6,
  });

function ServerSortHeader({
  displayName,
  eGridHeader,
  sortKey,
  activeSort,
  order,
  onSort,
}: ServerSortHeaderProps) {
  const active = activeSort === sortKey;
  const requestSort = useCallback(() => {
    onSort(sortKey);
  }, [onSort, sortKey]);

  useEffect(() => {
    eGridHeader.setAttribute(
      "aria-sort",
      active ? (order === "asc" ? "ascending" : "descending") : "none",
    );

    function handleKeyDown(event: KeyboardEvent) {
      if (event.key !== "Enter" && event.key !== " ") return;
      event.preventDefault();
      event.stopPropagation();
      requestSort();
    }

    eGridHeader.addEventListener("keydown", handleKeyDown);
    return () => {
      eGridHeader.removeEventListener("keydown", handleKeyDown);
      eGridHeader.removeAttribute("aria-sort");
    };
  }, [active, eGridHeader, order, requestSort]);

  return (
    <button
      className={`server-sort-header${active ? ` active ${order}` : ""}`}
      tabIndex={-1}
      type="button"
      onClick={requestSort}
    >
      <span>{displayName}</span>
      {active && <span aria-hidden="true">{order === "asc" ? "↑" : "↓"}</span>}
    </button>
  );
}

function Badge({
  text,
  variant = "neutral",
  ariaLabel,
}: {
  text: string;
  variant?: string;
  ariaLabel?: string;
}) {
  return <span aria-label={ariaLabel} className={`badge ${variant}`}>{text}</span>;
}

function analysisSourceText(alert: AlertListItem): string {
  const snapshot = alert.analysis_snapshot;
  if (!snapshot || snapshot.status === "UNRECORDED") return "元分析（補正未記録）";
  if (snapshot.status === "INCOMPLETE") return "補正情報不足";
  if (snapshot.status === "APPLIED") {
    return `採用分析 · ${snapshot.correction_time_frame_text || "方向"}補正`;
  }
  return "採用分析 · 補正なし";
}

function snapshotFrame(alert: AlertListItem, timeFrame: string): AlertAnalysisTimeFrame | undefined {
  if (alert.analysis_snapshot?.status === "INCOMPLETE") return undefined;
  const matches = alert.analysis_snapshot?.timeframes.filter((frame) => frame.time_frame_text === timeFrame);
  return matches?.length === 1 ? matches[0] : undefined;
}

function snapshotFibonacci(frame: AlertAnalysisTimeFrame | undefined): string {
  const index = frame?.org_elliot_index;
  if (typeof index !== "number" || !Number.isFinite(index) || !Number.isInteger(index)) return "F / FE 未記録";
  if (index <= 1) return "F / FE 対象外";
  const isRetracement = index % 2 === 0;
  const label = isRetracement ? "F" : "FE";
  const available = isRetracement ? frame?.is_fibonacci_available : frame?.is_fibonacci_expansion_available;
  const value = isRetracement ? frame?.fibonacci_percent : frame?.fibonacci_expansion_percent;
  if (available !== true || typeof value !== "number" || !Number.isFinite(value) || value <= 0) {
    return `${label} 未記録`;
  }
  return `${label} ${formatNumber(value, 1)}%`;
}

function timeFrameAnalysisCell(column: TimeFrameAnalysisColumn) {
  return function TimeFrameAnalysisCell(params: ICellRendererParams<AlertListItem>) {
    const alert = dataFrom(params);
    if (!alert) return null;
    const frames = ["MN1", "W1", "D1", "H4", "H1", "M15", "M5", "M1"];
    const currentIndex = frames.indexOf(alert.time_frame_text.toUpperCase());
    const isOutsideAnalysis = currentIndex >= 0 && frames.indexOf(column.timeFrame) > currentIndex;
    const isCurrentTimeFrame = alert.time_frame_text.toUpperCase() === column.timeFrame;
    const groupLabel = `${column.timeFrame} 分析方向とEMA200判定${
      isCurrentTimeFrame ? "（現在のアラート時間足）" : ""
    }`;
    if (isOutsideAnalysis) {
      return <span className="snapshot-outside-analysis" title="アラートの分析対象より下位の時間足">
        対象外
      </span>;
    }
    const frame = snapshotFrame(alert, column.timeFrame);
    const isLegacy = alert.analysis_snapshot === undefined;
    const side = isLegacy && column.sideField !== null ? alert[column.sideField] : frame?.side;
    const normalizedSide = String(side || "NONE").toUpperCase();
    const emaBuy = isLegacy && column.buyField !== null ? alert[column.buyField] : frame?.is_ema200_buy;
    const emaSell = isLegacy && column.sellField !== null ? alert[column.sellField] : frame?.is_ema200_sell;
    const emaAvailable = isLegacy && column.availableField !== null
      ? alert[column.availableField] === true
      : Boolean(frame && (column.timeFrame === "MN1" || (frame.is_ema200_available === true
        && typeof emaBuy === "boolean" && typeof emaSell === "boolean")));
    const waveLabel = formatElliottLabel(frame?.latest_elliot_label, frame?.latest_sub_elliot_label,
      frame?.org_elliot_label, "未記録");
    const waveDirection = frame?.is_wave_uptrend;
    const waveConfirmed = frame?.is_wave_confirmed;
    const sourceText = analysisSourceText(alert);
    return (
      <div
        aria-current={isCurrentTimeFrame ? "true" : undefined}
        aria-label={groupLabel}
        className={`grid-cell-stack time-frame-analysis-cell snapshot-analysis-cell${
          isCurrentTimeFrame ? " current-time-frame-analysis-cell" : ""
        }`}
        role="group"
        title={sourceText}
      >
        <span className="time-frame-analysis-direction-line">
          <Badge
            ariaLabel={`${column.timeFrame} 分析方向 ${side ? normalizedSide : "未記録"}`}
            text={side ? (normalizedSide === "NONE" ? "—" : normalizedSide) : "未記録"}
            variant={sideClass(normalizedSide)}
          />
          <Ema200SignalBadge available={emaAvailable} timeFrame={{
            time_frame_text: column.timeFrame,
            is_ema200_buy: emaBuy === true,
            is_ema200_sell: emaSell === true,
          }} />
        </span>
        <span className="snapshot-wave-line">
          <span className={`snapshot-wave ${waveDirection === true ? "buy" : waveDirection === false ? "sell" : "neutral"}`}>
            {typeof waveDirection === "boolean" && <span
              aria-label={`波動方向 ${waveDirection ? "上昇" : "下降"}`}
              title="最新波動の方向（分析方向とは別）"
            >{elliottDirectionSymbol(waveDirection)} </span>}
            <ElliottLabelText label={waveLabel} mainLabel={frame?.latest_elliot_label}
              originalLabel={frame?.org_elliot_label} description={sourceText} />
          </span>
          <span className={`snapshot-wave-status${waveConfirmed === false ? " forming" : ""}`}>
            {waveConfirmed === true ? "確定" : waveConfirmed === false ? "形成中" : "確定未記録"}
          </span>
        </span>
        <span className="snapshot-fibonacci-line">
          <span className="snapshot-fibonacci" title="保存された元波番号で判定：偶数はF、奇数はFE、1以下は対象外">
            {snapshotFibonacci(frame)}
          </span>
          {isCurrentTimeFrame && <span aria-hidden="true" className="current-time-frame-chip">現在足</span>}
        </span>
      </div>
    );
  };
}

function dataFrom(params: ICellRendererParams<AlertListItem>) {
  return params.data;
}

function DateCell(params: ICellRendererParams<AlertListItem>) {
  const alert = dataFrom(params);
  if (!alert) return null;
  return (
    <div className="grid-cell-stack">
      <span className="date-main">{displayValue(alert.jst_time_text)}</span>
      <span className="date-sub">Server {displayValue(alert.server_time_text)}</span>
    </div>
  );
}

function SymbolCell(params: ICellRendererParams<AlertListItem>) {
  const alert = dataFrom(params);
  if (!alert) return null;
  return (
    <div className="grid-cell-stack">
      <span className="symbol-gmo-line">
        <span className="symbol">{alert.symbol_name}</span>
        <GmoTargetBadge compact isTarget={alert.is_gmo_target} />
      </span>
      <span className="subtext">Run {alert.run_id}</span>
    </div>
  );
}

function TimeFrameCell(params: ICellRendererParams<AlertListItem>) {
  const alert = dataFrom(params);
  if (!alert) return null;
  return <Badge text={displayValue(alert.time_frame_text)} />;
}

function SourceModeCell(params: ICellRendererParams<AlertListItem>) {
  const alert = dataFrom(params);
  if (!alert) return null;
  return <Badge text={displayValue(alert.source_mode)} />;
}

function SideCell(params: ICellRendererParams<AlertListItem>) {
  const alert = dataFrom(params);
  if (!alert) return null;
  const frame = snapshotFrame(alert, alert.time_frame_text);
  const isLegacy = alert.analysis_snapshot === undefined;
  const emaBuy = isLegacy ? alert.is_ema200_buy : frame?.is_ema200_buy;
  const emaSell = isLegacy ? alert.is_ema200_sell : frame?.is_ema200_sell;
  const emaAvailable = isLegacy ? alert.is_ema200_available === true
    : frame?.is_ema200_available === true && typeof emaBuy === "boolean" && typeof emaSell === "boolean";
  return (
    <div className="grid-cell-stack alert-direction-cell">
      <Badge
        ariaLabel={`アラート方向 ${alert.side}`}
        text={alert.side}
        variant={sideClass(alert.side)}
      />
      <Ema200SignalBadge
        available={emaAvailable}
        timeFrame={{
          time_frame_text: alert.time_frame_text,
          is_ema200_buy: emaBuy === true,
          is_ema200_sell: emaSell === true,
        }}
      />
    </div>
  );
}

/**
 * Render the saved distance for the alert's own time frame.
 */
function Ema200DistanceGridCell(params: ICellRendererParams<AlertListItem>) {
  const alert = dataFrom(params);
  if (!alert) {
    return null;
  }

  return <Ema200DistanceCell alert={alert} />;
}

/** Render only the adopted snapshot for the alert's own time frame. */
function PriceMovementGridCell(params: ICellRendererParams<AlertListItem>) {
  const alert = dataFrom(params);
  if (!alert) return null;

  const frame = snapshotFrame(alert, alert.time_frame_text);
  const snapshot = frame ?? (alert.analysis_snapshot
    ? { price_movement_status: "UNKNOWN" as const }
    : undefined);

  return <PriceMovementCell snapshot={snapshot} timeFrame={alert.time_frame_text} />;
}

function JudgementCell(params: ICellRendererParams<AlertListItem>) {
  const alert = dataFrom(params);
  if (!alert) return null;
  return (
    <div className="grid-cell-stack grid-cell-wrap">
      <strong>{alert.strategy} {alert.signal_count}/{alert.entry_count}</strong>
      <span className="subtext">{displayValue(alert.alert_title)}</span>
      <span className={`snapshot-source${alert.analysis_snapshot?.status === "INCOMPLETE" ? " incomplete" : ""}`}
        title="時間足列の分析データの採用状態">{analysisSourceText(alert)}</span>
    </div>
  );
}

function StructureCell(params: ICellRendererParams<AlertListItem>) {
  const alert = dataFrom(params);
  if (!alert) return null;
  const frame = snapshotFrame(alert, alert.time_frame_text);
  const currentWave = alert.analysis_snapshot === undefined ? displayValue(alert.current_elliot_label)
    : formatElliottLabel(frame?.latest_elliot_label, frame?.latest_sub_elliot_label, frame?.org_elliot_label, "未記録");
  return (
    <div className="grid-cell-stack">
      <Badge text={`${displayValue(alert.h1_structure_rank)}${alert.is_h1_structure_late ? "-LATE" : ""}`} />
      <span className="subtext">wave {currentWave}</span>
    </div>
  );
}

function W1ConfirmationCell(params: ICellRendererParams<AlertListItem>) {
  const alert = dataFrom(params);
  if (!alert) return null;
  const isLegacy = alert.is_w1_confirmation_legacy
    || alert.w1_confirmation_state === "NOT_EVALUATED";
  return (
    <div className="grid-cell-stack w1-confirmation-cell">
      <W1ConfirmationBadge compact confirmation={alert} />
      <span className="subtext">
        {isLegacy
          ? `方向 ${alert.is_w1_aligned === null ? "不明" : alert.is_w1_aligned ? "一致" : "不一致"}`
          : alert.w1_confirmation_state}
        {` / EMA ${displayValue(alert.w1_ema200_direction)}`}
      </span>
    </div>
  );
}

function H1DirectionAlignmentCell(
  params: ICellRendererParams<AlertListItem>,
) {
  const alert = dataFrom(params);
  if (!alert) return null;
  const isLegacy = alert.is_h1_direction_alignment_legacy
    || alert.h1_direction_alignment_state === "NOT_EVALUATED";
  return (
    <div className="grid-cell-stack h1-direction-alignment-cell">
      <H1DirectionAlignmentBadge alignment={alert} compact />
      <span className="subtext">
        {isLegacy
          ? "方向一致診断なし"
          : `基準 ${alert.h1_direction_alignment_direction}`}
        {!isLegacy && alert.h1_direction_alignment_mode !== "D1_TO_H1" && (
          ` / MN1 ${alert.is_h1_mn1_direction_matched ? "一致" : "不一致"}`
            + ` / W1 ${alert.is_h1_w1_direction_matched ? "一致" : "不一致"}`
        )}
      </span>
    </div>
  );
}

function CurrencyStrengthGridCell(params: ICellRendererParams<AlertListItem>) {
  const alert = dataFrom(params);
  if (!alert) return null;
  return <CurrencyStrengthCell alert={alert} />;
}

function RiskCell(params: ICellRendererParams<AlertListItem>) {
  const alert = dataFrom(params);
  if (!alert) return null;
  return (
    <div className="metric-stack">
      <span>{formatNumber(alert.risk_pips)} pips</span>
      <span className="subtext">spread {formatNumber(alert.spread_pips)} pips</span>
    </div>
  );
}

function EntryCell(params: ICellRendererParams<AlertListItem>) {
  const alert = dataFrom(params);
  if (!alert) return null;
  return <Badge text={displayValue(alert.entry_result)} variant={alert.is_entry ? "good" : "neutral"} />;
}

function NoAlertsOverlay() {
  return (
    <div className="empty-state grid-empty-state">
      <strong>該当するアラートはありません</strong>
      <span>検索条件を変更してください。</span>
    </div>
  );
}

function sortHeaderParameters(
  sortKey: AlertSort,
  activeSort: AlertSort,
  order: SortOrder,
  onSort: (sort: AlertSort) => void,
): ServerSortHeaderParameters {
  return { sortKey, activeSort, order, onSort };
}

export function AlertTable({
  items,
  loading,
  highlightedIds,
  sort,
  order,
  styleNonce,
  gridControlsTarget,
  onSort,
  onOpenComparison,
  onOpenDetail,
}: AlertTableProps) {
  const gridApiRef = useRef<GridApi<AlertListItem> | null>(null);
  const columnLayoutReadyRef = useRef(false);
  const columnLayoutSaveTimerRef = useRef<number | null>(null);
  const wideGridLayout = useMediaQuery("(min-width: 761px)");
  const [density, setDensity] = useState<GridDensity>(() => readGridDensity(window.localStorage));
  const [gridReady, setGridReady] = useState(false);
  const [visibleColumns, setVisibleColumns] = useState<Record<string, boolean>>(() => (
    Object.fromEntries(GRID_COLUMN_IDS.map((colId) => [colId, true]))
  ));

  const syncColumnVisibility = useCallback((api: GridApi<AlertListItem>) => {
    const nextVisibility: Record<string, boolean> = {};
    for (const column of api.getColumnState()) {
      nextVisibility[column.colId] = column.hide !== true;
    }
    setVisibleColumns(nextVisibility);
  }, []);

  const applyFixedColumnPinning = useCallback((api: GridApi<AlertListItem>) => {
    api.setColumnsPinned(
      [...GRID_PINNED_LEFT_COLUMN_IDS],
      wideGridLayout ? "left" : null,
    );
    api.setColumnsPinned(
      [...GRID_PINNED_RIGHT_COLUMN_IDS],
      wideGridLayout ? "right" : null,
    );
  }, [wideGridLayout]);

  const scheduleColumnLayoutSave = useCallback((api: GridApi<AlertListItem>) => {
    if (!columnLayoutReadyRef.current) return;
    if (columnLayoutSaveTimerRef.current !== null) {
      window.clearTimeout(columnLayoutSaveTimerRef.current);
    }
    columnLayoutSaveTimerRef.current = window.setTimeout(() => {
      columnLayoutSaveTimerRef.current = null;
      if (!columnLayoutReadyRef.current || gridApiRef.current !== api) return;
      writeGridColumnLayout(
        window.localStorage,
        api.getColumnState().flatMap((column) => {
          if (typeof column.width !== "number" || !Number.isFinite(column.width)) return [];
          return [{
            colId: column.colId,
            width: column.width,
            hide: FIXED_COLUMN_IDS.has(column.colId) ? false : column.hide === true,
          }];
        }),
      );
      syncColumnVisibility(api);
    }, 0);
  }, [syncColumnVisibility]);

  const handleGridReady = useCallback((event: GridReadyEvent<AlertListItem>) => {
    gridApiRef.current = event.api;
    columnLayoutReadyRef.current = false;
    const storedLayout = readGridColumnLayout(window.localStorage, GRID_LAYOUT_COLUMN_ID_SET);
    if (storedLayout !== null) {
      const hasLegacyTimeFrameColumn = storedLayout.some(
        (column) => column.colId === LEGACY_TIME_FRAME_SIDES_COLUMN_ID,
      );
      const hasNarrowTimeFrameColumn = storedLayout.some(
        (column) => column.colId.startsWith("tf_") && column.width < TIME_FRAME_ANALYSIS_MIN_WIDTH,
      );
      const hasMissingLowerTimeFrameColumn = ["tf_m15", "tf_m5"].some(
        (colId) => !storedLayout.some((column) => column.colId === colId),
      );
      const hasMissingEma200DistanceColumn = !storedLayout.some(
        (column) => column.colId === "ema200_distance",
      );
      const hasMissingCurrencyStrengthColumn = !storedLayout.some(
        (column) => column.colId === "currency_strength",
      );
      const hasMissingPriceMovementColumn = !storedLayout.some(
        (column) => column.colId === "price_movement",
      );
      const restoredLayout = includePriceMovementColumn(
        includeCurrencyStrengthColumn(
          includeEma200DistanceColumn(
            includeTimeFrameColumn(
              includeLowerTimeFrameColumns(migrateLegacyTimeFrameColumns(storedLayout)),
            ),
          ),
        ),
      );
      event.api.applyColumnState({
        state: restoredLayout.map((column) => ({
          ...column,
          hide: FIXED_COLUMN_IDS.has(column.colId) ? false : column.hide,
        })),
        applyOrder: true,
      });
      if (hasLegacyTimeFrameColumn || hasMissingLowerTimeFrameColumn || hasNarrowTimeFrameColumn
        || hasMissingEma200DistanceColumn || hasMissingCurrencyStrengthColumn || hasMissingPriceMovementColumn) {
        writeGridColumnLayout(
          window.localStorage,
          restoredLayout.map((column) => ({
            ...column,
            hide: FIXED_COLUMN_IDS.has(column.colId) ? false : column.hide,
          })),
        );
      }
    }
    event.api.setColumnsVisible([...FIXED_COLUMN_IDS], true);
    applyFixedColumnPinning(event.api);
    columnLayoutReadyRef.current = true;
    syncColumnVisibility(event.api);
    setGridReady(true);
  }, [applyFixedColumnPinning, syncColumnVisibility]);

  const handleColumnMoved = useCallback((event: ColumnMovedEvent<AlertListItem>) => {
    if (event.finished && event.source === "uiColumnMoved") scheduleColumnLayoutSave(event.api);
  }, [scheduleColumnLayoutSave]);

  const handleColumnResized = useCallback((event: ColumnResizedEvent<AlertListItem>) => {
    if (
      event.finished
      && (event.source === "uiColumnResized" || event.source === "autosizeColumns")
    ) {
      scheduleColumnLayoutSave(event.api);
    }
  }, [scheduleColumnLayoutSave]);

  const handleColumnVisible = useCallback((event: ColumnVisibleEvent<AlertListItem>) => {
    scheduleColumnLayoutSave(event.api);
  }, [scheduleColumnLayoutSave]);

  const changeDensity = useCallback((fromDensity: GridDensity) => {
    setDensity(fromDensity);
    writeGridDensity(window.localStorage, fromDensity);
  }, []);

  const toggleColumn = useCallback((fromColId: string, fromVisible: boolean) => {
    if (FIXED_COLUMN_IDS.has(fromColId)) return;
    gridApiRef.current?.setColumnsVisible([fromColId], fromVisible);
  }, []);

  const resetColumnLayout = useCallback(() => {
    const api = gridApiRef.current;
    if (api === null) return;
    if (columnLayoutSaveTimerRef.current !== null) {
      window.clearTimeout(columnLayoutSaveTimerRef.current);
      columnLayoutSaveTimerRef.current = null;
    }
    columnLayoutReadyRef.current = false;
    clearGridColumnLayout(window.localStorage);
    api.resetColumnState();
    api.setColumnsVisible([...GRID_COLUMN_IDS], true);
    applyFixedColumnPinning(api);
    columnLayoutReadyRef.current = true;
    syncColumnVisibility(api);
  }, [applyFixedColumnPinning, syncColumnVisibility]);

  useEffect(() => () => {
    if (columnLayoutSaveTimerRef.current !== null) {
      window.clearTimeout(columnLayoutSaveTimerRef.current);
    }
  }, []);

  useEffect(() => {
    const api = gridApiRef.current;
    if (api !== null) applyFixedColumnPinning(api);
  }, [applyFixedColumnPinning]);

  const columnOptions = useMemo<GridColumnOption[]>(() => (
    CONFIGURABLE_COLUMNS.map((column) => ({
      ...column,
      visible: visibleColumns[column.colId] !== false,
    }))
  ), [visibleColumns]);

  let gridHeaderHeight = density === "compact" ? 28 : 32;
  if (!wideGridLayout) gridHeaderHeight += 8;

  const getRowClass = useCallback((params: RowClassParams<AlertListItem>) => {
    if (params.data && highlightedIds?.has(params.data.id)) return "alert-row-new";
    return undefined;
  }, [highlightedIds]);

  const ActionCell = useCallback((params: ICellRendererParams<AlertListItem>) => {
    const alert = dataFrom(params);
    if (!alert) return null;
    return (
      <div
        aria-label={`${alert.symbol_name} ${alert.side} ${alert.jst_time_text} の操作`}
        role="group"
        style={{ alignItems: "center", display: "flex", gap: "6px" }}
      >
        <button
          aria-label={`${alert.symbol_name} ${alert.side} ${alert.jst_time_text} のTIMEFRAME COMPARISONを表示`}
          className="secondary-button detail-open-button"
          type="button"
          onClick={(event) => onOpenComparison(alert.id, event.currentTarget)}
        >
          TF比較
        </button>
        <button
          aria-label={`${alert.symbol_name} ${alert.side} ${alert.jst_time_text} の詳細を表示`}
          className="secondary-button detail-open-button"
          type="button"
          onClick={(event) => onOpenDetail(alert.id, event.currentTarget)}
        >
          詳細
        </button>
      </div>
    );
  }, [onOpenComparison, onOpenDetail]);

  const columnDefs = useMemo<ColDef<AlertListItem>[]>(() => [
    {
      colId: "jst_time",
      field: "jst_time_text",
      headerName: "JST日時",
      initialPinned: "left",
      initialWidth: 180,
      lockPinned: true,
      lockPosition: "left",
      suppressMovable: true,
      headerComponent: ServerSortHeader,
      headerComponentParams: sortHeaderParameters("jst_time", sort, order, onSort),
      cellRenderer: DateCell,
    },
    {
      colId: "symbol_name",
      field: "symbol_name",
      headerName: "通貨",
      initialPinned: "left",
      initialWidth: 135,
      lockPinned: true,
      lockPosition: "left",
      suppressMovable: true,
      headerComponent: ServerSortHeader,
      headerComponentParams: sortHeaderParameters("symbol_name", sort, order, onSort),
      cellRenderer: SymbolCell,
    },
    {
      colId: "time_frame",
      field: "time_frame_text",
      headerName: "時間足",
      initialPinned: "left",
      initialWidth: TIME_FRAME_COLUMN_WIDTH,
      minWidth: 72,
      lockPinned: true,
      lockPosition: "left",
      suppressMovable: true,
      headerComponent: ServerSortHeader,
      headerComponentParams: sortHeaderParameters("time_frame", sort, order, onSort),
      cellRenderer: TimeFrameCell,
    },
    {
      colId: "side",
      field: "side",
      headerName: "方向",
      initialPinned: "left",
      initialWidth: 130,
      minWidth: 120,
      lockPinned: true,
      lockPosition: "left",
      suppressMovable: true,
      headerComponent: ServerSortHeader,
      headerComponentParams: sortHeaderParameters("side", sort, order, onSort),
      cellRenderer: SideCell,
    },
    {
      colId: "currency_strength",
      headerName: "通貨強弱",
      initialWidth: currencyStrengthColumnWidth,
      minWidth: 200,
      cellRenderer: CurrencyStrengthGridCell,
    },
    {
      colId: "ema200_distance",
      field: "close_ema200_diff_pips",
      headerName: "EMA200距離",
      initialWidth: ema200DistanceColumnWidth,
      minWidth: 144,
      cellRenderer: Ema200DistanceGridCell,
    },
    {
      colId: "price_movement",
      headerName: "値動き",
      initialWidth: priceMovementColumnWidth,
      minWidth: 140,
      sortable: false,
      cellRenderer: PriceMovementGridCell,
    },
    {
      colId: "source_mode",
      field: "source_mode",
      headerName: "実行モード",
      initialWidth: 110,
      cellRenderer: SourceModeCell,
    },
    {
      colId: "judgement",
      headerName: "判定",
      initialWidth: 300,
      minWidth: 220,
      cellRenderer: JudgementCell,
    },
    {
      colId: "h1_structure_rank",
      field: "h1_structure_rank",
      headerName: "構造・波動",
      initialWidth: 145,
      headerComponent: ServerSortHeader,
      headerComponentParams: sortHeaderParameters("h1_structure_rank", sort, order, onSort),
      cellRenderer: StructureCell,
    },
    ...TIME_FRAME_ANALYSIS_COLUMNS.map((column): ColDef<AlertListItem> => ({
      colId: column.colId,
      headerName: column.timeFrame,
      initialWidth: TIME_FRAME_ANALYSIS_COLUMN_WIDTH,
      minWidth: TIME_FRAME_ANALYSIS_MIN_WIDTH,
      cellRenderer: timeFrameAnalysisCell(column),
    })),
    {
      colId: "h1_direction_alignment",
      field: "h1_direction_alignment_state",
      headerName: "H1方向ルール",
      initialWidth: 230,
      minWidth: 210,
      cellRenderer: H1DirectionAlignmentCell,
    },
    {
      colId: "is_w1_aligned",
      field: "w1_confirmation_state",
      headerName: "W1確認",
      initialWidth: 210,
      minWidth: 190,
      headerComponent: ServerSortHeader,
      headerComponentParams: sortHeaderParameters("w1_confirmation_state", sort, order, onSort),
      cellRenderer: W1ConfirmationCell,
    },
    {
      colId: "risk_pips",
      field: "risk_pips",
      headerName: "Risk / Spread",
      initialWidth: 135,
      headerComponent: ServerSortHeader,
      headerComponentParams: sortHeaderParameters("risk_pips", sort, order, onSort),
      cellRenderer: RiskCell,
    },
    {
      colId: "entry_result",
      field: "entry_result",
      headerName: "ENTRY",
      initialWidth: 105,
      headerComponent: ServerSortHeader,
      headerComponentParams: sortHeaderParameters("entry_result", sort, order, onSort),
      cellRenderer: EntryCell,
    },
    {
      colId: "detail",
      headerName: "操作",
      initialPinned: "right",
      initialWidth: 190,
      minWidth: 180,
      lockPinned: true,
      lockPosition: "right",
      suppressMovable: true,
      cellRenderer: ActionCell,
    },
  ], [ActionCell, onSort, order, sort]);

  const gridControls = (
    <GridControls
      columns={columnOptions}
      density={density}
      layoutReady={gridReady}
      onDensityChange={changeDensity}
      onResetLayout={resetColumnLayout}
      onToggleColumn={toggleColumn}
    />
  );
  let renderedGridControls: ReactNode = gridControls;
  if (gridControlsTarget === null) renderedGridControls = null;
  else if (gridControlsTarget !== undefined) {
    renderedGridControls = createPortal(gridControls, gridControlsTarget);
  }

  return (
    <div
      className="grid-view"
      role="region"
      aria-label="ZigZagElliotアラート検索結果"
      aria-busy={loading}
    >
      {renderedGridControls}
      <div className={`alert-grid density-${density}`}>
        <AgGridReact<AlertListItem>
          animateRows={false}
          columnDefs={columnDefs}
          defaultColDef={{
            filter: false,
            resizable: true,
            sortable: false,
            suppressHeaderMenuButton: true,
          }}
          domLayout="normal"
          ensureDomOrder
          getRowId={({ data }) => String(data.id)}
          getRowClass={getRowClass}
          headerHeight={gridHeaderHeight}
          maintainColumnOrder
          modules={GRID_MODULES}
          noRowsOverlayComponent={NoAlertsOverlay}
          onColumnMoved={handleColumnMoved}
          onColumnResized={handleColumnResized}
          onColumnVisible={handleColumnVisible}
          onGridPreDestroyed={() => {
            if (columnLayoutSaveTimerRef.current !== null) {
              window.clearTimeout(columnLayoutSaveTimerRef.current);
              columnLayoutSaveTimerRef.current = null;
            }
            columnLayoutReadyRef.current = false;
            gridApiRef.current = null;
            setGridReady(false);
          }}
          onGridReady={handleGridReady}
          pagination={false}
          rowData={items}
          rowHeight={density === "compact" ? 72 : 88}
          styleNonce={styleNonce}
          suppressColumnVirtualisation
          theme={alertGridTheme}
        />
      </div>
    </div>
  );
}

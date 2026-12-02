// Declares only what telemetry.ts imports from web-vitals, so the golden compiles without npm.
declare module "web-vitals" {
  export type ReportHandler = (metric: { name: string; value: number }) => void;
  export function onLCP(onReport: ReportHandler): void;
  export function onINP(onReport: ReportHandler): void;
  export function onCLS(onReport: ReportHandler): void;
  export function onFCP(onReport: ReportHandler): void;
  export function onTTFB(onReport: ReportHandler): void;
}

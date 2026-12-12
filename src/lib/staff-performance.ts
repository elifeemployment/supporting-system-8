import type { Json } from "@/integrations/supabase/types";

export type StaffPerformanceJob = {
  id: string;
  job_id: string;
  job_title: string;
  start_date: string | null;
  end_date: string | null;
  work_status: string;
  remarks: string | null;
  status_updated_at: string | null;
  approved_cash_amount: number;
  approved_points_amount: number;
  reward_approved_at: string | null;
  applied_at: string;
};

export type StaffPerformanceSummary = {
  totalClaimed: number;
  completedCount: number;
  inProgressCount: number;
  unableToCompleteCount: number;
  completionRate: number;
  totalCashEarned: number;
  totalPointsEarned: number;
  recentJobs: StaffPerformanceJob[];
};

export type StaffPerformanceAggregateRow = {
  total_claimed: number;
  completed_count: number;
  in_progress_count: number;
  unable_to_complete_count: number;
  total_cash_earned: number;
  total_points_earned: number;
  recent_jobs: Json;
};

function safeCount(value: number | undefined): number {
  return typeof value === "number" && Number.isFinite(value) ? Math.max(0, Math.trunc(value)) : 0;
}

function safeAmount(value: number | undefined): number {
  return typeof value === "number" && Number.isFinite(value) ? Math.max(0, value) : 0;
}

function readString(record: { [key: string]: Json | undefined }, key: string): string | null {
  const value = record[key];
  return typeof value === "string" ? value : null;
}

function readAmount(record: { [key: string]: Json | undefined }, key: string): number {
  const value = record[key];
  return typeof value === "number" && Number.isFinite(value) ? Math.max(0, value) : 0;
}

function parseRecentJob(value: Json): StaffPerformanceJob | null {
  if (typeof value !== "object" || value === null || Array.isArray(value)) return null;

  const id = readString(value, "id");
  const jobId = readString(value, "job_id");
  const appliedAt = readString(value, "applied_at");
  if (!id || !jobId || !appliedAt) return null;

  return {
    id,
    job_id: jobId,
    job_title: readString(value, "job_title") ?? "Untitled job",
    start_date: readString(value, "start_date"),
    end_date: readString(value, "end_date"),
    work_status: readString(value, "work_status") ?? "assigned",
    remarks: readString(value, "remarks"),
    status_updated_at: readString(value, "status_updated_at"),
    approved_cash_amount: readAmount(value, "approved_cash_amount"),
    approved_points_amount: readAmount(value, "approved_points_amount"),
    reward_approved_at: readString(value, "reward_approved_at"),
    applied_at: appliedAt,
  };
}

export function normalizeStaffPerformance(
  row: StaffPerformanceAggregateRow | null,
): StaffPerformanceSummary {
  const totalClaimed = safeCount(row?.total_claimed);
  const completedCount = safeCount(row?.completed_count);
  const recentJobs = Array.isArray(row?.recent_jobs)
    ? row.recent_jobs.map(parseRecentJob).filter((job): job is StaffPerformanceJob => job !== null)
    : [];

  return {
    totalClaimed,
    completedCount,
    inProgressCount: safeCount(row?.in_progress_count),
    unableToCompleteCount: safeCount(row?.unable_to_complete_count),
    completionRate: totalClaimed > 0 ? Math.round((completedCount / totalClaimed) * 100) : 0,
    totalCashEarned: safeAmount(row?.total_cash_earned),
    totalPointsEarned: safeCount(row?.total_points_earned),
    recentJobs,
  };
}
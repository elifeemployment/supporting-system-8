import { describe, expect, it } from "vitest";

import { normalizeStaffPerformance, type StaffPerformanceAggregateRow } from "./staff-performance";

describe("staff performance summaries", () => {
  it("calculates completion rate from all claims and retains approved reward totals", () => {
    const row: StaffPerformanceAggregateRow = {
      total_claimed: 5,
      completed_count: 2,
      in_progress_count: 2,
      unable_to_complete_count: 1,
      total_cash_earned: 1250,
      total_points_earned: 40,
      recent_jobs: [
        {
          id: "application-1",
          job_id: "job-1",
          job_title: "Community survey",
          start_date: "2026-12-01",
          end_date: "2026-12-03",
          work_status: "completed",
          remarks: "Survey submitted",
          status_updated_at: "2026-12-03T10:00:00Z",
          approved_cash_amount: 1250,
          approved_points_amount: 40,
          reward_approved_at: "2026-12-04T10:00:00Z",
          applied_at: "2026-12-01T08:00:00Z",
        },
      ],
    };

    const summary = normalizeStaffPerformance(row);

    expect(summary.completionRate).toBe(40);
    expect(summary.completedCount).toBe(2);
    expect(summary.inProgressCount).toBe(2);
    expect(summary.unableToCompleteCount).toBe(1);
    expect(summary.totalCashEarned).toBe(1250);
    expect(summary.totalPointsEarned).toBe(40);
    expect(summary.recentJobs[0]?.remarks).toBe("Survey submitted");
  });

  it("returns a zeroed summary when a staff member has no claims", () => {
    const summary = normalizeStaffPerformance(null);

    expect(summary.totalClaimed).toBe(0);
    expect(summary.completionRate).toBe(0);
    expect(summary.totalCashEarned).toBe(0);
    expect(summary.recentJobs).toEqual([]);
  });
});
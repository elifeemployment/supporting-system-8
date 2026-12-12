CREATE INDEX IF NOT EXISTS job_applications_staff_history_idx
  ON public.job_applications (staff_id, created_at DESC, id DESC);

CREATE OR REPLACE FUNCTION public.get_staff_performance(_staff_ids uuid[])
RETURNS TABLE (
  staff_id uuid,
  total_claimed bigint,
  completed_count bigint,
  in_progress_count bigint,
  unable_to_complete_count bigint,
  total_cash_earned numeric,
  total_points_earned bigint,
  recent_jobs jsonb
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT (
    public.has_role(auth.uid(), 'super_admin'::public.app_role)
    OR public.has_permission(auth.uid(), 'staff:view'::public.admin_permission)
  ) THEN
    RAISE EXCEPTION 'You do not have permission to view staff performance.'
      USING ERRCODE = '42501';
  END IF;

  RETURN QUERY
  WITH requested_staff AS (
    SELECT DISTINCT unnest(COALESCE(_staff_ids, ARRAY[]::uuid[])) AS staff_id
  ),
  target_staff AS (
    SELECT requested_staff.staff_id
    FROM requested_staff
    INNER JOIN public.staff_members ON staff_members.user_id = requested_staff.staff_id
  ),
  summary AS (
    SELECT
      applications.staff_id,
      count(*)::bigint AS total_claimed,
      count(*) FILTER (WHERE applications.work_status = 'completed')::bigint AS completed_count,
      count(*) FILTER (WHERE applications.work_status IN ('assigned', 'in_progress'))::bigint AS in_progress_count,
      count(*) FILTER (WHERE applications.work_status = 'unable_to_complete')::bigint AS unable_to_complete_count,
      COALESCE(sum(CASE WHEN applications.reward_approved_at IS NOT NULL THEN COALESCE(applications.approved_cash_amount, 0) ELSE 0 END), 0)::numeric AS total_cash_earned,
      COALESCE(sum(CASE WHEN applications.reward_approved_at IS NOT NULL THEN applications.approved_points_amount ELSE 0 END), 0)::bigint AS total_points_earned
    FROM public.job_applications AS applications
    INNER JOIN target_staff ON target_staff.staff_id = applications.staff_id
    GROUP BY applications.staff_id
  ),
  ranked_jobs AS (
    SELECT
      applications.staff_id,
      applications.id,
      applications.job_id,
      applications.work_status,
      applications.remarks,
      applications.status_updated_at,
      applications.approved_cash_amount,
      applications.approved_points_amount,
      applications.reward_approved_at,
      applications.created_at,
      jobs.title AS job_title,
      jobs.start_date,
      jobs.end_date,
      row_number() OVER (
        PARTITION BY applications.staff_id
        ORDER BY applications.created_at DESC, applications.id DESC
      ) AS row_number
    FROM public.job_applications AS applications
    INNER JOIN target_staff ON target_staff.staff_id = applications.staff_id
    LEFT JOIN public.jobs AS jobs ON jobs.id = applications.job_id
  ),
  recent AS (
    SELECT
      ranked_jobs.staff_id,
      jsonb_agg(
        jsonb_build_object(
          'id', ranked_jobs.id,
          'job_id', ranked_jobs.job_id,
          'job_title', COALESCE(ranked_jobs.job_title, 'Untitled job'),
          'start_date', ranked_jobs.start_date,
          'end_date', ranked_jobs.end_date,
          'work_status', ranked_jobs.work_status,
          'remarks', ranked_jobs.remarks,
          'status_updated_at', ranked_jobs.status_updated_at,
          'approved_cash_amount', CASE WHEN ranked_jobs.reward_approved_at IS NOT NULL THEN COALESCE(ranked_jobs.approved_cash_amount, 0) ELSE 0 END,
          'approved_points_amount', CASE WHEN ranked_jobs.reward_approved_at IS NOT NULL THEN ranked_jobs.approved_points_amount ELSE 0 END,
          'reward_approved_at', ranked_jobs.reward_approved_at,
          'applied_at', ranked_jobs.created_at
        ) ORDER BY ranked_jobs.created_at DESC, ranked_jobs.id DESC
      ) AS recent_jobs
    FROM ranked_jobs
    WHERE ranked_jobs.row_number <= 10
    GROUP BY ranked_jobs.staff_id
  )
  SELECT
    target_staff.staff_id,
    COALESCE(summary.total_claimed, 0)::bigint,
    COALESCE(summary.completed_count, 0)::bigint,
    COALESCE(summary.in_progress_count, 0)::bigint,
    COALESCE(summary.unable_to_complete_count, 0)::bigint,
    COALESCE(summary.total_cash_earned, 0)::numeric,
    COALESCE(summary.total_points_earned, 0)::bigint,
    COALESCE(recent.recent_jobs, '[]'::jsonb)
  FROM target_staff
  LEFT JOIN summary ON summary.staff_id = target_staff.staff_id
  LEFT JOIN recent ON recent.staff_id = target_staff.staff_id
  ORDER BY target_staff.staff_id;
END;
$function$;

REVOKE ALL ON FUNCTION public.get_staff_performance(uuid[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_staff_performance(uuid[]) TO authenticated;
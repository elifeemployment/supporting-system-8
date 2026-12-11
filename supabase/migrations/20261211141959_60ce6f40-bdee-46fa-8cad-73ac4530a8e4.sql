ALTER TABLE public.jobs
  ADD COLUMN IF NOT EXISTS cash_reward_amount numeric(12,2),
  ADD COLUMN IF NOT EXISTS cash_reward_variable boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS points_reward integer NOT NULL DEFAULT 0;

ALTER TABLE public.job_applications
  ADD COLUMN IF NOT EXISTS reward_approved_at timestamptz,
  ADD COLUMN IF NOT EXISTS reward_approved_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS approved_cash_amount numeric(12,2),
  ADD COLUMN IF NOT EXISTS approved_points_amount integer NOT NULL DEFAULT 0;

CREATE OR REPLACE FUNCTION public.validate_job_reward()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NEW.cash_reward_amount IS NOT NULL AND NEW.cash_reward_amount <= 0 THEN
    RAISE EXCEPTION 'A fixed cash reward must be greater than zero';
  END IF;
  IF NEW.cash_reward_variable AND NEW.cash_reward_amount IS NOT NULL THEN
    RAISE EXCEPTION 'A performance-based cash reward cannot have a fixed amount';
  END IF;
  IF NEW.points_reward < 0 THEN
    RAISE EXCEPTION 'Points reward cannot be negative';
  END IF;
  IF NOT NEW.cash_reward_variable AND NEW.cash_reward_amount IS NULL AND NEW.points_reward = 0 THEN
    RAISE EXCEPTION 'Choose a cash reward, a points reward, or both';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS jobs_validate_reward ON public.jobs;
CREATE TRIGGER jobs_validate_reward
BEFORE INSERT OR UPDATE OF cash_reward_amount, cash_reward_variable, points_reward ON public.jobs
FOR EACH ROW EXECUTE FUNCTION public.validate_job_reward();

CREATE TABLE public.staff_wallets (
  staff_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  cash_balance numeric(12,2) NOT NULL DEFAULT 0,
  point_balance integer NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT ON public.staff_wallets TO authenticated;
GRANT ALL ON public.staff_wallets TO service_role;
ALTER TABLE public.staff_wallets ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Staff and administrators can view wallets"
ON public.staff_wallets FOR SELECT TO authenticated
USING (
  (staff_id = auth.uid() AND public.has_role(auth.uid(), 'staff')
   AND EXISTS (SELECT 1 FROM public.staff_members sm WHERE sm.user_id = auth.uid() AND sm.is_active))
  OR public.has_role(auth.uid(), 'admin')
  OR public.has_role(auth.uid(), 'super_admin')
);
CREATE TRIGGER staff_wallets_updated_at
BEFORE UPDATE ON public.staff_wallets
FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

CREATE TABLE public.wallet_transactions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  staff_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  job_id uuid NOT NULL REFERENCES public.jobs(id) ON DELETE RESTRICT,
  job_application_id uuid NOT NULL REFERENCES public.job_applications(id) ON DELETE RESTRICT,
  wallet_type text NOT NULL,
  amount numeric(12,2) NOT NULL,
  approved_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (job_application_id, wallet_type)
);
GRANT SELECT ON public.wallet_transactions TO authenticated;
GRANT ALL ON public.wallet_transactions TO service_role;
ALTER TABLE public.wallet_transactions ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Staff and administrators can view wallet transactions"
ON public.wallet_transactions FOR SELECT TO authenticated
USING (
  (staff_id = auth.uid() AND public.has_role(auth.uid(), 'staff')
   AND EXISTS (SELECT 1 FROM public.staff_members sm WHERE sm.user_id = auth.uid() AND sm.is_active))
  OR public.has_role(auth.uid(), 'admin')
  OR public.has_role(auth.uid(), 'super_admin')
);
CREATE INDEX wallet_transactions_staff_created_idx
ON public.wallet_transactions (staff_id, created_at DESC);

CREATE OR REPLACE FUNCTION public.validate_wallet_transaction()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NEW.wallet_type NOT IN ('cash', 'points') THEN
    RAISE EXCEPTION 'Wallet type must be cash or points';
  END IF;
  IF NEW.amount <= 0 THEN
    RAISE EXCEPTION 'Wallet credit must be greater than zero';
  END IF;
  IF NEW.wallet_type = 'points' AND NEW.amount <> trunc(NEW.amount) THEN
    RAISE EXCEPTION 'Point credits must be whole numbers';
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER wallet_transactions_validate
BEFORE INSERT OR UPDATE ON public.wallet_transactions
FOR EACH ROW EXECUTE FUNCTION public.validate_wallet_transaction();

CREATE OR REPLACE FUNCTION public.approve_job_reward(
  _job_application_id uuid,
  _approver_id uuid,
  _approved_cash_amount numeric DEFAULT NULL
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  target_application public.job_applications%ROWTYPE;
  target_job public.jobs%ROWTYPE;
  cash_to_credit numeric(12,2) := 0;
  points_to_credit integer := 0;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id = _approver_id
      AND ur.role IN ('admin'::public.app_role, 'super_admin'::public.app_role)
  ) THEN
    RAISE EXCEPTION 'An administrator account is required';
  END IF;

  SELECT * INTO target_application
  FROM public.job_applications
  WHERE id = _job_application_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Job application not found';
  END IF;
  IF target_application.reward_approved_at IS NOT NULL THEN
    RETURN 'already_approved';
  END IF;
  IF target_application.work_status <> 'completed' THEN
    RAISE EXCEPTION 'Staff must mark the work completed before approval';
  END IF;

  SELECT * INTO target_job
  FROM public.jobs
  WHERE id = target_application.job_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Job not found';
  END IF;

  IF target_job.cash_reward_variable THEN
    IF _approved_cash_amount IS NULL OR _approved_cash_amount <= 0 THEN
      RAISE EXCEPTION 'Enter a positive approved cash amount';
    END IF;
    cash_to_credit := round(_approved_cash_amount, 2);
  ELSIF target_job.cash_reward_amount IS NOT NULL THEN
    IF _approved_cash_amount IS NOT NULL
      AND round(_approved_cash_amount, 2) <> target_job.cash_reward_amount THEN
      RAISE EXCEPTION 'The fixed cash reward cannot be changed during approval';
    END IF;
    cash_to_credit := target_job.cash_reward_amount;
  ELSIF _approved_cash_amount IS NOT NULL THEN
    RAISE EXCEPTION 'This job does not include a cash reward';
  END IF;

  points_to_credit := target_job.points_reward;
  IF cash_to_credit <= 0 AND points_to_credit <= 0 THEN
    RAISE EXCEPTION 'This job has no rewards to approve';
  END IF;

  INSERT INTO public.staff_wallets (staff_id)
  VALUES (target_application.staff_id)
  ON CONFLICT (staff_id) DO NOTHING;

  IF cash_to_credit > 0 THEN
    UPDATE public.staff_wallets
    SET cash_balance = cash_balance + cash_to_credit
    WHERE staff_id = target_application.staff_id;
    INSERT INTO public.wallet_transactions
      (staff_id, job_id, job_application_id, wallet_type, amount, approved_by)
    VALUES
      (target_application.staff_id, target_application.job_id, target_application.id, 'cash', cash_to_credit, _approver_id);
  END IF;

  IF points_to_credit > 0 THEN
    UPDATE public.staff_wallets
    SET point_balance = point_balance + points_to_credit
    WHERE staff_id = target_application.staff_id;
    INSERT INTO public.wallet_transactions
      (staff_id, job_id, job_application_id, wallet_type, amount, approved_by)
    VALUES
      (target_application.staff_id, target_application.job_id, target_application.id, 'points', points_to_credit, _approver_id);
  END IF;

  UPDATE public.job_applications
  SET reward_approved_at = now(),
      reward_approved_by = _approver_id,
      approved_cash_amount = cash_to_credit,
      approved_points_amount = points_to_credit
  WHERE id = target_application.id;

  RETURN 'approved';
END;
$$;
REVOKE ALL ON FUNCTION public.approve_job_reward(uuid, uuid, numeric) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.approve_job_reward(uuid, uuid, numeric) TO service_role;

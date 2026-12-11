CREATE INDEX IF NOT EXISTS job_applications_reward_approved_by_idx
ON public.job_applications (reward_approved_by);
CREATE INDEX IF NOT EXISTS wallet_transactions_approved_by_idx
ON public.wallet_transactions (approved_by);
CREATE INDEX IF NOT EXISTS wallet_transactions_job_id_idx
ON public.wallet_transactions (job_id);

DROP POLICY IF EXISTS "Staff and administrators can view wallets" ON public.staff_wallets;
CREATE POLICY "Staff and administrators can view wallets"
ON public.staff_wallets FOR SELECT TO authenticated
USING (
  (staff_id = (select auth.uid())
   AND (select public.has_role((select auth.uid()), 'staff'))
   AND EXISTS (
     SELECT 1 FROM public.staff_members sm
     WHERE sm.user_id = (select auth.uid()) AND sm.is_active
   ))
  OR (select public.has_role((select auth.uid()), 'admin'))
  OR (select public.has_role((select auth.uid()), 'super_admin'))
);

DROP POLICY IF EXISTS "Staff and administrators can view wallet transactions" ON public.wallet_transactions;
CREATE POLICY "Staff and administrators can view wallet transactions"
ON public.wallet_transactions FOR SELECT TO authenticated
USING (
  (staff_id = (select auth.uid())
   AND (select public.has_role((select auth.uid()), 'staff'))
   AND EXISTS (
     SELECT 1 FROM public.staff_members sm
     WHERE sm.user_id = (select auth.uid()) AND sm.is_active
   ))
  OR (select public.has_role((select auth.uid()), 'admin'))
  OR (select public.has_role((select auth.uid()), 'super_admin'))
);
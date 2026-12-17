-- Accountant Share Tokens: expiring read-only links for accountant Tax Pack review
CREATE TABLE IF NOT EXISTS public.accountant_share_tokens (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  token_hash text NOT NULL UNIQUE,
  fy_label text NOT NULL,
  expires_at timestamptz NOT NULL,
  revoked_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_accountant_share_tokens_user_id
  ON public.accountant_share_tokens(user_id);

ALTER TABLE public.accountant_share_tokens ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can view their own share tokens"
  ON public.accountant_share_tokens;
CREATE POLICY "Users can view their own share tokens"
  ON public.accountant_share_tokens
  FOR SELECT
  USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "Users can create their own share tokens"
  ON public.accountant_share_tokens;
CREATE POLICY "Users can create their own share tokens"
  ON public.accountant_share_tokens
  FOR INSERT
  WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "Users can revoke their own share tokens"
  ON public.accountant_share_tokens;
CREATE POLICY "Users can revoke their own share tokens"
  ON public.accountant_share_tokens
  FOR UPDATE
  USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);

NOTIFY pgrst, 'reload schema';

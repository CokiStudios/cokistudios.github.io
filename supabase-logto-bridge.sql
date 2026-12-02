-- ═══════════════════════════════════════════════════════════════════════════
-- 🔐 COKI STUDIOS CS ID — LOGTO ↔ SUPABASE UUID IDENTITY BRIDGE
-- Preserva los UUID existentes de Supabase Auth, RLS, Forkar, Eco Hub y CSMS
-- Proyecto Supabase: cmkumxprmmhuinxfppxl
-- Tenant Logto: lz8zq0 (https://lz8zq0.logto.app/)
-- ═══════════════════════════════════════════════════════════════════════════

CREATE TABLE IF NOT EXISTS public.cs_logto_identities (
    logto_sub text PRIMARY KEY,
    supabase_user_id uuid NOT NULL,
    email text,
    full_name text,
    avatar_url text,
    provider text NOT NULL DEFAULT 'logto',
    created_at timestamp with time zone NOT NULL DEFAULT now(),
    updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_cs_logto_identities_supabase_uid
    ON public.cs_logto_identities (supabase_user_id);

CREATE INDEX IF NOT EXISTS idx_cs_logto_identities_email
    ON public.cs_logto_identities (lower(email));

ALTER TABLE public.cs_logto_identities ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can view their own Logto identity link" ON public.cs_logto_identities;
CREATE POLICY "Users can view their own Logto identity link"
    ON public.cs_logto_identities
    FOR SELECT
    USING (auth.uid() = supabase_user_id);

-- Helper RPC (opcional para consultas desde el propio cliente autenticado)
CREATE OR REPLACE FUNCTION public.get_my_logto_identity()
RETURNS SETOF public.cs_logto_identities
LANGUAGE sql
STABLE
SECURITY INVOKER
AS $$
    SELECT *
    FROM public.cs_logto_identities
    WHERE supabase_user_id = auth.uid();
$$;

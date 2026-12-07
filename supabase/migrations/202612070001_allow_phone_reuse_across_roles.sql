-- Permit one phone number to be used for separate account roles
-- while preventing duplicate phone numbers within the same role.
-- Existing profiles and auth users are preserved.
ALTER TABLE public.profiles
  DROP CONSTRAINT IF EXISTS profiles_phone_key;

CREATE UNIQUE INDEX IF NOT EXISTS profiles_phone_role_key
  ON public.profiles (phone, role)
  WHERE phone IS NOT NULL;

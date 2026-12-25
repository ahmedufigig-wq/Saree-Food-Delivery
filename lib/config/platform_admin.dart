/// Single mailbox allowed to open the platform administration console.
/// Keep this value in sync with public.platform_admin_email() in Supabase.
const String platformAdminEmail = 'ahmed2756785@gmail.com';

bool isPlatformAdminEmail(String? email) =>
    email != null && email.trim().toLowerCase() == platformAdminEmail.toLowerCase();

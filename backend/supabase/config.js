/* Public browser config only. Never use a service_role key here. */
export const GBO_SUPABASE_URL = 'https://YOUR-PROJECT.supabase.co';
export const GBO_SUPABASE_PUBLIC_KEY = 'YOUR_PUBLIC_ANON_OR_PUBLISHABLE_KEY';
export const GBO_SUPABASE_CONFIGURED = !GBO_SUPABASE_URL.includes('YOUR-PROJECT') && !GBO_SUPABASE_PUBLIC_KEY.includes('YOUR_PUBLIC_') && GBO_SUPABASE_URL.startsWith('https://') && GBO_SUPABASE_PUBLIC_KEY.length > 20;

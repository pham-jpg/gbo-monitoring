/* Public browser config only. The publishable key is intended for browser use.
 * Never place a Supabase secret/service_role key in this file or any browser bundle.
 * Database access is still denied until reviewed schema and RLS policies are applied.
 */
export const GBO_SUPABASE_URL = 'https://sjofuyxwnrfnhhkxkdgt.supabase.co';
export const GBO_SUPABASE_PUBLIC_KEY = 'sb_publishable_GvWw09Pdx6P0MMPTG61UQA_XzNDwN_o';
export const GBO_SUPABASE_CONFIGURED =
  GBO_SUPABASE_URL.startsWith('https://') &&
  GBO_SUPABASE_PUBLIC_KEY.startsWith('sb_publishable_');

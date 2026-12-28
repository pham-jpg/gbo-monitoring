/* GBO Monitoring — Supabase Auth/Data integration starter.
 * NEVER place the service_role secret in this file or any browser bundle.
 */
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { GBO_SUPABASE_URL, GBO_SUPABASE_PUBLIC_KEY, GBO_SUPABASE_CONFIGURED } from './config.js';

if (!GBO_SUPABASE_CONFIGURED) console.warn('[GBO] Supabase is not configured. Edit backend/supabase/config.js.');

export const supabase = createClient(GBO_SUPABASE_URL, GBO_SUPABASE_PUBLIC_KEY, {
  auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true }
});
export async function signUpWithEmail(email, password, displayName) {
  const { data, error } = await supabase.auth.signUp({ email, password, options: { data: { display_name: displayName } } });
  if (error) throw error; return data;
}
export async function signInWithEmail(email, password) {
  const { data, error } = await supabase.auth.signInWithPassword({ email, password });
  if (error) throw error; return data;
}
export async function signOut() {
  const { error } = await supabase.auth.signOut(); if (error) throw error;
}
export async function getCurrentProfile() {
  const { data: { user }, error: authError } = await supabase.auth.getUser();
  if (authError) throw authError; if (!user) return null;
  const { data, error } = await supabase.from('profiles').select('id, display_name, role, organization').eq('id', user.id).single();
  if (error) throw error; return data;
}
export async function listFacilities() {
  const { data, error } = await supabase.from('facilities').select('id, code, name, facility_type, status, progress_percent, latitude, longitude').order('code');
  if (error) throw error; return data ?? [];
}
export async function createInspection(inspection) {
  const { data: { user }, error: authError } = await supabase.auth.getUser();
  if (authError) throw authError; if (!user) throw new Error('Authentication required');
  const { data, error } = await supabase.from('inspections').insert({ ...inspection, inspector_id: user.id }).select().single();
  if (error) throw error; return data;
}
export async function reportDefect(defect) {
  const { data: { user }, error: authError } = await supabase.auth.getUser();
  if (authError) throw authError; if (!user) throw new Error('Authentication required');
  const { data, error } = await supabase.from('defects').insert({ ...defect, reported_by: user.id }).select().single();
  if (error) throw error; return data;
}
/** Manager-only; RLS rejects non-manager callers. */
export async function listProfilesForManager() {
  const { data, error } = await supabase.from('profiles').select('id, display_name, role, organization, created_at').order('created_at', { ascending: true });
  if (error) throw error; return data ?? [];
}
/** Manager-only RPC; database checks caller role and blocks self-promotion. */
export async function setUserRole(targetUserId, role) {
  if (!['inspector', 'contractor', 'manager'].includes(role)) throw new Error('Unsupported approved role');
  const { data, error } = await supabase.rpc('manager_set_user_role', { target_user_id: targetUserId, new_role: role });
  if (error) throw error; return data;
}

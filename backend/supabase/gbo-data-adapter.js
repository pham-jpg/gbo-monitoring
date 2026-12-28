/* GBO Monitoring dashboard data adapter.
 * Supabase Auth + PostgreSQL RLS remain the authorization boundary.
 * No unrestricted inspection/defect updates are exposed here.
 */
import { GBO_SUPABASE_CONFIGURED } from './config.js';
import { supabase, getCurrentProfile, listFacilities, createInspection, reportDefect } from './client.js';

export function backendStatus() {
  return {
    configured: GBO_SUPABASE_CONFIGURED,
    mode: GBO_SUPABASE_CONFIGURED ? 'supabase' : 'local-demo',
    message: GBO_SUPABASE_CONFIGURED
      ? 'Supabase configured — data access is governed by Auth and RLS.'
      : 'Supabase not configured — browser demo/local data remains active.'
  };
}
function requireConfigured() {
  if (!GBO_SUPABASE_CONFIGURED) throw new Error('Set the Supabase URL and public key in backend/supabase/config.js first.');
}
export async function loadDashboardData() {
  requireConfigured();
  const profile = await getCurrentProfile();
  if (!profile) throw new Error('Sign in before loading shared project data.');
  const facilities = await listFacilities();
  const [inspectionResult, defectResult] = await Promise.all([
    supabase.from('inspections').select('id, facility_id, inspector_id, inspection_date, stage, checklist, test_results, notes, quality_score, acceptance_state').order('inspection_date', { ascending: false }),
    supabase.from('defects').select('id, facility_id, inspection_id, title, description, severity, status, assigned_to, location_note, due_date, created_at').order('created_at', { ascending: false })
  ]);
  if (inspectionResult.error) throw inspectionResult.error;
  if (defectResult.error) throw defectResult.error;
  return { profile, facilities, inspections: inspectionResult.data ?? [], defects: defectResult.data ?? [], loadedAt: new Date().toISOString() };
}
export async function addFacility(facility) {
  requireConfigured();
  const profile = await getCurrentProfile();
  if (!profile) throw new Error('Authentication required');
  if (!['inspector', 'manager'].includes(profile.role)) throw new Error('Facility creation requires inspector or manager access.');
  const payload = {
    code: String(facility.code ?? '').trim(),
    name: String(facility.name ?? '').trim(),
    facility_type: String(facility.facility_type ?? '').trim(),
    address: facility.address ? String(facility.address).trim() : null,
    latitude: facility.latitude ?? null, longitude: facility.longitude ?? null,
    status: facility.status ?? 'planned', progress_percent: Number(facility.progress_percent ?? 0),
    contractor_org: facility.contractor_org ?? null, created_by: profile.id
  };
  if (!payload.code || !payload.name || !payload.facility_type) throw new Error('Facility code, name and type are required.');
  const { data, error } = await supabase.from('facilities').insert(payload).select().single();
  if (error) throw error;
  return data;
}
export async function addInspection(inspection) {
  requireConfigured();
  return createInspection(inspection);
}
export async function addDefect(defect) {
  requireConfigured();
  const profile = await getCurrentProfile();
  if (!profile) throw new Error('Authentication required');
  if (!['inspector','manager','contractor'].includes(profile.role)) throw new Error('Defect reporting requires an approved operational role.');
  const payload = {
    facility_id: defect.facility_id,
    inspection_id: defect.inspection_id ?? null,
    title: String(defect.title ?? '').trim().slice(0,160),
    description: String(defect.description ?? '').trim().slice(0,1200),
    severity: ['low','medium','high','critical'].includes(defect.severity) ? defect.severity : 'medium',
    status: 'open',
    assigned_to: defect.assigned_to ?? null,
    location_note: String(defect.location_note ?? '').trim().slice(0,300) || null,
    due_date: defect.due_date || null,
    reported_by: profile.id
  };
  if (!payload.facility_id || !payload.title) throw new Error('Facility and defect title are required.');
  return reportDefect(payload);
}
export async function getFacilityDetails(facilityId) {
  requireConfigured();
  const [facility, inspections, defects] = await Promise.all([
    supabase.from('facilities').select('*').eq('id', facilityId).single(),
    supabase.from('inspections').select('*').eq('facility_id', facilityId).order('inspection_date', { ascending: false }),
    supabase.from('defects').select('*').eq('facility_id', facilityId).order('created_at', { ascending: false })
  ]);
  for (const result of [facility, inspections, defects]) if (result.error) throw result.error;
  return { facility: facility.data, inspections: inspections.data ?? [], defects: defects.data ?? [] };
}

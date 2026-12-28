-- GBO Monitoring — append-only audit trail triggers
-- Apply after schema.sql in Supabase SQL Editor.
-- Records row-level changes on facilities, inspections, and defects.
-- The client has no direct INSERT/UPDATE/DELETE grant on audit_events.

create or replace function public.capture_audit_event()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  entity_id_value uuid;
  action_value text;
  details_value jsonb;
begin
  if TG_OP = 'DELETE' then
    entity_id_value := OLD.id;
    action_value := 'DELETE';
    details_value := jsonb_build_object('before', to_jsonb(OLD));
  elsif TG_OP = 'INSERT' then
    entity_id_value := NEW.id;
    action_value := 'INSERT';
    details_value := jsonb_build_object('after', to_jsonb(NEW));
  else
    entity_id_value := NEW.id;
    action_value := 'UPDATE';
    details_value := jsonb_build_object('before', to_jsonb(OLD), 'after', to_jsonb(NEW));
  end if;

  insert into public.audit_events(actor_id, action, entity_type, entity_id, details)
  values (auth.uid(), action_value, TG_TABLE_NAME, entity_id_value, details_value);

  if TG_OP = 'DELETE' then return OLD; end if;
  return NEW;
end;
$$;

revoke all on function public.capture_audit_event() from public, anon, authenticated;

drop trigger if exists audit_facilities_changes on public.facilities;
create trigger audit_facilities_changes
after insert or update or delete on public.facilities
for each row execute function public.capture_audit_event();

drop trigger if exists audit_inspections_changes on public.inspections;
create trigger audit_inspections_changes
after insert or update or delete on public.inspections
for each row execute function public.capture_audit_event();

drop trigger if exists audit_defects_changes on public.defects;
create trigger audit_defects_changes
after insert or update or delete on public.defects
for each row execute function public.capture_audit_event();

-- Review retention and redact sensitive fields before production.
-- Test UPDATE/DELETE behavior and auth.uid() for admin/service operations.

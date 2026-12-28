/* GBO Monitoring Supabase bridge.
 * Safe browser-side client: uses only project URL + public/publishable key.
 * Never place service_role, DB passwords, or other privileged secrets here.
 * Existing dashboard workflows remain demo/local until each is migrated deliberately.
 */
(() => {
  'use strict';
  const CONFIG_KEY = 'gbo_supabase_public_config_v1';
  const state = { configured:false, client:null, user:null, checked:false, error:null };
  const readConfig = () => {
    try {
      const c = JSON.parse(localStorage.getItem(CONFIG_KEY) || '{}');
      const url = String(c.url || '').trim().replace(/\/$/, '');
      const key = String(c.key || '').trim();
      if (!/^https:\/\/[a-z0-9-]+\.supabase\.co$/i.test(url) || !key) return null;
      return {url,key};
    } catch { return null; }
  };
  const getClient = () => {
    if (state.client) return state.client;
    const c = readConfig();
    if (!c) { state.configured=false; return null; }
    if (!window.supabase?.createClient) throw new Error('Supabase SDK не загрузился');
    state.configured=true;
    state.client=window.supabase.createClient(c.url,c.key,{
      auth:{persistSession:true,autoRefreshToken:true,detectSessionInUrl:true}
    });
    return state.client;
  };
  const check = async () => {
    try {
      const client=getClient();
      if (!client) {state.checked=true;state.error='Backend не настроен. Сайт работает в demo/local режиме.';render();return {configured:false,error:state.error};}
      const {data,error}=await client.auth.getSession();
      if(error) throw error;
      state.user=data.session?.user||null;
      const assets=await client.from('assets').select('id',{head:true,count:'exact'});
      state.checked=true;
      state.error=assets.error ? assets.error.message : null;
      render();
      return {configured:true,authenticated:!!state.user,assetTableOk:!assets.error,error:state.error,count:assets.count??null};
    } catch(e) {state.checked=true;state.error=e.message||String(e);render();return {configured:state.configured,error:state.error};}
  };
  const signIn = async (email,password) => {
    const client=getClient(); if(!client) throw new Error('Сначала настройте Supabase URL и публичный ключ');
    const {data,error}=await client.auth.signInWithPassword({email,password});if(error)throw error;
    state.user=data.user;render();return data.user;
  };
  const signOut = async () => {
    const client=getClient();if(!client)return;
    const {error}=await client.auth.signOut();if(error)throw error;state.user=null;render();
  };
  const listAssets = async () => {
    const client=getClient();if(!client)throw new Error('Backend не настроен');
    const {data,error}=await client.from('assets').select('*').order('asset_code');
    if(error)throw error;return data;
  };
  const createInspection = async (record) => {
    const client=getClient();if(!client)throw new Error('Backend не настроен');
    const {data:{user},error:userError}=await client.auth.getUser();if(userError)throw userError;
    if(!user)throw new Error('Нужно войти в систему');
    const payload={...record,inspector_id:user.id};
    const {data,error}=await client.from('inspections').insert(payload).select().single();
    if(error)throw error;return data;
  };
  const render = () => {
    let box=document.getElementById('gbo-backend-status');
    if(!box){box=document.createElement('aside');box.id='gbo-backend-status';box.setAttribute('role','status');box.setAttribute('aria-live','polite');box.style.cssText='position:fixed;right:12px;bottom:12px;z-index:99999;max-width:min(360px,calc(100vw - 24px));padding:12px 14px;border:1px solid #35424b;border-radius:12px;background:#111b23;color:#dce7ef;font:13px/1.5 system-ui;box-shadow:0 6px 24px #0006';document.body.appendChild(box);}
    const msg=!state.configured?'Backend: не настроен · demo/local данные':state.user?'Backend: подключён · пользователь авторизован':'Backend: конфигурация найдена · проверка соединения';
    box.innerHTML='<strong>'+msg+'</strong><div style="opacity:.8;margin-top:3px">'+(state.error?String(state.error).replace(/[<>]/g,''): 'Существующие формы пока используют локальные/демо данные.')+'</div><button id="gbo-backend-check" type="button" style="margin-top:7px;padding:5px 9px;border-radius:6px;border:1px solid #52616c;background:#25323b;color:#fff;cursor:pointer">Проверить</button>';
    box.querySelector('#gbo-backend-check').onclick=check;
  };
  window.GBOBackend={readConfig,getClient,check,signIn,signOut,listAssets,createInspection,state};
  if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',render,{once:true});else render();
})();

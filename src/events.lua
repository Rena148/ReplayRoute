function rr.clear_probe()
    if rr.feedback==rr.probe then rr.feedback=nil end
    if status==rr.probe then status='' end
    rr.probe=''; rr.probe_exe=nil
end
local function sync_visible()
    obs.timer_remove(sync_visible)
    if loaded then capture_targets() end
end
local function request_sync()
    obs.timer_remove(sync_visible)
    obs.timer_add(sync_visible,50)
end
local function on_visibility_change(data)
    local source=obs.calldata_source(data,'source')
    local kind=source and (obs.obs_source_get_unversioned_id or obs.obs_source_get_id)(source)
    if kind=='monitor_capture' or kind=='window_capture' then rr.clear_probe() end
    if kind=='game_capture' then
        rr.clear_probe()
        local watch=watches[source_key(source)]
        if watch then watch.exe=nil end
        -- Source signals can arrive mid-transition. Read the final program scene
        -- on the next timer turn rather than entering the frontend from a signal.
        request_sync()
    end
end
local buffer_status='Not checked'
local function verify_buffer()
    obs.timer_remove(verify_buffer)
    buffer_status=obs.obs_frontend_replay_buffer_active() and 'Active' or 'Not active: check Settings > Output and the OBS log'
    note(tr('Replay Buffer: ','Búfer: ')..rr.translate(buffer_status),true)
end
local function start_buffer()
    obs.timer_remove(start_buffer)
    if auto_start_replay_buffer and not obs.obs_frontend_replay_buffer_active() then
        buffer_status='Start requested; awaiting confirmation'
        obs.timer_add(verify_buffer,3000)
        obs.obs_frontend_replay_buffer_start()
    else verify_buffer() end
end
-- Lua timers run on the graphics thread. Only the frontend can confirm
-- whether a particular save event is safe to finish on its UI thread.
local function saved_on_ui()
    if not obs.obs_in_task_thread or obs.OBS_TASK_UI==nil or obs.OBS_TASK_GRAPHICS==nil then return false end
    local ok,ui=pcall(obs.obs_in_task_thread,obs.OBS_TASK_UI)
    if not ok or not ui then return false end
    local known,video=pcall(obs.obs_in_task_thread,obs.OBS_TASK_GRAPHICS)
    return known and video==false
end
local function on_event(event)
    if event==obs.OBS_FRONTEND_EVENT_PROFILE_CHANGED then
        rr.session=nil;rr.last_dir=nil;rr.clear_probe();rr.update_base()
    elseif event==obs.OBS_FRONTEND_EVENT_REPLAY_BUFFER_SAVED then
        local p=obs.obs_frontend_get_last_replay()
        if p and p~='' and enqueue(p,saved_on_ui()) then process_queue() end
    elseif event==obs.OBS_FRONTEND_EVENT_REPLAY_BUFFER_STARTED then
        obs.timer_remove(start_buffer);obs.timer_remove(verify_buffer)
        buffer_status='Active'; note(tr('Replay Buffer active','Búfer activo'),true)
    elseif event==obs.OBS_FRONTEND_EVENT_REPLAY_BUFFER_STOPPED then
        obs.timer_remove(start_buffer);obs.timer_remove(verify_buffer)
        rr.session=nil;buffer_status='Stopped'; note(tr('Replay Buffer stopped','Búfer detenido'),true)
    elseif event==obs.OBS_FRONTEND_EVENT_SCENE_CHANGED or event==obs.OBS_FRONTEND_EVENT_SCENE_COLLECTION_CHANGED then
        rr.clear_probe()
        clear_watches()
        request_sync()
    elseif event==obs.OBS_FRONTEND_EVENT_FINISHED_LOADING then
        request_sync()
        obs.timer_remove(start_buffer)
        obs.timer_add(start_buffer,1000)
    end
end
function rr.health(base)
    if not base then rr.update_base();base=destination_base_dir end
    local source=rr.output()
    if base=='' then return tr('Waiting for OBS recording path','Esperando la ruta de grabación de OBS') end
    if not rr.local_path(base) then return tr('Drive unavailable. Use OBS folder.','Unidad no disponible. Usa la carpeta de OBS.') end
    if valid_base(source) and (source:sub(1,2):lower()~=base:sub(1,2):lower() or not same_volume(source,base)) then
        return tr('Different volumes. Use OBS folder.','Volúmenes distintos. Usa la carpeta de OBS.')
    end
    if not directory(base) then return tr('Folder will be created on save','La carpeta se creará al guardar') end
    if not valid_base(source) then return tr('Waiting for OBS recording path','Esperando la ruta de grabación de OBS') end
    return tr('Same-volume routing','Destino en el mismo volumen'),true
end
function rr.test_detection()
    rr.update_base()
    local exe,folder,why=detect()
    rr.probe_exe=exe~='' and not rr.exclusions[exe] and executable(exe) or nil
    local target=rr.sample_path(folder or default_folder,rr.layout,rr.template,nil,'',exe)
    local source=rr.source_name or ''
    if (rr.library_name or '')~='' then source=source..' · '..rr.library_name end
    rr.probe=tr('Test: ','Prueba: ')..(exe~='' and exe or '?')..' | '..rr.translate(why)..
        (source~='' and ' · '..source or '')..'\n'..
        tr('Destination: ','Destino: ')..(destination_base_dir~='' and target or '?')
    return rr.probe
end
function rr.translate(s)
    if not rr.es then return s end
    local reason=s:match('^(.-) %(matched existing folder%)$')
    if reason then return (rr.translations[reason] or reason)..' (carpeta existente)' end
    return rr.translations[s] or s:gsub('^Unregistered game: ','Juego sin registrar: ')
end
rr.translations={
    ['Excluded application']='Aplicación excluida',['Wrong or unavailable display']='Monitor distinto o no disponible',
    ['Not a full-screen game']='El juego no está en pantalla completa',
    ['Unregistered display application']='Aplicación de pantalla sin registrar',
    ['Active']='Activo',['Not checked']='Sin comprobar',['Stopped']='Detenido',
    ['Not active: check Settings > Output and the OBS log']='Inactivo: revisa Ajustes > Salida y el registro',
    ['Start requested; awaiting confirmation']='Inicio solicitado, esperando confirmación',
    ['Captured by Game Capture']='Captura de juego',['Captured by Window Capture']='Captura de ventana',
    ['Display Capture (experimental)']='Captura de pantalla (experimental)',
    ['Configured Game Capture target']='Objetivo de captura configurado',
    ['Recent Game Capture after Alt-Tab']='Captura reciente tras Alt-Tab',
    ['Recognized foreground window']='Ventana en primer plano reconocida',
    ['Multiple configured Game Capture targets']='Varios juegos configurados',
    ['Conflicting recent and configured games']='Conflicto entre juego reciente y configurado',
    ['Capture and foreground game disagree']='El juego capturado difiere del activo',
    ['Window Capture is capturing an unregistered window']='Ventana sin registrar',
    ['Ambiguous or unidentified live capture']='Captura ambigua o sin identificar',
    ['No capture target or recognized foreground game']='Sin captura ni juego activo reconocido'}

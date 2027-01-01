local function control(p,name) return obs.obs_properties_get(p,name) end
local function show(p,name,on) obs.obs_property_set_visible(control(p,name),not not on) end
local function label(p,name,text) obs.obs_property_set_description(control(p,name),text) end
local function choices(p,name,title,values)
    local list=obs.obs_properties_add_list(p,name,title,obs.OBS_COMBO_TYPE_LIST,obs.OBS_COMBO_FORMAT_STRING)
    for _,v in ipairs(values) do obs.obs_property_list_add_string(list,tr(v[2],v[3]),v[1]) end
    return list
end
local function text_field(p,name,en,es)
    return obs.obs_properties_add_text(p,name,tr(en,es),obs.OBS_TEXT_DEFAULT)
end
local function button(p,name,en,es,action)
    return obs.obs_properties_add_button(p,name,tr(en,es),function(props)
        rr.feedback=nil
        if settings_ref then action(settings_ref,props) end
        return refresh_ui(props)
    end)
end
local function value(s,name) return s and obs.obs_data_get_string(s,name) or '' end

local sections={
    home={'test_detection','refresh'},
    settings={'destination_base_dir','rr_folder_style','rr_name_style','rr_sample','auto_start_replay_buffer',
        'auto_create_game_folders','rr_fix_tail','rr_exclusions','rr_display','rr_language'},
    clips={'selected_clip','refresh'}
}
local function section(s)
    local name=value(s,'rr_section')
    if sections[name] then return name end
    if name=='games' then name=value(s,'rr_game_view') end
    if name=='rule' or name=='list' then return 'clips' end
    if name=='paths' or name=='detection' or name=='profiles' or name=='shortcuts' then return 'settings' end
    return 'home'
end

-- OBS can call a modified handler before script_update. Validate the
-- edited object, rather than a message left over from a previous keystroke.
local function show_status(p,s,summary)
    local view=section(s)
    local validation
    if view=='settings' then
        local _,rule_error=parse_rules(value(s,'game_rules_v2'))
        validation=rule_error or rr.preference_error(s) or ''
    end
    local message=report(view,validation,summary)
    label(p,'status_info',message)
    show(p,'status_info',message~='')
end

local function selected_item(s)
    local path=value(s,'selected_clip')
    if path=='' then return end
    for _,item in ipairs(queue) do
        if item.src==path and selectable(item) then return item end
    end
end
local function rule_exe(item)
    local exe=item and executable(item.exe)
    if exe and not exe:find('=') and not rr.exclusions[exe] then return exe end
end
local displayed_item
local function correction(s,remember)
    local item=selected_item(s)
    if not item or (displayed_item and displayed_item~=item) then
        reset_selection(s)
        note(tr('Select the clip again.','Vuelve a elegir el clip.'))
        return
    end
    local folder=extract_folder_name(value(s,'rr_clip_folder'))
    if not folder then
        note(tr('Enter a single folder name, e.g. Rocket League.','Escribe el nombre de una carpeta, por ejemplo Rocket League.'))
        return
    end
    if not loaded or not storage_ok or config_error~='' or present(item.dst) or item.file_id=='?' then return end
    if remember then
        local exe=rule_exe(item)
        if not exe then return end
        local rules,err=parse_rules(value(s,'game_rules_v2'))
        if not rules then note(err);return end
        rules[exe]=folder
        learned[exe]=nil
        obs.obs_data_set_string(s,'learned_games',rules_text(learned))
        obs.obs_data_set_string(s,'game_rules_v2',rules_text(rules))
        script_update(s)
        rr.clear_probe()
        note(tr('Future clips only · ','Solo clips nuevos · ')..exe..' → '..folder)
    elseif rr.assign(item,folder) then
        reset_selection(s)
        if persist() then flush_ready() end
    end
end

-- Capture the exact targets displayed to the user. A new replay, hotkey
-- or profile change can arrive before the next button press.
local probe_exe,undo_seq,undo_path,blocked_item,blocked_id,redirect_base
local function clip_info(p,s)
    local item=section(s)=='clips' and selected_item(s)
    displayed_item=item
    local ready=item and loaded and storage_ok and config_error=='' and not present(item.dst)
    local fix=ready and item.file_id~='?'
    show(p,'rr_clip_info',item)
    show(p,'rr_clip_folder',fix)
    show(p,'classify_clip',fix)
    show(p,'rr_rule_from_clip',fix and rule_exe(item))
    blocked_item=ready and item.phase=='blocked' and item or nil
    blocked_id,redirect_base=nil,nil
    if item then
        local info=item.src
        if present(item.reason) then info=info..'\n'..rr.translate(item.reason) end
        if present(item.origin_source) then info=info..' · '..item.origin_source end
        if present(item.error) then info=info..'\n'..item.error end
        if blocked_item then
            if item.file_id=='?' then
                blocked_id=rr.local_path(item.src) and rr.identity(item.src)
                info=info..'\n'..tr('Check the file at this path before confirming.','Comprueba el archivo de esta ruta antes de confirmar.')
            else
                local base=rr.current_base(item)
                if present(base) and key(base)~=key(rr.base(item)) then
                    redirect_base=base
                    info=info..'\n'..tr('Current destination · ','Destino actual · ')..base
                end
            end
        end
        label(p,'rr_clip_info',info)
    end
    show(p,'rr_confirm_file',blocked_id)
    show(p,'rr_redirect',redirect_base)
end
local function actions(p,view,summary)
    local clips=view=='clips'
    local last=summary and summary.last
    show(p,'rr_open',view=='home' and last)
    local exe=view=='home' and rr.probe~='' and executable(rr.probe_exe)
    probe_exe=exe and not exe:find('[,;]') and not rr.exclusions[exe] and exe or nil
    show(p,'rr_ignore',probe_exe)
    local counts=summary and summary.counts or {}
    local blocked=(counts.blocked or 0)>(counts.unverified or 0) or counts.undoing
    show(p,'retry_blocked',loaded and summary and (not storage_ok or blocked))
    label(p,'retry_blocked',storage_ok and tr('Retry blocked clips','Reintentar clips bloqueados')
        or tr('Retry saving queue','Reintentar guardar la cola'))
    undo_seq,undo_path=nil,nil
    if clips and last and storage_ok and rr.local_path(last.undo_from) and not exists(last.undo_from) then
        undo_seq,undo_path=last.seq or '0',last.src
        label(p,'undo',tr('Undo last move · ','Deshacer último movimiento · ')..get_filename_from_path(last.src))
    end
    show(p,'undo',undo_path)
end

local drawn_view
function rr.show_section(p,s,reconcile)
    local view=section(s)
    drawn_view=view
    local clips=view=='clips'
    if reconcile and clips then prune_missing_clips() end
    local summary=rr.panel_summary(view)
    for _,names in pairs(sections) do for _,name in ipairs(names) do show(p,name,false) end end
    for _,name in ipairs(sections[view]) do show(p,name,true) end
    local guide=view=='home' and tr('Test detection to preview the next destination without saving.',
        'Prueba la detección para ver el próximo destino sin guardar.')
        or clips and tr('Choose a clip and enter a game folder. Remember affects future clips only.',
            'Elige un clip y escribe la carpeta del juego. Recordar solo afecta a los clips nuevos.')
        or tr('Leave the destination empty to follow OBS. To ignore an app, enter its name, e.g. fpsaimtrainer.exe.',
            'Deja el destino vacío para seguir a OBS. Para ignorar una aplicación, escribe su nombre, por ejemplo fpsaimtrainer.exe.')
    label(p,'rr_guide',guide)
    if control(p,'game_rules_v2') then show(p,'game_rules_v2',view=='settings') end
    fill_selector(p,clips,summary)
    clip_info(p,s)
    actions(p,view,summary)
    rr.show_paths(p,nil,s)
    show_status(p,s,summary)
end
function rr.add_controls(p)
    local menu=choices(p,'rr_section',tr('Section','Sección'),{
        {'home','Home','Inicio'},{'settings','Settings','Configuración'},{'clips','Fix and undo','Corregir y deshacer'}})
    obs.obs_property_set_modified_callback(menu,function(props,_,s)
        if section(s)==drawn_view then return false end
        rr.feedback=nil
        rr.clear_probe()
        rr.show_section(props,s,true)
        return true
    end)
    obs.obs_properties_add_text(p,'status_info','',obs.OBS_TEXT_INFO)
    obs.obs_properties_add_text(p,'rr_guide','',obs.OBS_TEXT_INFO)
    button(p,'rr_open','Open last clip folder','Abrir carpeta del último clip',rr.open_last_folder)
    button(p,'test_detection','Test detection','Probar detección',rr.test_detection)
    button(p,'rr_ignore','Ignore this program','Ignorar este programa',function(s)
        if not probe_exe or rr.probe=='' or probe_exe~=rr.probe_exe then return end
        local raw=value(s,'rr_exclusions')
        local list=read_exclusions(raw)
        if not list then note(rr.preference_error(s));return end
        if not list[probe_exe] then
            obs.obs_data_set_string(s,'rr_exclusions',(raw~='' and raw..', ' or '')..probe_exe)
            script_update(s)
        end
        note(tr('Ignored · ','Se ignorará · ')..probe_exe)
        rr.clear_probe()
    end)
    obs.obs_properties_add_button(p,'refresh',tr('Refresh status','Actualizar estado'),function(props)
        rr.feedback=nil
        rr.clear_probe()
        return refresh_ui(props,true)
    end)
    button(p,'retry_blocked','Retry blocked clips','Reintentar clips bloqueados',function()
        if storage_ok then retry(true) else resume_storage() end
    end)
end
function rr.add_clips(p)
    local selection=choices(p,'selected_clip',tr('Clip to correct','Clip para corregir'),{})
    previous_selection=value(settings_ref,'selected_clip')
    obs.obs_property_set_modified_callback(selection,function(props,_,s)
        local selected=value(s,'selected_clip')
        if selected==previous_selection then return false end
        previous_selection=selected
        obs.obs_data_set_string(s,'rr_clip_folder','')
        rr.feedback=nil
        clip_info(props,s)
        return true
    end)
    button(p,'clip_page','Show older clips','Ver anteriores',function(s)
        clip_page=clip_page%clip_pages+1
        reset_selection(s)
    end)
    obs.obs_properties_add_text(p,'rr_clip_info','',obs.OBS_TEXT_INFO)
    button(p,'rr_confirm_file','Confirm file and retry','Confirmar archivo y reintentar',function(s)
        if blocked_id and selected_item(s)==blocked_item then rr.confirm_file(blocked_item,blocked_id) end
    end)
    button(p,'rr_redirect','Retry with current destination','Reintentar con destino actual',function(s)
        if redirect_base and selected_item(s)==blocked_item and rr.current_base(blocked_item)==redirect_base then
            rr.redirect(blocked_item)
        end
    end)
    set_tip(text_field(p,'rr_clip_folder','Game folder','Carpeta del juego'),'Rocket League')
    button(p,'classify_clip','Move only this clip','Mover solo este clip',function(s) correction(s,false) end)
    button(p,'rr_rule_from_clip','Remember for future clips','Recordar para próximos clips',function(s) correction(s,true) end)
    button(p,'undo','Undo last move','Deshacer último movimiento',function()
        if undo_path then rr.undo(undo_seq,undo_path) end
    end)
end

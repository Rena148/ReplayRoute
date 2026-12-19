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
    obs.obs_properties_add_button(p,name,tr(en,es),function(props)
        if settings_ref then action(settings_ref,props) end
        return refresh_ui(props)
    end)
end
local function value(s,name) return s and obs.obs_data_get_string(s,name) or '' end
local function read_filters(s)
    rr.filter=value(s,'rr_filter')
    if rr.filter=='' then rr.filter='all' end
    rr.search=value(s,'rr_search'):lower()
    rr.date_filter=value(s,'rr_date')
end
function rr.clear_filters(s)
    for _,name in ipairs({'rr_search','rr_date','rr_filter'}) do obs.obs_data_set_string(s,name,name=='rr_filter' and 'all' or '') end
    read_filters(s)
end
function rr.clip_info(p,s)
    local path=value(s,'selected_clip')
    local info=''
    for _,item in ipairs(queue) do
        if item.src==path and selectable(item) then
            info=path..'\n'..rr.translate(item.reason or '')
            if (item.origin_source or '')~='' then info=info..' · '..item.origin_source end
            break
        end
    end
    label(p,'rr_clip_info',info)
    show(p,'rr_clip_info',info~='' and value(s,'rr_section')=='clips' and obs.obs_data_get_bool(s,'show_options'))
end
local function name_preview(p,_,s)
    local layout,template=value(s,'rr_layout'),value(s,'rr_template')
    local valid=rr.valid_layout(layout) and rr.valid_template(template)
    local game=value(s,'manual_folder')
    if not safe_folder(game) then game='Rocket League' end
    label(p,'rr_sample',valid and rr.sample_path(game,layout,template) or tr('Invalid template','Plantilla no válida'))
    show(p,'subfolder_by_date',layout=='' and value(s,'rr_section')=='paths' and obs.obs_data_get_bool(s,'show_options'))
    return true
end
local sections={
    games={'rr_find_game','rr_matches','game_rules_editor','retry','manual_exe','manual_folder','apply_rule',
        'auto_create_game_folders','rr_manifests','rr_refresh_library','rr_exclusions','rr_display'},
    clips={'rr_search','rr_filter','rr_date','rr_reset_filters','selected_clip','manual_exe','manual_folder',
        'classify_clip','apply_rule','rr_undo_group','rr_revert_group'},
    paths={'default_folder','subfolder_by_date','rr_layout','rr_template','rr_rename','rr_sample','rr_idle','rr_hint'},
    shortcuts={'rr_shortcuts','rr_category_1','rr_category_2','rr_category_3','rr_notification','auto_start_replay_buffer'},
    profiles={'rr_language','rr_transfer','rr_profile','rr_profile_save','rr_profile_load','rr_export','rr_import'},
    diagnostics={'rr_recent'}
}
local function refresh_games(p,_,s)
    local search=value(s,'rr_find_game'):lower()
    local list=control(p,'rr_matches')
    obs.obs_property_list_clear(list)
    obs.obs_property_list_add_string(list,tr('Choose a rule','Elige una regla'),'')
    for line in rules_text():gmatch('[^\n]+') do
        if line:lower():find(search,1,true) then
            local exe=line:match('^(.-) = ')
            obs.obs_property_list_add_string(list,line,exe)
        end
    end
    return true
end
function rr.show_section(p,s)
    local visible=s and obs.obs_data_get_bool(s,'show_options')
    local section=value(s,'rr_section')
    if not sections[section] then section='clips' end
    show(p,'rr_section',visible)
    for _,names in pairs(sections) do for _,name in ipairs(names) do show(p,name,false) end end
    if visible then for _,name in ipairs(sections[section]) do show(p,name,true) end end
    local clips=visible and section=='clips'
    read_filters(s)
    fill_selector(p,clips)
    rr.actions(p,clips)
    rr.clip_info(p,s)
    if visible and section=='paths' then name_preview(p,nil,s) end
    if visible and section=='games' then refresh_games(p,nil,s) end
    if clips then
        local list=control(p,'rr_undo_group')
        obs.obs_property_list_clear(list)
        obs.obs_property_list_add_string(list,tr('Select an operation','Elige una operación'),'')
        local groups=rr.undo_groups()
        for _,g in ipairs(groups) do obs.obs_property_list_add_string(list,g.label,g.id) end
        show(p,'rr_undo_group',#groups>0)
        show(p,'rr_revert_group',#groups>0)
    end
    local preview=visible and rr.preview and (section=='games' or section=='clips')
    for _,name in ipairs({'rr_plan','rr_apply_all','rr_apply_new','rr_cancel_plan'}) do show(p,name,preview) end
    if preview then label(p,'rr_plan',rr.preview.text) end
end
local function confirm_plan(action)
    return function(s)
        if not rr.preview then return end
        local exe,folder
        if rr.preview.manual then
            exe=value(s,'manual_exe'):lower():match('^%s*(.-)%s*$')
            folder=extract_folder_name(value(s,'manual_folder'))
            if not executable(exe) or exe:find('=') or not folder then
                rr.preview=nil;note(tr('Review the rule','Revisa la regla'));return
            end
        end
        apply_editor(s,exe,folder,action)
    end
end
function rr.add_controls(p)
    button(p,'rr_open','Open last clip folder','Abrir carpeta del último clip',rr.open_last_folder)
    choices(p,'rr_section',tr('Section','Sección'),{
        {'clips','Clips and undo','Clips y deshacer'},{'games','Games and detection','Juegos y detección'},
        {'paths','Filenames and folders','Nombres y carpetas'},{'shortcuts','Shortcuts and alerts','Atajos y avisos'},
        {'profiles','Profiles and language','Perfiles e idioma'},{'diagnostics','Diagnostics','Diagnóstico'}})
    obs.obs_properties_add_text(p,'rr_plan','',obs.OBS_TEXT_INFO)
    button(p,'rr_apply_all','Apply to tracked clips','Aplicar a clips en seguimiento',confirm_plan('all'))
    button(p,'rr_apply_new','Future clips only','Solo clips nuevos',confirm_plan('future'))
    button(p,'rr_cancel_plan','Cancel preview','Cancelar vista previa',function() rr.preview=nil end)
    obs.obs_property_set_modified_callback(text_field(p,'rr_find_game','Search rules','Buscar reglas'),refresh_games)
    local rules=choices(p,'rr_matches',tr('Saved rules','Reglas guardadas'),{})
    obs.obs_property_set_modified_callback(rules,function(_,_,s)
        local exe=value(s,'rr_matches')
        if not game_rules[exe] then return false end
        obs.obs_data_set_string(s,'manual_exe',exe)
        obs.obs_data_set_string(s,'manual_folder',game_rules[exe])
        return true
    end)
end
function rr.add_filters(p)
    local function filter_changed(props,_,s)
        clip_page=1
        local visible=obs.obs_data_get_bool(s,'show_options') and value(s,'rr_section')=='clips'
        read_filters(s);fill_selector(props,visible);rr.clip_info(props,s)
        return true
    end
    obs.obs_property_set_modified_callback(text_field(p,'rr_search','Search clips or games','Buscar clips o juegos'),filter_changed)
    obs.obs_property_set_modified_callback(text_field(p,'rr_date','Date (YYYY-MM-DD)','Fecha (AAAA-MM-DD)'),filter_changed)
    local filter=choices(p,'rr_filter',tr('Status','Estado'),{
        {'all','All tracked','En seguimiento'},{'unclassified','Unclassified','Sin clasificar'},
        {'auto_routed','Automatic','Automáticos'},{'blocked','Blocked','Bloqueados'},
        {'pending','Pending','Pendientes'},{'undone','Restored','Restaurados'},{'review','Review','En revisión'}})
    obs.obs_property_set_modified_callback(filter,filter_changed)
    button(p,'rr_reset_filters','Clear filters','Limpiar filtros',function(s) clip_page=1;rr.clear_filters(s) end)
    obs.obs_properties_add_text(p,'rr_clip_info','',obs.OBS_TEXT_INFO)
    choices(p,'rr_undo_group',tr('Recent operations','Operaciones recientes'),{})
    button(p,'rr_revert_group','Undo selected operation','Deshacer operación seleccionada',function(s)
        if rr.undo_batch(value(s,'rr_undo_group')) then obs.obs_data_set_string(s,'rr_undo_group','') end
    end)
end
function rr.add_preferences(p)
    obs.obs_properties_add_bool(p,'rr_manifests',tr('Use local Steam and Epic titles','Usar títulos locales de Steam y Epic'))
    button(p,'rr_refresh_library','Refresh local libraries','Actualizar bibliotecas locales',function() rr.refresh_libraries() end)
    text_field(p,'rr_exclusions','Ignore apps (.exe, comma-separated)','Ignorar aplicaciones (.exe, separadas por comas)')
    obs.obs_properties_add_text(p,'rr_hint',tr('Use / between folders. Example','Separa las carpetas con /. Ejemplo')..
        '  {game}/{category}/{date}\n{year} · {month} · {session}',obs.OBS_TEXT_INFO)
    obs.obs_property_set_modified_callback(text_field(p,'rr_layout','Folder template','Plantilla de carpetas'),name_preview)
    obs.obs_property_set_modified_callback(control(p,'rr_template'),name_preview)
    obs.obs_properties_add_text(p,'rr_sample','',obs.OBS_TEXT_INFO)
    obs.obs_properties_add_bool(p,'rr_rename',tr('Update game in filename when reclassifying','Actualizar el juego en el nombre al reclasificar'))
    text_field(p,'rr_idle','Session break (minutes)','Pausa de sesión (minutos)')
    obs.obs_properties_add_text(p,'rr_shortcuts',tr('Bind ReplayRoute actions in OBS Settings → Hotkeys. Reload to refresh the names.',
        'Asigna las acciones de ReplayRoute en Ajustes → Atajos de OBS. Recarga para actualizar los nombres.'),obs.OBS_TEXT_INFO)
    for i=1,3 do text_field(p,'rr_category_'..i,'Category '..i,'Categoría '..i) end
    choices(p,'rr_notification',tr('Notifications','Avisos'),{{'off','Silent','Silencio'},
        {'sound','Sound','Sonido'},{'visual','Windows notification','Aviso de Windows'},{'errors','Errors only','Solo errores'}})
    text_field(p,'rr_profile','Profile name','Nombre de perfil')
    button(p,'rr_profile_save','Save or replace profile','Guardar o reemplazar perfil',function(s) rr.transfer(false,value(s,'rr_profile')) end)
    button(p,'rr_profile_load','Load profile','Cargar perfil',function(s) rr.transfer(true,value(s,'rr_profile')) end)
    obs.obs_properties_add_text(p,'rr_recent',tr('Refresh to check status. Full details in Script Log.',
        'Actualiza para ver el estado. Consulta el registro del script para ver los detalles.'),obs.OBS_TEXT_INFO)
end

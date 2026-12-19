function script_description()
    return '<h2>ReplayRoute 3.0.0</h2><p>'..tr('Save a replay. Leave Base folder empty to follow OBS.',
        'Guarda un replay. Deja la carpeta base vacía para seguir a OBS.')..'</p>'
end
rr.new_strings={rr_layout='',rr_category_1='Highlights',rr_category_2='Funny',
    rr_category_3='Edit',rr_exclusions='',rr_notification='off',rr_idle='30'}
rr.new_flags={rr_rename=true,rr_manifests=true}
local function read_exclusions(text)
    local result={}
    for name in text:gmatch('[^,;\r\n]+') do
        name=name:lower():match('^%s*(.-)%s*$')
        if name~='' then
            if not executable(name) then return nil end
            result[name]=true
        end
    end
    return result
end
local function validate_options(v)
    if not rr.valid_layout(v.rr_layout) then
        return tr('Use {game} and up to six safe folder names separated by /.','Usa {game} y hasta seis carpetas válidas separadas por /.')
    end
    for i=1,3 do
        local label=v['rr_category_'..i]
        if not safe_folder(label) or #label>80 then
            return tr('Invalid category name','Nombre de categoría no válido')..' '..i
        end
    end
    if not read_exclusions(v.rr_exclusions) then return tr('Use .exe names for exclusions','Usa nombres .exe para las exclusiones') end
    if not ({off=true,sound=true,visual=true,errors=true})[v.rr_notification] then return tr('Invalid notification','Aviso no válido') end
    if not v.rr_idle:match('^%d+$') or tonumber(v.rr_idle)<1 or tonumber(v.rr_idle)>1440 then
        return tr('Session timeout must be 1–1440 minutes','La pausa de sesión debe ser de 1 a 1440 minutos')
    end
end
function script_defaults(s)
    for name,value in pairs(rr.new_strings) do obs.obs_data_set_default_string(s,name,value) end
    for name,value in pairs(rr.new_flags) do obs.obs_data_set_default_bool(s,name,value) end
    obs.obs_data_set_default_string(s,'rr_section','clips')
    obs.obs_data_set_default_string(s,'rr_filter','all')
    obs.obs_data_set_default_string(s,'destination_base_dir','')
    obs.obs_data_set_default_string(s,'rr_language','auto')
    obs.obs_data_set_default_string(s,'rr_template','')
    obs.obs_data_set_default_bool(s,'rr_display',false)
    obs.obs_data_set_default_string(s,'default_folder','Unclassified')
    obs.obs_data_set_default_bool(s,'subfolder_by_date',false)
    obs.obs_data_set_default_bool(s,'auto_start_replay_buffer',true)
    obs.obs_data_set_default_bool(s,'auto_create_game_folders',true)
    obs.obs_data_set_default_string(s,'game_rules_v2',default_rules)
end
function script_update(s)
    local lang=obs.obs_data_get_string(s,'rr_language')
    rr.es=lang=='es' or (lang=='auto' and obs.obs_get_locale and (obs.obs_get_locale() or ''):sub(1,2)=='es')
    rr.display=obs.obs_data_get_bool(s,'rr_display')
    rr.template=obs.obs_data_get_string(s,'rr_template')
    local extra={}
    for k in pairs(rr.new_strings) do extra[k]=obs.obs_data_get_string(s,k) end
    local previous=rr.manifests
    rr.manifests=obs.obs_data_get_bool(s,'rr_manifests')
    rr.rename_on_change=obs.obs_data_get_bool(s,'rr_rename')
    rr.notification=extra.rr_notification
    rr.idle_minutes=tonumber(extra.rr_idle) or 30
    rr.exclusions=read_exclusions(extra.rr_exclusions) or {}
    rr.layout=extra.rr_layout
    for i=1,3 do rr.categories[i]=extra['rr_category_'..i] end
    if previous~=rr.manifests and loaded and rr.refresh_libraries then rr.refresh_libraries() end
    rr.serial=math.max(rr.serial,obs.obs_data_get_int(s,'rr_serial'))
    destination_base_dir=norm(obs.obs_data_get_string(s,'destination_base_dir'))
    rr.auto=destination_base_dir==''
    rr.update_base()
    default_folder=obs.obs_data_get_string(s,'default_folder')
    subfolder_by_date=obs.obs_data_get_bool(s,'subfolder_by_date')
    auto_start_replay_buffer=obs.obs_data_get_bool(s,'auto_start_replay_buffer')
    auto_create_game_folders=obs.obs_data_get_bool(s,'auto_create_game_folders')
    local parsed,err=parse_rules(obs.obs_data_get_string(s,'game_rules_v2'))
    config_error=err or validate_options(extra) or ''
    if parsed then
        game_rules=parsed
        learned=parse_rules(obs.obs_data_get_string(s,'learned_games')) or {}
        for exe,folder in pairs(learned) do
            if game_rules[exe]~=folder then learned[exe]=nil end
        end
        obs.obs_data_set_string(s,'learned_games',rules_text(learned))
    end
    if (not rr.auto and not valid_base(destination_base_dir)) or not safe_folder(default_folder) then
        config_error=tr('Invalid folder: use a local path and a single subfolder name','Carpeta no válida: usa una ruta local y un nombre de subcarpeta')
    elseif not rr.valid_template(rr.template) then
        config_error=tr('Invalid filename template. Clear it to keep original names.','Plantilla no válida. Bórrala para mantener los nombres originales.')
    end
    if settings_ref~=s then
        if settings_ref then obs.obs_data_release(settings_ref) end
        settings_ref=s; obs.obs_data_addref(s)
    end
    if loaded and config_error=='' then schedule() end
end
local function extract_folder_name(raw)
    local s=(raw or ''):match('^%s*(.-)%s*$')
    if s=='' then return nil end
    local p=norm(s)
    local base=norm(destination_base_dir)
    if valid_base(base) then
        local prefix=base:lower()..(base:sub(-1)=='\\' and '' or '\\')
        if p:lower():sub(1,#prefix)==prefix then
            local rel=p:sub(#prefix+1)
            if rel~='' and not rel:find('\\') then s=rel end
        end
    end
    if safe_folder(s) then return s end
    return nil
end
local function set_tip(prop,text)
    if prop and obs.obs_property_set_long_description then obs.obs_property_set_long_description(prop,text) end
end
-- Settings use an explicit allowlist. Neither file operations nor queue data
-- are accepted from a preferences file.
rr.strings={'game_rules_v2','learned_games','default_folder','destination_base_dir','rr_language','rr_template'}
rr.flags={'subfolder_by_date','auto_start_replay_buffer','auto_create_game_folders','rr_display'}
for k in pairs(rr.new_strings) do table.insert(rr.strings,k) end
for k in pairs(rr.new_flags) do table.insert(rr.flags,k) end
function rr.transfer(importing,profile)
    if not settings_ref or not loaded then return false end
    local dir=norm(obs.obs_data_get_string(settings_ref,'rr_transfer'))
    if dir=='' then dir=norm(script_path()) end
    if not rr.local_path(dir) or not directory(dir) then
        note(tr('Select a local folder','Selecciona una carpeta local'));return false
    end
    local filename='ReplayRoute-settings.json'
    if profile then
        if not safe_folder(profile) or #profile>60 then
            note(tr('Enter a profile name','Escribe un nombre de perfil'));return false
        end
        filename='ReplayRoute-profile-'..profile..'.json'
    end
    local path=join(dir,filename)
    if not importing then
        if config_error~='' then note(config_error);return false end
        local d=obs.obs_data_create()
        obs.obs_data_set_string(d,'format','ReplayRoute-settings-1')
        for _,k in ipairs(rr.strings) do obs.obs_data_set_string(d,k,obs.obs_data_get_string(settings_ref,k)) end
        for _,k in ipairs(rr.flags) do obs.obs_data_set_string(d,k,obs.obs_data_get_bool(settings_ref,k) and 'yes' or 'no') end
        local ok=obs.obs_data_save_json_safe(d,path,'tmp','bak')
        obs.obs_data_release(d)
        note((ok and tr('Exported: ','Exportado: ') or tr('Export failed: ','Error al exportar: '))..path)
        return ok
    end
    local d=obs.obs_data_create_from_json_file(path)
    local v,ok={},d and obs.obs_data_get_string(d,'format')=='ReplayRoute-settings-1'
    if d then
        for _,k in ipairs(rr.strings) do
            v[k]=obs.obs_data_get_string(d,k)
            if not obs.obs_data_has_user_value(d,k) then
                if rr.new_strings[k]~=nil then v[k]=rr.new_strings[k] else ok=false end
            end
        end
        for _,k in ipairs(rr.flags) do
            local raw=obs.obs_data_get_string(d,k)
            if rr.new_flags[k]~=nil and not obs.obs_data_has_user_value(d,k) then
                v[k]=rr.new_flags[k]
            else
                ok=ok and (raw=='yes' or raw=='no')
                v[k]=raw=='yes'
            end
        end
        obs.obs_data_release(d)
    end
    if not ok or validate_options(v) or not parse_rules(v.game_rules_v2) or not parse_rules(v.learned_games)
        or not safe_folder(v.default_folder) or not rr.valid_template(v.rr_template)
        or (v.destination_base_dir~='' and not valid_base(norm(v.destination_base_dir)))
        or not ({auto=true,en=true,es=true})[v.rr_language] then
        note(tr('Missing or invalid settings: ','Configuración ausente o no válida: ')..path);return false
    end
    for _,k in ipairs(rr.strings) do obs.obs_data_set_string(settings_ref,k,v[k]) end
    for _,k in ipairs(rr.flags) do obs.obs_data_set_bool(settings_ref,k,v[k]) end
    sync_editor(settings_ref,true);script_update(settings_ref)
    rr.probe=''
    note(tr('Settings imported. Reopen Scripts to refresh labels.','Ajustes importados. Reabre Scripts para actualizar las etiquetas.'))
    return true
end

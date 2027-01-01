function script_description()
    return '<h2>ReplayRoute 3.7.1</h2><p>'..tr('Save a replay in OBS. ReplayRoute sorts it by game. Start on Home to check the destination.',
        'Guarda una repetición en OBS. ReplayRoute la organiza por juego. En Inicio puedes comprobar el destino.')..'</p>'
end
local function read_exclusions(text)
    local result,invalid={},false
    for name in text:gmatch('[^,;\r\n]+') do
        name=name:lower():match('^%s*(.-)%s*$')
        if name~='' then
            if executable(name) then result[name]=true else invalid=true end
        end
    end
    if invalid then return nil,result end
    return result
end
function rr.preference_error(s)
    local base=norm(obs.obs_data_get_string(s,'destination_base_dir'))
    if base~='' and not valid_base(base) then
        return tr('Choose a local folder or use the OBS folder.',
            'Elige una carpeta local o usa la de OBS.')
    elseif not read_exclusions(obs.obs_data_get_string(s,'rr_exclusions')) then
        return tr('Enter program names ending in .exe, separated by commas.',
            'Escribe nombres terminados en .exe y sepáralos con comas.')
    elseif not rr.valid_layout(obs.obs_data_get_string(s,'rr_layout')) then
        return tr('Choose a valid folder format.','Elige un formato de carpetas válido.')
    elseif not rr.valid_template(obs.obs_data_get_string(s,'rr_template')) then
        return tr('Choose a valid clip name format.','Elige un formato de nombre válido.')
    end
end
function script_defaults(s)
    for name,value in pairs({rr_section='home',rr_layout='',rr_exclusions='',rr_language='auto',
        destination_base_dir='',rr_template='',default_folder='Unclassified',game_rules_v2=default_rules}) do
        obs.obs_data_set_default_string(s,name,value)
    end
    for name,value in pairs({rr_display=false,subfolder_by_date=false,rr_manifests=true,rr_rename=true,
        auto_start_replay_buffer=true,auto_create_game_folders=true,rr_fix_tail=false}) do
        obs.obs_data_set_default_bool(s,name,value)
    end
end

-- Only invalidate a test result when its inputs change. OBS also calls
-- script_update when a user switches sections or selects a clip.
local probe_inputs={}
local function changed_inputs(s)
    local changed=false
    for _,name in ipairs({'rr_language','rr_exclusions','rr_layout','rr_template','game_rules_v2',
                          'default_folder','destination_base_dir'}) do
        local value=obs.obs_data_get_string(s,name)
        if probe_inputs[name]~=value then changed=true;probe_inputs[name]=value end
    end
    return changed
end
local has_rules=false
function script_update(s)
    local lang=obs.obs_data_get_string(s,'rr_language')
    rr.es=lang=='es' or (lang=='auto' and obs.obs_get_locale and (obs.obs_get_locale() or ''):sub(1,2)=='es')
    local display=obs.obs_data_get_bool(s,'rr_display')
    local automatic=obs.obs_data_get_bool(s,'auto_create_game_folders')
    local monthly=obs.obs_data_get_bool(s,'subfolder_by_date')
    local manifests=obs.obs_data_get_bool(s,'rr_manifests')
    if changed_inputs(s) or display~=rr.display or monthly~=subfolder_by_date
        or automatic~=auto_create_game_folders or manifests~=rr.manifests then rr.clear_probe() end
    rr.display=display
    rr.fix_tail=obs.obs_data_get_bool(s,'rr_fix_tail')
    auto_create_game_folders=automatic
    auto_start_replay_buffer=obs.obs_data_get_bool(s,'auto_start_replay_buffer')
    if manifests~=rr.manifests then
        rr.manifests=manifests
        if loaded then rr.refresh_libraries() end
    end
    rr.rename_on_change=obs.obs_data_get_bool(s,'rr_rename')
    rr.serial=math.max(rr.serial,obs.obs_data_get_int(s,'rr_serial'))
    -- Keep the last valid value of each field while the user is typing.
    -- The old category, profile and alert settings cannot block a save.
    local idle=tonumber(obs.obs_data_get_string(s,'rr_idle'))
    rr.idle_minutes=idle and idle>=1 and idle<=1440 and idle or 30
    local exclusions,partial=read_exclusions(obs.obs_data_get_string(s,'rr_exclusions'))
    -- A restart can reload a partially typed list. Keep its complete names.
    rr.exclusions=exclusions or (not settings_ref and partial) or rr.exclusions
    local layout=obs.obs_data_get_string(s,'rr_layout')
    local template=obs.obs_data_get_string(s,'rr_template')
    if rr.valid_template(template) then rr.template=template end
    if rr.valid_layout(layout) then rr.layout=layout;subfolder_by_date=monthly end
    local folder=obs.obs_data_get_string(s,'default_folder')
    if safe_folder(folder) then default_folder=folder end
    local base=norm(obs.obs_data_get_string(s,'destination_base_dir'))
    if base=='' or valid_base(base) then
        rr.has_base=true
        rr.auto=base==''
        destination_base_dir=base
        rr.update_base()
    end
    local parsed,err=parse_rules(obs.obs_data_get_string(s,'game_rules_v2'))
    if parsed then
        has_rules=true
        game_rules=parsed
        learned=parse_rules(obs.obs_data_get_string(s,'learned_games')) or {}
        for exe,name in pairs(learned) do
            if game_rules[exe]~=name then learned[exe]=nil end
        end
        local normalized=rules_text(learned)
        if normalized~=obs.obs_data_get_string(s,'learned_games') then obs.obs_data_set_string(s,'learned_games',normalized) end
    end
    config_error=(not rr.has_base and rr.preference_error(s)) or (not has_rules and err) or ''
    if settings_ref~=s then
        if settings_ref then obs.obs_data_release(settings_ref) end
        settings_ref=s;obs.obs_data_addref(s)
    end
    if loaded then schedule() end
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

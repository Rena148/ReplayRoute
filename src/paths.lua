-- The selectors mirror existing OBS settings. Legacy patterns are read-only
-- and stay in effect until the user explicitly picks a preset.
do
    local folders={field='rr_layout',key='rr_folder_style',options={
        {'{game}','Game','Juego'},
        {'{game}/{year}-{month}','Game and month','Juego y mes'}}}
    local names={field='rr_template',key='rr_name_style',options={
        {'','Keep OBS name','Conservar nombre de OBS'},
        {'{game} - {date} {time}','Game, date and time','Juego, fecha y hora'},
        {'{game} - {number}','Game and number','Juego y número'}}}
    local function layout(s)
        local pattern=value(s,'rr_layout')
        if pattern~='' then return pattern end
        return s and obs.obs_data_get_bool(s,'subfolder_by_date') and '{game}/{year}-{month}' or '{game}'
    end
    function rr.sync_styles(s)
        for _,spec in ipairs({folders,names}) do
            local pattern=spec==folders and layout(s) or value(s,spec.field)
            spec.active='legacy'
            for _,option in ipairs(spec.options) do
                if option[1]==pattern then spec.active=pattern;break end
            end
            if value(s,spec.key)~=spec.active then obs.obs_data_set_string(s,spec.key,spec.active) end
        end
    end
    function rr.show_paths(p,field,s)
        local base=norm(value(s,'destination_base_dir'))
        local settings=section(s)=='settings'
        show(p,'use_obs',settings and base~='')
        if not settings then return false end
        if field then show_status(p,s) end
        local pattern,template=layout(s),value(s,'rr_template')
        local valid=(base=='' or valid_base(base)) and rr.valid_layout(pattern) and rr.valid_template(template)
        show(p,'rr_sample',valid)
        if valid then
            if base=='' then base=rr.output() end
            local health,healthy=rr.health(base)
            if base=='' then base=tr('OBS folder','Carpeta de OBS') end
            local sample=tr('Example · ','Ejemplo · ')..rr.sample_path('Rocket League',pattern,template,base)
            if not healthy then sample=health..'\n'..sample end
            label(p,'rr_sample',sample)
        end
        return true
    end
    local function add_style(p,spec,title)
        local selector=choices(p,spec.key,title,spec.options)
        if spec.active=='legacy' then
            obs.obs_property_list_add_string(selector,tr('Previous format (kept)','Formato anterior (conservado)'),'legacy')
        end
        obs.obs_property_set_modified_callback(selector,function(props,field,s)
            local selected=value(s,spec.key)
            -- OBS invokes modified callbacks when it first builds the panel.
            if selected==spec.active then return false end
            local valid=false
            for _,v in ipairs(spec.options) do if v[1]==selected then valid=true;break end end
            if not valid then return false end
            if spec.active=='legacy' then
                obs.obs_property_list_clear(field)
                for _,v in ipairs(spec.options) do obs.obs_property_list_add_string(field,tr(v[2],v[3]),v[1]) end
            end
            spec.active=selected
            if spec==folders then obs.obs_data_set_bool(s,'subfolder_by_date',false) end
            obs.obs_data_set_string(s,spec.field,selected=='{game}' and '' or selected)
            rr.clear_probe()
            return rr.show_paths(props,field,s)
        end)
    end
    function rr.add_paths(p)
        local base=obs.obs_properties_add_path(p,'destination_base_dir',tr('Destination','Destino'),obs.OBS_PATH_DIRECTORY,nil,nil)
        set_tip(base,tr('Leave empty to follow OBS. Use the same local volume as the replay.',
            'Déjalo vacío para seguir a OBS. Elige el mismo volumen local que la repetición.'))
        obs.obs_property_set_modified_callback(base,rr.show_paths)
        button(p,'use_obs','Use OBS recording folder','Usar carpeta de grabación de OBS',function(s)
            obs.obs_data_set_string(s,'destination_base_dir','')
            script_update(s)
        end)
        add_style(p,folders,tr('Organize by','Organizar por'))
        add_style(p,names,tr('Clip name','Nombre del clip'))
        obs.obs_properties_add_text(p,'rr_sample','',obs.OBS_TEXT_INFO)
    end
end

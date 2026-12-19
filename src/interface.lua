function script_properties()
    rr.confirm=nil;rr.preview=nil
    local p=obs.obs_properties_create()
    if settings_ref then sync_editor(settings_ref,false) end
    prune_missing_clips()
    set_tip(obs.obs_properties_add_path(p,'destination_base_dir',tr('Base folder','Carpeta base'),obs.OBS_PATH_DIRECTORY,nil,nil),
        tr('Leave empty for automatic. Custom folders must be on the same volume.','Carpeta local en el mismo volumen. Déjala vacía para usar la ruta de OBS.'))
    obs.obs_properties_add_button(p,'refresh',tr('Refresh status','Actualizar estado'),function(props)
        rr.probe='';return refresh_ui(props)
    end)
    obs.obs_properties_add_button(p,'test_detection',tr('Test detection','Probar detección'),function(props)
        rr.test_detection()
        obs.obs_property_set_description(obs.obs_properties_get(props,'status_info'),report())
        return true
    end)
    obs.obs_properties_add_button(p,'use_obs',tr('Use OBS recording folder','Usar carpeta de grabación de OBS'),function(props)
        obs.obs_data_set_string(settings_ref,'destination_base_dir','')
        rr.probe='';script_update(settings_ref)
        return refresh_ui(props)
    end)
    obs.obs_properties_add_button(p,'retry_blocked',tr('Retry blocked clips','Reintentar clips bloqueados'),function(props)
        retry(true);return refresh_ui(props)
    end)
    obs.obs_properties_add_text(p,'status_info',report(),obs.OBS_TEXT_INFO)
    local toggle=obs.obs_properties_add_bool(p,'show_options',tr('Manage games and settings','Administrar juegos y ajustes'))
    set_tip(toggle,tr('Show game rules, clip reclassification, and advanced options.','Ver reglas, reclasificación y opciones avanzadas.'))
    rr.add_controls(p)
    set_tip(obs.obs_properties_add_text(p,'game_rules_editor',tr('Game list','Lista de juegos'),obs.OBS_TEXT_MULTILINE),
        tr('One rule per line: executable.exe = Folder. Click Apply game list and retry to save changes.','Una regla por línea: ejecutable.exe = Carpeta. Aplica la lista para guardar.'))
    obs.obs_properties_add_button(p,'retry',tr('Apply game list and retry','Aplicar lista y reintentar'),function(props)
        if settings_ref then apply_editor(settings_ref) end
        return refresh_ui(props)
    end)
    rr.add_filters(p)
    local selection=obs.obs_properties_add_list(p,'selected_clip',tr('Clip to reclassify','Clip para reclasificar'),obs.OBS_COMBO_TYPE_LIST,obs.OBS_COMBO_FORMAT_STRING)
    set_tip(selection,tr('Select an unresolved or auto-routed clip to fill in its executable.','Selecciona un clip para rellenar el ejecutable.'))
    previous_selection=settings_ref and obs.obs_data_get_string(settings_ref,'selected_clip') or ''
    obs.obs_property_set_modified_callback(selection,function(props,_,s)
        local selected=obs.obs_data_get_string(s,'selected_clip')
        if selected==previous_selection then return false end
        previous_selection=selected
        local exe=''
        for _,item in ipairs(queue) do
            if item.src==selected and selectable(item) then exe=item.exe; break end
        end
        obs.obs_data_set_string(s,'manual_exe',exe)
        rr.clip_info(props,s)
        return true
    end)
    obs.obs_properties_add_button(p,'clip_page',tr('Show older clips','Ver anteriores'),function(props)
        clip_page=clip_page%clip_pages+1
        reset_selection(settings_ref)
        return refresh_ui(props)
    end)
    set_tip(obs.obs_properties_add_text(p,'manual_exe',tr('Executable','Ejecutable'),obs.OBS_TEXT_DEFAULT),
        tr('Executable filename, for example newgame.exe.','Nombre del ejecutable, por ejemplo newgame.exe.'))
    set_tip(obs.obs_properties_add_text(p,'manual_folder',tr('Folder','Carpeta'),obs.OBS_TEXT_DEFAULT),
        tr('Folder name only (e.g. Rocket League), or a direct subfolder path inside Base folder.','Nombre de carpeta o ruta de una subcarpeta directa de la carpeta base.'))
    obs.obs_properties_add_button(p,'classify_clip',tr('Assign to selected clip','Asignar al clip seleccionado'),function(props)
        if not settings_ref then return false end
        local selected=obs.obs_data_get_string(settings_ref,'selected_clip')
        local folder=extract_folder_name(obs.obs_data_get_string(settings_ref,'manual_folder'))
        if not folder then note(tr('Enter a folder name only (e.g. Rocket League), not an outside path','Escribe el nombre de una carpeta, por ejemplo Rocket League')); return refresh_ui(props) end
        for _,item in ipairs(queue) do
            if item.src==selected and selectable(item) then
                if not rr.assign(item,folder) then return refresh_ui(props) end
                reset_selection(settings_ref)
                if persist() then flush_ready() end
                return refresh_ui(props)
            end
        end
        note(tr('Select a pending clip','Selecciona un clip pendiente')); return refresh_ui(props)
    end)
    obs.obs_properties_add_button(p,'apply_rule',tr('Save rule and reclassify','Guardar regla y reclasificar'),function(props)
        if not settings_ref then return false end
        local exe=obs.obs_data_get_string(settings_ref,'manual_exe'):lower():match('^%s*(.-)%s*$')
        local folder=extract_folder_name(obs.obs_data_get_string(settings_ref,'manual_folder'))
        if not executable(exe) or exe:find('=') or not folder then
            note(tr('Enter an executable and a single folder name (e.g. Rocket League)','Escribe un ejecutable y el nombre de una carpeta')); return refresh_ui(props)
        end
        apply_editor(settings_ref,exe,folder)
        return refresh_ui(props)
    end)
    local archive=obs.obs_properties_add_button(p,'confirm_old',tr('Confirm older folders','Confirmar carpetas anteriores'),function(props)
        confirm_old()
        return refresh_ui(props)
    end)
    set_tip(archive,tr('Stops tracking these auto-routed clips for future rule changes. Their files stay in the current folders.','Finaliza el seguimiento. Los clips permanecen en sus carpetas actuales.'))
    set_tip(obs.obs_properties_add_text(p,'default_folder',tr('Unclassified folder','Carpeta sin clasificar'),obs.OBS_TEXT_DEFAULT),
        tr('Subfolder for ambiguous or unrecognized clips. Existing preference is preserved.','Carpeta para clips sin juego reconocido.'))
    set_tip(obs.obs_properties_add_bool(p,'subfolder_by_date',tr('Year-month subfolders','Subcarpetas por año y mes')),
        tr('Place clips inside YYYY-MM subfolders within each game folder.','Organiza por AAAA-MM dentro de cada juego.'))
    set_tip(obs.obs_properties_add_bool(p,'auto_start_replay_buffer',tr('Auto-start Replay Buffer','Iniciar búfer automáticamente')),
        tr('Request Replay Buffer startup automatically after OBS finishes loading.','Inicia el búfer cuando OBS termine de cargar.'))
    set_tip(obs.obs_properties_add_bool(p,'auto_create_game_folders',tr('Auto-create game folders','Crear carpetas de juegos')),
        tr('Reuse matching folders or create new ones for unknown Game Capture games.','Reutiliza o crea carpetas para juegos nuevos.'))
    obs.obs_properties_add_button(p,'undo',tr('Undo last move','Deshacer último movimiento'),function(props)
        rr.undo();return refresh_ui(props)
    end)
    obs.obs_properties_add_button(p,'last_clip',tr('Select last moved clip','Seleccionar último clip movido'),function(props)
        local row=rr.last_available()
        if row then
            rr.clear_filters(settings_ref)
            if row.phase=='done' then
                row.phase='review'
                if not persist() then row.phase='done';return refresh_ui(props) end
            end
            obs.obs_data_set_string(settings_ref,'selected_clip',row.src)
            obs.obs_data_set_string(settings_ref,'manual_exe',row.exe)
            local newer=0
            for i=#queue,1,-1 do
                if queue[i]==row then break end
                if selectable(queue[i]) then newer=newer+1 end
            end
            clip_page=math.floor(newer/PAGE_SIZE)+1
        else note(tr('No recent move','Sin movimientos recientes')) end
        return refresh_ui(props)
    end)
    set_tip(obs.obs_properties_add_bool(p,'rr_display',tr('Display Capture (experimental)','Captura de pantalla (experimental)')),
        tr('Allow discovery of fullscreen games in known libraries.','Descubre juegos a pantalla completa en bibliotecas conocidas.'))
    set_tip(obs.obs_properties_add_text(p,'rr_template',tr('Filename template','Plantilla de nombre'),obs.OBS_TEXT_DEFAULT),
        tr('Empty = original. Tokens: ','Vacío = original. Variables: ')..'{game} {date} {time} {original} {number} {category} {session}')
    rr.add_preferences(p)
    local lang=obs.obs_properties_add_list(p,'rr_language',tr('Language (reopen Scripts)','Idioma (reabre Scripts)'),obs.OBS_COMBO_TYPE_LIST,obs.OBS_COMBO_FORMAT_STRING)
    obs.obs_property_list_add_string(lang,tr('Automatic','Automático'),'auto')
    obs.obs_property_list_add_string(lang,'English','en')
    obs.obs_property_list_add_string(lang,'Español','es')
    set_tip(obs.obs_properties_add_path(p,'rr_transfer',tr('Settings folder','Carpeta de ajustes'),obs.OBS_PATH_DIRECTORY,nil,nil),
        tr('ReplayRoute-settings.json. Empty = script folder.','ReplayRoute-settings.json. Vacío = carpeta del script.'))
    obs.obs_properties_add_button(p,'rr_export',tr('Export settings','Exportar ajustes'),function(props)
        rr.transfer(false);return refresh_ui(props)
    end)
    obs.obs_properties_add_button(p,'rr_import',tr('Import and replace settings','Importar y reemplazar ajustes'),function(props)
        rr.transfer(true);return refresh_ui(props)
    end)
    local unavailable=obs.obs_properties_add_list(p,'unavailable_clip',tr('Unavailable clips','Clips no disponibles'),
        obs.OBS_COMBO_TYPE_LIST,obs.OBS_COMBO_FORMAT_STRING)
    set_tip(unavailable,tr('Reconnect the drive and refresh to restore the list. Removing a reference leaves the file untouched.',
        'Reconecta la unidad y actualiza para recuperar la lista. Quitar una referencia conserva el archivo.'))
    obs.obs_properties_add_button(p,'forget_one',tr('Remove from history','Quitar del historial'),function(props)
        rr.forget(false);return refresh_ui(props)
    end)
    obs.obs_properties_add_button(p,'forget_all',tr('Clear unavailable clips…','Limpiar clips no disponibles…'),function(props)
        rr.forget(true);return refresh_ui(props)
    end)
    obs.obs_properties_add_button(p,'cancel_forget',tr('Cancel','Cancelar'),function(props)
        rr.confirm=nil;note(tr('History unchanged.','Historial sin cambios.'));return refresh_ui(props)
    end)
    local function show_options(props,_,settings)
        if settings and obs.obs_data_get_bool(settings,'show_options') then prune_missing_clips() end
        rr.show_section(props,settings)
        obs.obs_property_set_description(obs.obs_properties_get(props,'status_info'),report())
        return true
    end
    show_options(p,toggle,settings_ref)
    obs.obs_property_set_modified_callback(toggle,show_options)
    obs.obs_property_set_modified_callback(obs.obs_properties_get(p,'rr_section'),show_options)
    return p
end

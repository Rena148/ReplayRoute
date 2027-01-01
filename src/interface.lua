function script_properties()
    rr.confirm=nil;rr.feedback=nil
    local p=obs.obs_properties_create()
    if settings_ref then
        local current=section(settings_ref)
        if value(settings_ref,'rr_section')~=current then obs.obs_data_set_string(settings_ref,'rr_section',current) end
        rr.sync_styles(settings_ref)
    end
    rr.add_controls(p)
    rr.add_paths(p)
    set_tip(obs.obs_properties_add_bool(p,'auto_start_replay_buffer',tr('Auto-start Replay Buffer','Iniciar búfer automáticamente')),
        tr('Start Replay Buffer after OBS loads.','Inicia el búfer cuando OBS termine de cargar.'))
    set_tip(obs.obs_properties_add_bool(p,'auto_create_game_folders',tr('Auto-create game folders','Crear carpetas de juegos automáticamente')),
        tr('Reuse matching folders or create new ones for unknown games.','Reutiliza o crea carpetas para juegos nuevos.'))
    set_tip(obs.obs_properties_add_bool(p,'rr_fix_tail',tr('Correct last frame timing (120 FPS MP4)',
        'Corregir tiempo del último fotograma (MP4 a 120 FPS)')),
        tr('Off by default. Adjusts the last video timestamp in compatible new MP4s without re-encoding. Undo restores the location only.',
            'Desactivado por defecto. Ajusta la última marca de tiempo del vídeo en MP4 nuevos compatibles sin recodificar. Deshacer solo restaura la ubicación.'))
    set_tip(obs.obs_properties_add_bool(p,'rr_display',tr('Display Capture (experimental)','Captura de pantalla (experimental)')),
        tr('Recognize fullscreen games on the monitor captured by OBS. Test detection with the game in front.',
            'Reconoce juegos a pantalla completa en el monitor capturado por OBS. Prueba la detección con el juego en primer plano.'))
    local ignored=text_field(p,'rr_exclusions','Ignore apps (.exe, comma-separated)','Ignorar aplicaciones (.exe, separadas por comas)')
    obs.obs_property_set_modified_callback(ignored,function(props,_,s)
        if section(s)~='settings' then return false end
        show_status(props,s)
        return true
    end)
    -- A malformed legacy mapping must be repairable without resetting
    -- all other preferences. Healthy installations never see this field.
    if settings_ref and not parse_rules(value(settings_ref,'game_rules_v2')) then
        local repair=obs.obs_properties_add_text(p,'game_rules_v2',tr('Repair saved rules (game.exe = Game)',
            'Corregir reglas guardadas (juego.exe = Juego)'),obs.OBS_TEXT_MULTILINE)
        obs.obs_property_set_modified_callback(repair,function(props,_,s)
            show_status(props,s)
            return true
        end)
    end
    choices(p,'rr_language',tr('Language (reopen Scripts)','Idioma (reabre Scripts)'),{
        {'auto','Automatic','Automático'},{'en','English','English'},{'es','Español','Español'}})
    rr.add_clips(p)
    local unavailable=choices(p,'unavailable_clip',tr('Unavailable clips','Clips no disponibles'),{})
    set_tip(unavailable,tr('Reconnect the drive and refresh. Removing a reference keeps the file.',
        'Reconecta la unidad y actualiza. Quitar una referencia conserva el archivo.'))
    button(p,'forget_one','Remove from history','Quitar del historial',function() rr.forget(false) end)
    button(p,'forget_all','Clear unavailable clips…','Limpiar clips no disponibles…',function() rr.forget(true) end)
    button(p,'cancel_forget','Cancel','Cancelar',function()
        rr.confirm=nil
        note(tr('History unchanged.','Historial sin cambios.'))
    end)
    rr.show_section(p,settings_ref,true)
    return p
end

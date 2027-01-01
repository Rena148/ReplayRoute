function script_load(s)
    -- Older panels remembered a hidden subsection even when collapsed.
    if obs.obs_data_has_user_value(s,'show_options') then
        if not obs.obs_data_get_bool(s,'show_options') then
            obs.obs_data_set_string(s,'rr_section','home')
        elseif not obs.obs_data_has_user_value(s,'rr_section') then
            obs.obs_data_set_string(s,'rr_section','clips')
        end
        obs.obs_data_unset_user_value(s,'show_options')
    end
    local current=section(s)
    if obs.obs_data_get_string(s,'rr_section')~=current then obs.obs_data_set_string(s,'rr_section',current) end
    script_update(s)
    rr.sync_styles(s)
    if not restore() then return end
    loaded=true
    note(tr('ReplayRoute 3.7.1 loaded · Queue restored','ReplayRoute 3.7.1 · Cola restaurada'),true)
    rr.resume_undo()
    rr.register_keys(s)
    obs.obs_frontend_add_event_callback(on_event)
    local signals=obs.obs_get_signal_handler()
    obs.signal_handler_connect(signals,'source_activate',on_visibility_change)
    obs.signal_handler_connect(signals,'source_deactivate',on_visibility_change)
    obs.signal_handler_connect(signals,'source_update',on_visibility_change)
    request_sync()
    schedule()
    -- A manual reload occurs after FINISHED_LOADING and won't receive that event.
    local scene=obs.obs_frontend_get_current_scene()
    if scene then obs.obs_source_release(scene); obs.timer_add(start_buffer,1000) end
end
function script_save(s)
    if loaded then
        rr.save_keys(s)
        if not storage_ok then resume_storage() end
    end
end
function script_unload()
    rr.stop_libraries()
    rr.unregister_keys()
    stop_queue_timer(); obs.timer_remove(start_buffer); obs.timer_remove(verify_buffer)
    if loaded then
        local signals=obs.obs_get_signal_handler()
        obs.signal_handler_disconnect(signals,'source_activate',on_visibility_change)
        obs.signal_handler_disconnect(signals,'source_deactivate',on_visibility_change)
        obs.signal_handler_disconnect(signals,'source_update',on_visibility_change)
    end
    obs.timer_remove(sync_visible)
    clear_watches()
    obs.obs_frontend_remove_event_callback(on_event)
    if loaded and (not storage_ok or rr.history_dirty or intent_id or append_row or not exists(state_path)) then persist() end
    loaded=false
    if settings_ref then obs.obs_data_release(settings_ref); settings_ref=nil end
end
-- Test-only exports: absent in normal OBS execution.
if rawget(_G,'OBS_ORGANIZER_TEST') then
    if type(OBS_ORGANIZER_TEST)=='table' then foreground=OBS_ORGANIZER_TEST.foreground or foreground end
    OBS_ORGANIZER_TEST={safe_folder=safe_folder,parse_rules=parse_rules,detect=detect,
        enqueue=enqueue,tick=process_queue,retry=retry,queue=queue,report=report,persist=persist,destination=destination,
        norm=norm,valid_base=valid_base,join=join,rr=rr}
end

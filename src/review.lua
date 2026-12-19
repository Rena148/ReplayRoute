local function report()
    local health=rr.health()
    local lines={tr('Replay Buffer: ','Búfer: ')..rr.translate(obs.obs_frontend_replay_buffer_active() and 'Active' or buffer_status),
        (rr.auto and tr('Automatic · ','Automática · ') or tr('Custom · ','Personalizada · '))..destination_base_dir,
        health,status}
    if rr.probe~='' then table.insert(lines,rr.probe) end
    if config_error~='' then table.insert(lines,config_error) end
    if not storage_ok then table.insert(lines,tr('STORAGE ERROR: clips remain at their source','ERROR DE ALMACENAMIENTO: revisa la cola y los permisos')) end
    local counts,cache={},{}
    for _,item in ipairs(queue) do
        if not rr.unavailable(item,cache) then counts[item.phase]=(counts[item.phase] or 0)+1 end
    end
    local unavailable,drives=rr.unavailable_rows()
    if #unavailable>0 then
        local details={}
        for drive,n in pairs(drives) do details[#details+1]=drive..' ('..n..')' end
        table.sort(details)
        if #details>0 then
            table.insert(lines,tr('Drive offline: ','Unidad desconectada: ')..table.concat(details,', '))
        end
        table.insert(lines,tr('Unavailable clips: ','Clips no disponibles: ')..#unavailable..
            tr(' · Reconnect and refresh or manage history below.',' · Reconecta y actualiza o revisa el historial.'))
    end
    table.insert(lines,string.format(tr('Pending: %d | Blocked: %d | Unclassified: %d','Pendientes: %d | Bloqueados: %d | Sin clasificar: %d'),
        (counts.pending or 0)+(counts.moving or 0)+(counts.undoing or 0),counts.blocked or 0,counts.unclassified or 0))
    table.insert(lines,tr('Auto-routed (available for renaming): ','Automáticos: ')..(counts.auto_routed or 0))
    local last=rr.last_available()
    if last then table.insert(lines,tr('Last clip · ','Último clip · ')..get_filename_from_path(last.src)) end
    if settings_ref and obs.obs_data_get_bool(settings_ref,'show_options') and obs.obs_data_get_string(settings_ref,'rr_section')=='diagnostics' then
        table.insert(lines,string.format(tr('Local titles · %d','Títulos locales · %d'),rr.library_count or 0)..
            (rr.library_busy and tr(' (scanning…)',' (buscando…)') or ''))
        table.insert(lines,string.format(tr('Recent records · %d completed, %d tracked','Registros recientes · %d completados, %d en seguimiento'),
            counts.done or 0,#queue))
        table.insert(lines,tr('Recent history:','Historial reciente:'))
        for i=math.max(1,#history-7),#history do
            local line=history[i]
            if not line:find('Source unavailable. Check the drive and permissions',1,true)
                and not line:find('Origen no disponible. Revisa la unidad y los permisos',1,true) then
                table.insert(lines,line)
            end
        end
    end
    return table.concat(lines,'\n')
end

local PAGE_SIZE=50
local clip_page,clip_pages=1,1
local previous_selection=''
local function selectable(item,cache)
    if rr.filter and rr.filter~='all' and item.phase~=rr.filter then return false end
    if rr.search and rr.search~='' then
        local haystack=table.concat({get_filename_from_path(item.src),item.exe or '',item.folder or '',
            item.origin_source or '',item.category or ''},' '):lower()
        if not haystack:find(rr.search,1,true) then return false end
    end
    if rr.date_filter and rr.date_filter~='' then
        local date=item.capture_date or ''
        if date=='' then date=(item.stamp or ''):sub(1,10) end
        if date=='' then date=item.month or '' end
        if date:sub(1,#rr.date_filter)~=rr.date_filter then return false end
    end
    return item.phase~='done' and item.phase~='moving' and item.phase~='undoing' and not rr.unavailable(item,cache)
end
local function reset_selection(s)
    previous_selection=''
    if s then
        obs.obs_data_set_string(s,'selected_clip','')
        obs.obs_data_set_string(s,'manual_exe','')
    end
end
local function old_auto(item,month)
    local m=(item.month or ''):match('^%d%d%d%d%-(%d%d)$')
    return item.phase=='auto_routed' and m and m>='01' and m<='12' and item.month<month
end
local function confirm_old()
    if not loaded then return end
    local rows,month,confirmed={},os.date('%Y-%m'),0
    for _,item in ipairs(queue) do
        if old_auto(item,month) and rr.local_path(norm(item.src)) and exists(item.src) then
            local copy={}
            for k,v in pairs(item) do copy[k]=v end
            copy.phase='done'; copy.routing=''
            table.insert(rows,copy)
            confirmed=confirmed+1
        else
            table.insert(rows,item)
        end
    end
    if confirmed==0 then return end
    trim_completed(rows)
    if not persist(rows) then return end
    for i=#queue,1,-1 do queue[i]=nil end
    for i,item in ipairs(rows) do queue[i]=item end
    note(string.format(tr('Confirmed folders for %d older clips','Carpetas confirmadas para %d clips'),confirmed))
end

-- Capture the exact set shown on the first click. A newly disconnected
-- drive must never be included in an earlier confirmation.
function rr.forget(all)
    if not loaded or not storage_ok or not settings_ref then return end
    local selected=obs.obs_data_get_string(settings_ref,'unavailable_clip')
    local targets={}
    for _,item in ipairs(rr.unavailable_rows()) do
        if all or item.src==selected then targets[#targets+1]=item end
    end
    if #targets==0 then
        rr.confirm=nil
        note(tr('Choose an unavailable clip first.','Elige primero un clip no disponible.'))
        return
    end
    if all then
        local same=rr.confirm and #rr.confirm==#targets
        if same then
            for i,item in ipairs(targets) do
                if rr.confirm[i]~=item then same=false;break end
            end
        end
        if not same then
            rr.confirm=targets
            note(tr('Confirm to forget these references. Videos stay in place.',
                'Confirma para quitar las referencias. Los videos se conservan.'))
            return
        end
    end
    rr.confirm=nil
    local remove,keep={},{}
    for _,item in ipairs(targets) do remove[item]=true end
    for _,item in ipairs(queue) do if not remove[item] then keep[#keep+1]=item end end
    if not persist(keep) then return end
    for i=#queue,1,-1 do queue[i]=nil end
    for i,item in ipairs(keep) do queue[i]=item end
    obs.obs_data_set_string(settings_ref,'unavailable_clip','')
    note(string.format(tr('Removed %d references. Videos unchanged.','Se quitaron %d referencias. Videos intactos.'),#targets))
end

function rr.show_unavailable(p,advanced)
    local entries=rr.unavailable_rows()
    local visible=advanced and #entries>0
    if not visible then rr.confirm=nil end
    local function prop(k) return obs.obs_properties_get(p,k) end
    local list=prop('unavailable_clip')
    obs.obs_property_set_visible(list,visible)
    obs.obs_property_set_visible(prop('forget_one'),visible and not rr.confirm)
    obs.obs_property_set_visible(prop('forget_all'),visible)
    obs.obs_property_set_visible(prop('cancel_forget'),visible and rr.confirm~=nil)
    obs.obs_property_list_clear(list)
    if not visible then return end
    obs.obs_property_list_add_string(list,tr('Choose a reference','Elige una referencia'),'')
    local selected=obs.obs_data_get_string(settings_ref,'unavailable_clip')
    local found=false
    for i=#entries,1,-1 do
        local item=entries[i]
        obs.obs_property_list_add_string(list,item.src,item.src)
        if item.src==selected then found=true end
    end
    if not found and selected~='' then obs.obs_data_set_string(settings_ref,'unavailable_clip','') end
    local label=rr.confirm and tr('Confirm removing %d references · Keep videos','Confirmar quitar %d referencias · Conservar videos')
        or tr('Clear unavailable clips (%d)…','Limpiar clips no disponibles (%d)…')
    obs.obs_property_set_description(prop('forget_all'),string.format(label,rr.confirm and #rr.confirm or #entries))
end

local function fill_selector(p,advanced)
    rr.show_unavailable(p,advanced)
    local page=obs.obs_properties_get(p,'clip_page')
    local archive=obs.obs_properties_get(p,'confirm_old')
    if not advanced then
        obs.obs_property_set_visible(page,false)
        obs.obs_property_set_visible(archive,false)
        return
    end
    local selector=obs.obs_properties_get(p,'selected_clip')
    local selected=settings_ref and obs.obs_data_get_string(settings_ref,'selected_clip') or ''
    local total,old,month,selected_ok=0,0,os.date('%Y-%m'),false
    local cache={}
    for _,item in ipairs(queue) do
        if selectable(item,cache) then
            total=total+1
            if item.src==selected then selected_ok=true end
        end
        if old_auto(item,month) and not rr.unavailable(item,cache) then old=old+1 end
    end
    if selected~='' and not selected_ok then reset_selection(settings_ref) end
    clip_pages=math.max(1,math.ceil(total/PAGE_SIZE))
    clip_page=math.min(clip_page,clip_pages)
    local skip=(clip_page-1)*PAGE_SIZE
    obs.obs_property_list_clear(selector)
    obs.obs_property_list_add_string(selector,tr('Choose a clip','Elige un clip'),'')
    local shown=0
    for i=#queue,1,-1 do
        local item=queue[i]
        if selectable(item,cache) then
            if skip>0 then skip=skip-1
            else
                local label=get_filename_from_path(item.src)
                if item.exe and item.exe~='' then label=label..' | '..item.exe end
                if item.phase=='unclassified' and item.reason and item.reason~='' then label=label..' | '..rr.translate(item.reason) end
                if item.phase=='blocked' then
                    local err=item.error or ''
                    if err:find('Source unavailable',1,true) or err:find('Origen no disponible',1,true)
                        or err:find('Drive offline',1,true) or err:find('Unidad desconectada',1,true) then
                        err=tr('Ready to retry','Listo para reintentar')
                    end
                    label=label..' | '..err
                end
                obs.obs_property_list_add_string(selector,label,item.src)
                shown=shown+1
                if shown==PAGE_SIZE then break end
            end
        end
    end
    obs.obs_property_set_description(page,string.format(tr('Clip page %d/%d — %s','Página %d/%d — %s'),clip_page,clip_pages,
        clip_page==clip_pages and tr('Back to newest','Volver al inicio') or tr('Show older clips','Ver anteriores')))
    obs.obs_property_set_visible(page,clip_pages>1)
    obs.obs_property_set_description(archive,string.format(tr('Finish tracking %d older clips','Finalizar seguimiento de %d clips anteriores'),old))
    obs.obs_property_set_visible(archive,old>0)
end

-- The editable list is a draft. Do not route a clip to a half-typed folder
-- or discard a game learned while the Scripts window was open.
local editor_base
local function sync_editor(s,force)
    if force or not editor_base or obs.obs_data_get_string(s,'game_rules_editor')==editor_base then
        editor_base=obs.obs_data_get_string(s,'game_rules_v2')
        obs.obs_data_set_string(s,'game_rules_editor',editor_base)
    end
end
local function collect_draft(s,exe,folder)
    local draft,err=parse_rules(obs.obs_data_get_string(s,'game_rules_editor'))
    if not draft then note(exe and (tr('Fix Game list first: ','Corrige la lista de juegos: ')..err) or err); return false end
    local original=parse_rules(editor_base or '') or {}
    for name,learned_folder in pairs(learned) do
        if not original[name] and not draft[name] then draft[name]=learned_folder end
    end
    if exe then draft[exe]=folder end
    return draft
end
local function apply_editor(s,exe,folder,action)
    local draft=collect_draft(s,exe,folder)
    if not draft then rr.preview=nil; return false end
    if not loaded or not storage_ok then
        note(tr('Check storage before applying rules','Revisa el almacenamiento antes de aplicar las reglas'))
        return false
    end
    local plan=rr.preview_rules(draft)
    local id=rules_text(draft)..'\n'..plan.key
    if not action or not rr.preview or rr.preview.id~=id then
        rr.preview={id=id,manual=exe~=nil,text=plan.text}
        if action or plan.count>0 or plan.unavailable>0 or plan.conflicts>0 then return false end
    end
    if action=='future' and not rr.freeze_rules(draft) then return false end
    rr.preview=nil
    if exe then learned[exe]=nil end
    obs.obs_data_set_string(s,'learned_games',rules_text(learned))
    obs.obs_data_set_string(s,'game_rules_v2',rules_text(draft))
    sync_editor(s,true)
    script_update(s)
    if action~='future' then retry(false,true,plan);flush_ready()
    else note(tr('Rules saved for future clips','Reglas guardadas para clips nuevos')) end
    return true
end
function rr.actions(p,advanced)
    local blocked=false
    for _,item in ipairs(queue) do if (item.phase=='blocked' and not rr.unavailable(item)) or item.phase=='undoing' then blocked=true;break end end
    obs.obs_property_set_visible(obs.obs_properties_get(p,'retry_blocked'),blocked)
    obs.obs_property_set_visible(obs.obs_properties_get(p,'use_obs'),not rr.auto)
    local latest=rr.last_available()
    obs.obs_property_set_visible(obs.obs_properties_get(p,'rr_open'),not not latest)
    local row=advanced and latest
    obs.obs_property_set_visible(obs.obs_properties_get(p,'last_clip'),not not row)
    obs.obs_property_set_visible(obs.obs_properties_get(p,'undo'),not not (row and rr.local_path(row.undo_from) and not exists(row.undo_from)))
    obs.obs_property_set_description(obs.obs_properties_get(p,'undo'),tr('Undo last move','Deshacer último movimiento')..
        (row and ' · '..get_filename_from_path(row.src) or ''))
end
local function refresh_ui(p)
    if settings_ref then sync_editor(settings_ref,false) end
    prune_missing_clips()
    obs.obs_property_set_description(obs.obs_properties_get(p,'status_info'),report())
    rr.show_section(p,settings_ref)
    return true
end

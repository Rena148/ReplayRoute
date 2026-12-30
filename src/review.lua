-- Share a single snapshot between status and controls. Never retain a
-- file-availability check for the next refresh or file operation.
function rr.panel_summary(view)
    if view=='settings' then return end
    local counts={}
    local unavailable,drives=rr.unavailable_rows(counts)
    return {counts=counts,unavailable=unavailable,drives=drives,last=rr.last_available()}
end
local function report(view,validation,summary)
    local lines={}
    local function add(s) lines[#lines+1]=s end
    if not storage_ok then
        add(tr('STORAGE ERROR · Check script folder permissions and the script log.',
            'ERROR DE ALMACENAMIENTO · Revisa los permisos de la carpeta y el registro del script.'))
    end
    if config_error~='' and validation==nil then
        add(tr('Moves paused · ','Movimientos en pausa · ')..config_error)
    elseif validation and validation~='' then add(validation) end
    local message=(not view or not storage_ok) and status or rr.feedback
    if message and message~=rr.probe and (view~='settings' or not storage_ok) then add(message) end
    if view=='settings' then return table.concat(lines,'\n') end

    summary=summary or rr.panel_summary(view)
    local counts,unavailable,drives=summary.counts,summary.unavailable,summary.drives
    local pending=(counts.pending or 0)+(counts.moving or 0)+(counts.undoing or 0)
    if view~='clips' then
        local active=obs.obs_frontend_replay_buffer_active()
        local state=active and 'Active' or ((buffer_status=='Active' or buffer_status=='Not checked') and 'Stopped' or buffer_status)
        add(tr('Replay Buffer: ','Búfer: ')..rr.translate(state))
        if state=='Stopped' then
            add(tr('Enable Replay Buffer in Settings → Output, then start it in OBS.',
                'Activa el búfer en Ajustes → Salida e inícialo en OBS.'))
        end
        local health,healthy=rr.health()
        local last=summary.last
        if last then
            local game=present(last.folder) and last.folder or tr('Unclassified','Sin clasificar')
            add(tr('Last game · ','Último juego · ')..game)
            add(tr('Last clip · ','Último clip · ')..get_filename_from_path(last.src))
            add(tr('Saved in · ','Guardado en · ')..rr.parent(last.src))
        elseif active and storage_ok and config_error=='' and not counts.blocked and pending==0 and #unavailable==0 then
            add(tr('Use Save Replay in OBS, then refresh here.','Usa Guardar repetición en OBS y pulsa Actualizar estado.'))
        end
        if destination_base_dir~='' and (not last or not healthy or not view) then
            add((rr.auto and tr('Automatic · ','Automática · ') or tr('Custom · ','Personalizada · '))..destination_base_dir)
        end
        if not healthy then add(health) end
        if rr.probe~='' then add(rr.probe) end
    end
    if #unavailable>0 then
        local details={}
        for drive,n in pairs(drives) do details[#details+1]=drive..' ('..n..')' end
        table.sort(details)
        if #details>0 then add(tr('Drive offline: ','Unidad desconectada: ')..table.concat(details,', ')) end
        add(tr('Unavailable clips: ','Clips no disponibles: ')..#unavailable..
            tr(' · Reconnect the drive and refresh.',' · Reconecta la unidad y actualiza.'))
    end
    local totals={}
    if pending>0 then table.insert(totals,tr('Pending: ','Pendientes: ')..pending) end
    if counts.blocked then table.insert(totals,tr('Blocked: ','Bloqueados: ')..counts.blocked) end
    if counts.unclassified then table.insert(totals,tr('Unclassified: ','Sin clasificar: ')..counts.unclassified) end
    if #totals>0 then add(table.concat(totals,' · ')) end
    if counts.unverified then
        add(tr('Verify the file in Fix and undo before retrying.',
            'Comprueba el archivo en Corregir y deshacer antes de reintentar.'))
    elseif view=='home' and (counts.unclassified or counts.blocked or #unavailable>0) then
        add(tr('Review these files in Fix and undo.','Revisa estos archivos en Corregir y deshacer.'))
    end
    return table.concat(lines,'\n')
end

local PAGE_SIZE=50
local clip_page,clip_pages=1,1
local previous_selection=''
local function selectable(item,cache)
    if item.phase=='moving' or item.phase=='undoing' or rr.unavailable(item,cache) then return false end
    if present(item.undo_from) and present(item.signature) then
        return rr.local_path(item.src) and rr.identity(item.src)==item.signature
    end
    return item.phase~='done'
end
local function reset_selection(s)
    previous_selection=''
    if s then
        obs.obs_data_set_string(s,'selected_clip','')
        obs.obs_data_set_string(s,'rr_clip_folder','')
    end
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
    rr.reindex()
    obs.obs_data_set_string(settings_ref,'unavailable_clip','')
    note(string.format(tr('Removed %d references. Videos unchanged.','Se quitaron %d referencias. Videos intactos.'),#targets))
end

function rr.show_unavailable(p,clips,summary)
    local entries=clips and (summary and summary.unavailable or rr.unavailable_rows()) or {}
    local visible=clips and #entries>0
    if not visible then rr.confirm=nil end
    local function prop(k) return obs.obs_properties_get(p,k) end
    local list=prop('unavailable_clip')
    obs.obs_property_set_visible(list,visible)
    obs.obs_property_set_visible(prop('forget_one'),visible and not rr.confirm)
    obs.obs_property_set_visible(prop('forget_all'),visible)
    obs.obs_property_set_visible(prop('cancel_forget'),visible and rr.confirm~=nil)
    if not clips then return end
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

local function fill_selector(p,clips,summary)
    rr.show_unavailable(p,clips,summary)
    local page=obs.obs_properties_get(p,'clip_page')
    obs.obs_property_set_visible(page,false)
    if not clips then return end
    local selector=obs.obs_properties_get(p,'selected_clip')
    local selected=settings_ref and obs.obs_data_get_string(settings_ref,'selected_clip') or ''
    local rows,cache,selected_index={},{},nil
    for i=#queue,1,-1 do
        local item=queue[i]
        if selectable(item,cache) then
            rows[#rows+1]=item
            if item.src==selected then selected_index=#rows end
        end
    end
    -- A new replay can push the selected clip onto the next page.
    if selected_index then clip_page=math.ceil(selected_index/PAGE_SIZE)
    elseif selected~='' then reset_selection(settings_ref) end
    obs.obs_property_set_visible(selector,#rows>0)
    if #rows==0 then
        obs.obs_property_set_description(obs.obs_properties_get(p,'rr_guide'),
            tr('No clips to correct. Save a replay and refresh here.','No hay clips para corregir. Guarda una repetición y actualiza el estado.'))
    end
    clip_pages=math.max(1,math.ceil(#rows/PAGE_SIZE))
    clip_page=math.min(clip_page,clip_pages)
    obs.obs_property_list_clear(selector)
    obs.obs_property_list_add_string(selector,tr('Choose a clip','Elige un clip'),'')
    for i=(clip_page-1)*PAGE_SIZE+1,math.min(clip_page*PAGE_SIZE,#rows) do
        local item=rows[i]
        local label=get_filename_from_path(item.src)
        if present(item.exe) then label=label..' · '..item.exe end
        if item.phase=='unclassified' then label=label..tr(' · Unclassified',' · Sin clasificar') end
        if item.phase=='blocked' then label=label..tr(' · Blocked',' · Bloqueado') end
        obs.obs_property_list_add_string(selector,label,item.src)
    end
    obs.obs_property_set_description(page,string.format(tr('Clip page %d/%d — %s','Página %d/%d — %s'),clip_page,clip_pages,
        clip_page==clip_pages and tr('Back to newest','Volver al inicio') or tr('Show older clips','Ver anteriores')))
    obs.obs_property_set_visible(page,clip_pages>1)
end

local function resume_storage()
    -- Never checkpoint a queue that failed to load. A failed save, however,
    -- can leave pending work in memory with no timer and no blocked row.
    if loaded and not storage_ok and persist() then
        note(tr('Queue saved','Cola guardada'))
        schedule()
    end
end
local function refresh_ui(p,reconcile)
    rr.show_section(p,settings_ref,reconcile)
    return true
end

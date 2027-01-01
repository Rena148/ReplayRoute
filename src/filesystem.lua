local function norm(p)
    -- The active queue already contains normal Win32 paths. Avoid rebuilding
    -- every path with three pattern substitutions during each lookup.
    if not p or p=='' then return '' end
    if not p:find('/',1,true) and not p:find('\\\\',1,true) and p:sub(-1)~='\\' then return p end
    p=p:gsub('/', '\\')
    local prefix=p:sub(1,2)=='\\\\' and '\\' or ''
    p=prefix..(p:gsub('\\+','\\'))
    if p:match('^[A-Za-z]:\\+$') then return p:sub(1,3) end
    return (p:gsub('\\+$',''))
end
local function key(p) return norm(p):lower() end
local function exists(p) return kernel32.GetFileAttributesW(to_wide(p)) ~= 4294967295 end
local function directory(p)
    local a = tonumber(kernel32.GetFileAttributesW(to_wide(p)))
    return a ~= 4294967295 and bit.band(a,16) ~= 0
end
local function is_reserved_name(s)
    -- Win32 ignores spaces before an extension and recognizes superscript
    -- device numbers as well as their ASCII equivalents.
    local stem = (s:match('^[^.]+') or ''):upper():gsub(' +$','')
    stem=stem:gsub('¹','1'):gsub('²','2'):gsub('³','3')
    return stem == 'CON' or stem == 'PRN' or stem == 'AUX' or stem == 'NUL'
        or stem == 'CONIN$' or stem == 'CONOUT$'
        or stem:match('^COM[1-9]$') ~= nil or stem:match('^LPT[1-9]$') ~= nil
end
local function safe_folder(s)
    if not s or s == '' or s:find('[%z\1-\31<>:"/\\|?*]') or s:match('[%. ]$') then return false end
    if s:sub(1,1) == '.' then return false end
    return not is_reserved_name(s)
end
local function valid_base(p)
    if not p:match('^[A-Za-z]:\\') then return false end
    for part in p:sub(4):gmatch('[^\\]+') do
        if part=='..' or part=='.' or part:find('[%z\1-\31<>:"|?*]') or part:match('[%. ]$') or is_reserved_name(part) then return false end
    end
    return true
end
local function join(dir,name)
    return dir..(dir:sub(-1)=='\\' and '' or '\\')..name
end
local function mkdir(p)
    if directory(p) then return true end
    local parent = p:match('^(.*)\\[^\\]+$')
    if parent and parent:match('^[A-Za-z]:$') then parent=parent..'\\' end
    if not parent or #parent < 3 or parent==p then return false, tr('Drive or folder unavailable: ','Unidad o carpeta no disponible: ')..p end
    local ok, err = mkdir(parent)
    if not ok then return false, err end
    if kernel32.CreateDirectoryW(to_wide(p),nil) == 0 and not directory(p) then
        return false, rr.winerr(tonumber(kernel32.GetLastError()))..': '..p
    end
    return true
end
local function local_mount(path)
    -- Reserve room for the whole input including a trailing slash. Avoid
    -- allocating 64 KiB twice per file during bulk previews on ordinary paths.
    local capacity=math.max(260,#path+2)
    local mount=ffi.new('wchar_t[?]',capacity)
    if kernel32.GetVolumePathNameW(to_wide(path),mount,capacity)==0 then return nil end
    if kernel32.GetDriveTypeW(mount)==4 then return nil end
    return from_wide(mount):lower()
end
local function same_volume(src,dir)
    local a,b=local_mount(src),local_mount(dir)
    if not a or not b then return false end
    if a==b then return true end
    local first,second=ffi.new('wchar_t[64]'),ffi.new('wchar_t[64]')
    return kernel32.GetVolumeNameForVolumeMountPointW(to_wide(a),first,64)~=0
       and kernel32.GetVolumeNameForVolumeMountPointW(to_wide(b),second,64)~=0
       and from_wide(first):lower()==from_wide(second):lower()
end
function rr.parent(p)
    local d=norm(p):match('^(.*)\\[^\\]+$')
    return d and norm(#d==2 and d..'\\' or d) or ''
end
function rr.output()
    if obs.obs_frontend_get_current_record_output_path then
        local ok,p=pcall(obs.obs_frontend_get_current_record_output_path)
        if ok and type(p)=='string' and p~='' then return norm(p) end
    end
    return rr.last_dir or ''
end
function rr.update_base()
    if rr.auto then destination_base_dir=rr.output() end
end
function rr.current_base(item)
    if not rr.auto then return destination_base_dir end
    return rr.parent(item.original and item.original~='' and item.original or item.src)
end
-- A queued save keeps its original destination across edits and restarts.
function rr.base(item)
    return item.base and item.base~='' and item.base or rr.current_base(item)
end
function rr.local_path(path)
    if not valid_base(path) then return false end
    local drive=kernel32.GetDriveTypeW(to_wide(path:sub(1,3)))
    return drive==2 or drive==3 or drive==6
end
-- Availability is a view of the current volumes, never a persisted verdict.
-- Keep the previous phase so reconnecting a drive restores the original work.
function rr.offline(path,cache)
    local drive=(path or ''):match('^([A-Za-z]:)[/\\]')
    if not drive then return false end
    drive=drive:upper()
    if cache and cache[drive]~=nil then return cache[drive] end
    local kind=kernel32.GetDriveTypeW(to_wide(drive..'\\'))
    local missing=kind==0 or kind==1 or (kind==2 and not directory(drive..'\\'))
    if cache then cache[drive]=missing end
    return missing
end

-- In-flight moves and undo operations must keep their recovery records.
function rr.unavailable(item,cache)
    if item.phase=='done' or item.phase=='pending' or item.phase=='moving'
        or item.phase=='undoing' or (item.dst and item.dst~='') then return false end
    if rr.offline(item.src,cache) then return true end
    return item.phase=='blocked' and not exists(item.src)
end

function rr.unavailable_rows(counts)
    local rows,drives,cache={},{},{}
    for _,item in ipairs(queue) do
        if rr.unavailable(item,cache) then
            rows[#rows+1]=item
            if rr.offline(item.src,cache) then
                local drive=item.src:sub(1,2):upper()
                drives[drive]=(drives[drive] or 0)+1
            end
        elseif counts then
            counts[item.phase]=(counts[item.phase] or 0)+1
            if item.phase=='blocked' and item.file_id=='?' then
                counts.unverified=(counts.unverified or 0)+1
            end
        end
    end
    return rows,drives
end

-- ERROR_FILE_NOT_FOUND with a readable parent is stronger evidence than
-- ERROR_PATH_NOT_FOUND (missing mount), access denied or a transient I/O error.
function rr.gone(path)
    path=norm(path)
    if not rr.local_path(path) then return false end
    if kernel32.GetFileAttributesW(to_wide(path))~=4294967295 then return false end
    local err=tonumber(kernel32.GetLastError())
    return err==2 and directory(rr.parent(path))
end
function rr.info_identity(f)
    if bit.band(f.attributes,0x410)~=0 or (f.indexHigh==0 and f.indexLow==0) then return nil end
    return table.concat({f.volume,f.indexHigh,f.indexLow,f.created.dwHighDateTime,f.created.dwLowDateTime,
        f.sizeHigh,f.sizeLow,f.written.dwHighDateTime,f.written.dwLowDateTime},':')
end
function rr.identity(path)
    -- Inspect the link itself. A rename would move a reparse point, while
    -- opening it normally would report the identity of its target.
    local h=kernel32.CreateFileW(to_wide(path),0,7,nil,3,0x00200000,nil) -- FILE_FLAG_OPEN_REPARSE_POINT
    if h==nil or h==ffi.cast('HANDLE',-1) then return nil end
    local f=ffi.new('RR_FILE_INFO')
    local ok=kernel32.GetFileInformationByHandle(h,f)
    kernel32.CloseHandle(h)
    if ok~=0 then return rr.info_identity(f) end
end
-- NTFS may inherit the previous creation time when reusing a filename.
-- Only reconcile this during a rename. Keep strict comparisons on retries.
function rr.after_rename(expected,actual)
    if not actual or expected==actual then return actual end
    local pattern='^(%d+:%d+:%d+):%d+:%d+:(%d+:%d+:%d+:%d+)$'
    local before,metadata=(expected or ''):match(pattern)
    local after,current=actual:match(pattern)
    if before and before==after and metadata==current then return actual end
end
function rr.winerr(code)
    local messages={
        [2]=tr('File missing','Archivo ausente'),[3]=tr('Path unavailable','Ruta no disponible'),
        [5]=tr('Access denied. Check folder permissions','Acceso denegado. Revisa los permisos'),
        [17]=tr('Different volume','Volumen distinto'),[32]=tr('File still in use','Archivo en uso'),
        [33]=tr('File locked','Archivo bloqueado'),[80]=tr('Name already exists','Nombre ocupado'),
        [112]=tr('Disk full','Disco lleno'),[183]=tr('Name already exists','Nombre ocupado'),
        [206]=tr('Path too long','Ruta demasiado larga')}
    return (messages[code] or tr('File operation failed','Error de archivo'))..' (Windows '..code..')'
end
function rr.valid_template(t)
    if t=='' then return true end
    local s=t:gsub('{game}','Game'):gsub('{date}','2026-01-01'):gsub('{time}','12-00-00')
        :gsub('{original}','clip'):gsub('{number}','001'):gsub('{category}','Normal'):gsub('{session}','2026-01-01 12-00-00 - 001')
    return #t<=120 and not s:find('[{}]') and safe_folder(s)
end
function rr.filename(item,folder,template)
    template=template or rr.template
    local name=get_filename_from_path(item.original or item.src)
    if not item.stamp or item.stamp=='' or template=='' then return name end
    local stem,ext=name:match('^(.*)(%.[^.]*)$')
    if not stem then return name end
    local vars={game=folder,date=item.stamp:sub(1,10),time=item.stamp:sub(12,19),
        original=stem,number=item.stamp:sub(21),session=item.session or '',
        category=item.category and item.category~='' and item.category or 'Normal'}
    local result=template:gsub('{(%a+)}',vars)
    if #result+#ext>240 or not safe_folder(result) then return name end
    return result..ext
end
local function note(s,transient)
    -- Routine lifecycle messages join the next checkpoint. They need not
    -- rewrite an otherwise unchanged queue whenever OBS exits.
    if not transient then rr.history_dirty=true end
    rr.feedback=s
    status = s
    table.insert(history, os.date('%Y-%m-%d %H:%M:%S')..' '..s)
    while #history > 80 do table.remove(history,1) end
    obs.blog(obs.LOG_INFO, '[ReplayRoute] '..s)
end

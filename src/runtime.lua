--[[
    ReplayRoute 3.7.1 - OBS Replay Buffer clip organizer for Windows.
    Native Win32 calls through LuaJIT FFI; no external shell processes.
]]

local obs = obslua
local ffi = require("ffi")

-- Native Win32 declarations.
ffi.cdef[[
    typedef void* HWND;
    typedef void* HANDLE;
    typedef unsigned long DWORD;
    typedef int BOOL;
    typedef const wchar_t* LPCWSTR;
    typedef wchar_t* LPWSTR;
    typedef const char* LPCSTR;
    typedef char* LPSTR;
    typedef uintptr_t ULONG_PTR;

    HWND GetForegroundWindow(void);
    DWORD GetWindowThreadProcessId(HWND hWnd, DWORD* lpdwProcessId);
    HANDLE OpenProcess(DWORD dwDesiredAccess, BOOL bInheritHandle, DWORD dwProcessId);
    BOOL QueryFullProcessImageNameW(HANDLE hProcess, DWORD dwFlags, LPWSTR lpExeName, DWORD* lpdwSize);
    BOOL CloseHandle(HANDLE hObject);

    BOOL CreateDirectoryW(LPCWSTR lpPathName, void* lpSecurityAttributes);
    BOOL MoveFileExW(LPCWSTR lpExistingFileName, LPCWSTR lpNewFileName, DWORD dwFlags);

    int MultiByteToWideChar(unsigned int CodePage, DWORD dwFlags, LPCSTR lpMultiByteStr, int cbMultiByte, LPWSTR lpWideCharStr, int cchWideChar);
    int WideCharToMultiByte(unsigned int CodePage, DWORD dwFlags, LPCWSTR lpWideCharStr, int cchWideChar, LPSTR lpMultiByteStr, int cbMultiByte, LPCSTR lpDefaultChar, BOOL* lpUsedDefaultChar);

    typedef struct {
        DWORD dwSize;
        DWORD cntUsage;
        DWORD th32ProcessID;
        ULONG_PTR th32DefaultHeapID;
        DWORD th32ModuleID;
        DWORD cntThreads;
        DWORD th32ParentProcessID;
        long pcPriClassBase;
        DWORD dwFlags;
        wchar_t szExeFile[260];
    } PROCESSENTRY32W;

    HANDLE CreateToolhelp32Snapshot(DWORD dwFlags, DWORD th32ProcessID);
    BOOL Process32FirstW(HANDLE hSnapshot, PROCESSENTRY32W* lppe);
    BOOL Process32NextW(HANDLE hSnapshot, PROCESSENTRY32W* lppe);
]]

local user32 = ffi.load("user32")
local kernel32 = ffi.load("kernel32")

-- Constants
local PROCESS_QUERY_LIMITED_INFORMATION = 0x1000
local TH32CS_SNAPPROCESS = 0x00000002
local CP_UTF8 = 65001

-- Configuration
local destination_base_dir = ""
local rr = {auto=true, es=false, template='', display=false, probe='', names={}, serial=0, exclusions={}, manifests=true, layout=''}
local function tr(en,es) return rr.es and es or en end
local default_folder = "Unclassified"
local subfolder_by_date = false
local auto_start_replay_buffer = true
local auto_create_game_folders = true

-- Populated by the user or learned after successful deliveries.
local game_rules = {}

-- UTF-8 / UTF-16 conversion for Windows paths
local function to_wide(utf8_str)
    local len = kernel32.MultiByteToWideChar(CP_UTF8, 0, utf8_str, -1, nil, 0)
    if len <= 0 then return nil end
    local buf = ffi.new("wchar_t[?]", len)
    kernel32.MultiByteToWideChar(CP_UTF8, 0, utf8_str, -1, buf, len)
    return buf
end

local function from_wide(wide_str)
    local len = kernel32.WideCharToMultiByte(CP_UTF8, 0, wide_str, -1, nil, 0, nil, nil)
    if len <= 0 then return "" end
    local buf = ffi.new("char[?]", len)
    kernel32.WideCharToMultiByte(CP_UTF8, 0, wide_str, -1, buf, len, nil, nil)
    return ffi.string(buf)
end

local function get_filename_from_path(path)
    return path:match("^.+[/\\](.+)$") or path
end

ffi.cdef[[
DWORD GetLastError(void);
DWORD GetFileAttributesW(LPCWSTR name);
unsigned int GetDriveTypeW(LPCWSTR root);
BOOL GetVolumePathNameW(LPCWSTR path, LPWSTR mount, DWORD length);
BOOL GetVolumeNameForVolumeMountPointW(LPCWSTR mount, LPWSTR volume, DWORD length);
BOOL RemoveDirectoryW(LPCWSTR lpPathName);
]]
if not pcall(ffi.typeof,'RR_WIN32_FIND_DATAW') then
    ffi.cdef[[
    typedef struct { DWORD dwLowDateTime; DWORD dwHighDateTime; } RR_FILETIME;
    typedef struct {
        DWORD dwFileAttributes;
        RR_FILETIME ftCreationTime;
        RR_FILETIME ftLastAccessTime;
        RR_FILETIME ftLastWriteTime;
        DWORD nFileSizeHigh;
        DWORD nFileSizeLow;
        DWORD dwReserved0;
        DWORD dwReserved1;
        wchar_t cFileName[260];
        wchar_t cAlternateFileName[14];
    } RR_WIN32_FIND_DATAW;
    HANDLE FindFirstFileW(LPCWSTR lpFileName, RR_WIN32_FIND_DATAW* lpFindFileData);
    BOOL FindNextFileW(HANDLE hFindFile, RR_WIN32_FIND_DATAW* lpFindFileData);
    BOOL FindClose(HANDLE hFindFile);
    ]]
end
if not pcall(ffi.typeof,'RR_FILE_INFO') then
    ffi.cdef[[
    typedef struct {
        DWORD attributes; RR_FILETIME created, accessed, written;
        DWORD volume, sizeHigh, sizeLow, links, indexHigh, indexLow;
    } RR_FILE_INFO;
    typedef struct { long left, top, right, bottom; } RR_RECT;
    typedef struct { DWORD cbSize; RR_RECT rcMonitor, rcWork; DWORD flags; } RR_MONITORINFO;
    HANDLE CreateFileW(LPCWSTR,DWORD,DWORD,void*,DWORD,DWORD,HANDLE);
    BOOL GetFileInformationByHandle(HANDLE,RR_FILE_INFO*);
    BOOL GetWindowRect(HWND,RR_RECT*);
    HANDLE MonitorFromWindow(HWND,DWORD);
    BOOL GetMonitorInfoW(HANDLE,RR_MONITORINFO*);
    DWORD GetFileVersionInfoSizeW(LPCWSTR,DWORD*);
    BOOL GetFileVersionInfoW(LPCWSTR,DWORD,DWORD,void*);
    BOOL VerQueryValueW(const void*,LPCWSTR,void**,unsigned int*);
    ]]
end
local queue, history = {}, {}
local state_path = script_path() .. 'obs_organizer_state.json'
local loaded, storage_ok = false, true
local status, config_error = 'Loading', ''
local settings_ref
local process_queue, schedule
local fields = {'src','dst','exe','folder','reason','phase','error','attempts','next','month','original','routing','name','undo_from','signature','stamp',
    'file_id','name_template','batch','seq','undo_batch','undo_stack','skip_rule',
    'layout','category','session','capture_date','origin_source','base','fix_tail'}

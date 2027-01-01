-- Replace persistence mocks with the actual installed libobs JSON implementation.
local ffi=require('ffi')
ffi.cdef[[
void* obs_data_create(void);
void obs_data_release(void*);
void obs_data_set_int(void*, const char*, long long);
long long obs_data_get_int(void*,const char*);
void obs_data_set_string(void*,const char*,const char*);
const char* obs_data_get_string(void*,const char*);
void* obs_data_array_create(void);
void obs_data_array_release(void*);
size_t obs_data_array_push_back(void*,void*);
size_t obs_data_array_count(void*);
void* obs_data_array_item(void*,size_t);
void obs_data_set_array(void*,const char*,void*);
void* obs_data_get_array(void*,const char*);
bool obs_data_save_json_safe(void*,const char*,const char*,const char*);
void* obs_data_create_from_json_file_safe(const char*,const char*);
]]
local lib=ffi.load(assert(os.getenv('OBS_BIN'))..'/obs.dll')
local fields={'src','dst','exe','folder','reason','phase','error','attempts','next','month','original','routing','name','undo_from','signature','stamp',
    'file_id','name_template','batch','seq','undo_batch','undo_stack','skip_rule',
    'layout','category','session','capture_date','origin_source','base','fix_tail'}
local function save(d,path)
 local native=lib.obs_data_create()
 if d.format then
  for k,v in pairs(d) do lib.obs_data_set_string(native,k,v) end
  local ok=lib.obs_data_save_json_safe(native,path,'tmp','bak')
  lib.obs_data_release(native);return ok
 end
 lib.obs_data_set_int(native,'version',d.version)
 if d.history then lib.obs_data_set_string(native,'history',d.history) end
 if d.compacted_intent then lib.obs_data_set_string(native,'compacted_intent',d.compacted_intent) end
 for _,k in ipairs({'snapshot_tag','append_to'}) do if d[k] then lib.obs_data_set_string(native,k,d[k]) end end
 if d.base_id then lib.obs_data_set_string(native,'base_id',d.base_id) end
 local arr=lib.obs_data_array_create()
 for _,row in ipairs(d.queue) do
  local n=lib.obs_data_create()
  for _,f in ipairs(fields) do if row[f] then lib.obs_data_set_string(n,f,row[f]) end end
  lib.obs_data_array_push_back(arr,n);lib.obs_data_release(n)
 end
 lib.obs_data_set_array(native,'queue',arr);lib.obs_data_array_release(arr)
 local ok=lib.obs_data_save_json_safe(native,path,'tmp','bak');lib.obs_data_release(native);return ok
end
local function load(path)
 local n=lib.obs_data_create_from_json_file_safe(path,'bak');if n==nil then return nil end
 local d={version=tonumber(lib.obs_data_get_int(n,'version')),history=ffi.string(lib.obs_data_get_string(n,'history'))}
 d.compacted_intent=ffi.string(lib.obs_data_get_string(n,'compacted_intent'))
 for _,k in ipairs({'snapshot_tag','append_to'}) do d[k]=ffi.string(lib.obs_data_get_string(n,k)) end
 d.base_id=ffi.string(lib.obs_data_get_string(n,'base_id'))
 local arr=lib.obs_data_get_array(n,'queue')
 if arr~=nil then
  d.queue={}
  for i=0,tonumber(lib.obs_data_array_count(arr))-1 do
   local row=lib.obs_data_array_item(arr,i);local t={}
   for _,f in ipairs(fields) do t[f]=ffi.string(lib.obs_data_get_string(row,f)) end
   table.insert(d.queue,t);lib.obs_data_release(row)
  end
  lib.obs_data_array_release(arr)
 end
 lib.obs_data_release(n);return d
end
ffi.cdef[[
void *obs_data_create_from_json_file(const char*);
bool obs_data_has_user_value(void*,const char*);
]]
local function preferences(path)
 local n=lib.obs_data_create_from_json_file(path);if n==nil then return nil end
 local d={}
 for _,key in ipairs({'format','game_rules_v2','learned_games','default_folder','destination_base_dir',
   'rr_language','rr_template','rr_layout','rr_exclusions','rr_manifests','rr_rename','rr_category_1','rr_category_2',
   'rr_category_3','rr_idle','rr_notification','subfolder_by_date','auto_start_replay_buffer','auto_create_game_folders','rr_display'}) do
  if lib.obs_data_has_user_value(n,key) then d[key]=ffi.string(lib.obs_data_get_string(n,key)) end
 end
 lib.obs_data_release(n);return d
end
return {save=save,load=load,preferences=preferences}

-- Use the real Lua bindings, preferences objects and property controls.
-- OBS installs the callback helpers only inside its frontend.
local root=assert(os.getenv('OBS_ROUTER_TEST_ROOT'))
local dll=os.getenv('OBS_BIN')..'/../../data/obs-scripting/64bit/obslua.dll'
local open=assert(package.loadlib(dll,'luaopen_obslua'))
local o=open()
local buttons={}
function script_path() return root..'/' end
function o.obs_properties_add_button(p,k,label,callback)
    buttons[k]=callback
    return o.obs_properties_add_text(p,k,label,o.OBS_TEXT_INFO)
end
function o.obs_property_set_modified_callback() end
function o.obs_frontend_get_current_record_output_path() return root end
function o.obs_get_locale() return 'es-MX' end
function o.obs_frontend_get_current_scene() return nil end
function o.obs_frontend_replay_buffer_active() return false end
function o.obs_frontend_add_event_callback() end
function o.obs_frontend_remove_event_callback() end
function o.obs_get_signal_handler() end
function o.signal_handler_connect() end
function o.signal_handler_disconnect() end
function o.timer_add() end
function o.timer_remove() end
function o.blog() end
OBS_ORGANIZER_TEST={foreground=function() return nil end}
dofile(os.getenv('RR_SCRIPT') or 'obs_replay_organizer.lua')
local s=o.obs_data_create()
script_defaults(s)
assert(o.obs_data_get_string(s,'game_rules_v2')=='' and o.obs_data_get_string(s,'destination_base_dir')=='')
o.obs_data_set_bool(s,'show_options',true)
-- ReplayRoute 2.3.1 persisted no optional rename or undo fields.
-- Recreate a drive change using only synthetic files in this test root.
local d=o.obs_data_create()
local a=o.obs_data_array_create()
o.obs_data_set_int(d,'version',2)
for i=1,4 do
    local item=o.obs_data_create()
    local path=(root..'/legacy-'..i..'.mp4'):gsub('/','\\')
    local file=assert(io.open(path,'wb'));file:write('legacy-'..i);file:close()
    for k,v in pairs({src=path,original=path,exe='rocketleague.exe',folder='Rocket League',
        phase='blocked',routing='auto',reason='Captured by Game Capture',month='2026-12',attempts='1'}) do
        o.obs_data_set_string(item,k,v)
    end
    o.obs_data_array_push_back(a,item);o.obs_data_release(item)
end
o.obs_data_set_array(d,'queue',a);o.obs_data_array_release(a)
assert(o.obs_data_save_json_safe(d,root..'/obs_organizer_state.json','tmp','bak'))
o.obs_data_release(d)
script_load(s)
local p=script_properties()
assert(o.obs_properties_get(p,'rr_display') and o.obs_properties_get(p,'rr_template'))
assert(o.obs_property_description(o.obs_properties_get(p,'test_detection'))=='Probar detección')
buttons.test_detection(p)
assert(#OBS_ORGANIZER_TEST.queue==4 and OBS_ORGANIZER_TEST.queue[1].phase=='blocked')
buttons.retry_blocked(p)
for i=1,4 do
    assert(OBS_ORGANIZER_TEST.tick())
    local f=assert(io.open(root..'/Rocket League/legacy-'..i..'.mp4','rb'))
    assert(f:read('*a')=='legacy-'..i);f:close()
end
local t=OBS_ORGANIZER_TEST
local offline
for _,letter in ipairs({'Z','Y','X','W','V'}) do
    if t.rr.offline(letter..':\\') then offline=letter..':\\offline-test.mkv';break end
end
assert(offline)
table.insert(t.queue,{src=offline,phase='blocked',attempts=1,exe='example.exe',next=0})
buttons.refresh(p)
assert(o.obs_property_visible(o.obs_properties_get(p,'unavailable_clip')))
assert(not o.obs_property_visible(o.obs_properties_get(p,'retry_blocked')))
assert(t.report():find('Unidad desconectada',1,true))
buttons.forget_all(p)
assert(#t.queue==5 and o.obs_property_visible(o.obs_properties_get(p,'cancel_forget')))
buttons.forget_all(p)
assert(#t.queue==4 and not o.obs_property_visible(o.obs_properties_get(p,'unavailable_clip')))
buttons.rr_export(p)
d=assert(o.obs_data_create_from_json_file(root..'/ReplayRoute-settings.json'))
assert(o.obs_data_get_string(d,'format')=='ReplayRoute-settings-1')
o.obs_data_release(d)
o.obs_data_set_string(s,'rr_template','{game}')
buttons.rr_import(p)
assert(o.obs_data_get_string(s,'rr_template')=='')
o.obs_properties_destroy(p)
script_unload()
o.obs_data_release(s)
print('PASS: native OBS properties, v2.3.1 queue migration, language and preferences')

import assert from 'node:assert/strict';
import fengari from 'fengari';

export function runLua(code) {
  const { lua, lauxlib, lualib, to_luastring, to_jsstring } = fengari;
  const state = lauxlib.luaL_newstate();
  try {
    lualib.luaL_openlibs(state);
    const status = lauxlib.luaL_dostring(state, to_luastring(code));
    if (status !== lua.LUA_OK) assert.fail(to_jsstring(lua.lua_tostring(state, -1)));
  } finally { lua.lua_close(state); }
}

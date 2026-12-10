--[[
WakeMyPc - LuCI controller
Copyright (c) 2026 WakeMyPc contributors
License: MIT
]]--

module("luci.controller.wakemypc", package.seeall)

local http = require "luci.http"
local fs   = require "nixio.fs"

local UCI_CONFIG  = "wakemypc"
local BOT_BIN     = "/usr/bin/wakemypc"
local BOT_INIT    = "/etc/init.d/wakemypc"
local UNINSTALLER = "/usr/lib/wakemypc/uninstall.sh"
local UPDATER     = "/usr/lib/wakemypc/update.sh"
local RAW_BASE    = "https://raw.githubusercontent.com/griggsdevel/luci-app-wakemypc/main"
local REPO_RAW    = "https://raw.githubusercontent.com/griggsdevel/luci-app-wakemypc"

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

local function uci_cursor()
	return require("luci.model.uci").cursor()
end

local function sh(cmd)
	local f = io.popen(cmd .. " 2>&1")
	if not f then
		return ""
	end
	local out = f:read("*a") or ""
	f:close()
	return out
end

local function trim(s)
	s = tostring(s or "")
	s = s:gsub("^%s+", "")
	s = s:gsub("%s+$", "")
	return s
end

local function jesc(s)
	s = tostring(s or "")
	s = s:gsub("\\", "\\\\")
	s = s:gsub('"', '\\"')
	s = s:gsub("\r", "\\r")
	s = s:gsub("\n", "\\n")
	s = s:gsub("\t", "\\t")
	s = s:gsub("%c", " ")
	return s
end

local function shellq(s)
	return "'" .. tostring(s or ""):gsub("'", "'\\''") .. "'"
end

local function is_ipv4(ip)
	if not ip or ip == "" then
		return false
	end
	local a, b, c, d = ip:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
	if not a then
		return false
	end
	for _, v in ipairs({ a, b, c, d }) do
		if tonumber(v) > 255 then
			return false
		end
	end
	return true
end

-- The bot is a shell script, so /proc/<pid>/cmdline contains
-- "/bin/sh /usr/bin/wakemypc". Scanning /proc avoids matching our own
-- `pgrep` command line.
local function bot_running()
	local dir = fs.dir("/proc")

	if not dir then
		return false
	end

	for entry in dir do
		if entry:match("^%d+$") then
			local f = io.open("/proc/" .. entry .. "/cmdline", "r")
			if f then
				local cmd = f:read("*a") or ""
				f:close()
				if cmd:find(BOT_BIN, 1, true) then
					return true
				end
			end
		end
	end

	return false
end

local function pc_config()
	local c = uci_cursor()
	return {
		name = c:get(UCI_CONFIG, "pc", "name") or "",
		ip   = c:get(UCI_CONFIG, "pc", "ip") or "",
		mac  = c:get(UCI_CONFIG, "pc", "mac") or "",
		user = c:get(UCI_CONFIG, "pc", "ssh_user") or "",
		key  = c:get(UCI_CONFIG, "pc", "ssh_key") or "/root/.ssh/id_ed25519"
	}
end

-- Probe the PC over SSH. Returns true / false / nil (cannot test).
local function pc_online()
	local pc = pc_config()

	if not is_ipv4(pc.ip) or pc.user == "" then
		return nil
	end

	if not pc.user:match("^[%w%._%-]+$") then
		return nil
	end

	local cmd = string.format(
		"ssh -o BatchMode=yes -o StrictHostKeyChecking=no " ..
		"-o UserKnownHostsFile=/dev/null -o LogLevel=ERROR " ..
		"-o ConnectTimeout=5 -i %s %s@%s 'echo ok'",
		shellq(pc.key), pc.user, pc.ip
	)

	return sh(cmd):find("ok", 1, true) ~= nil
end

local function service(cmd)
	return sh(BOT_INIT .. " " .. cmd)
end

local function set_enabled(value)
	local c = uci_cursor()
	c:set(UCI_CONFIG, "bot", "enabled", value)
	c:commit(UCI_CONFIG)
end

-- Full status payload (bot + pc + version), optionally with a command output.
local function bot_version()
	local f = io.open(BOT_BIN, "r")

	if not f then
		return "?"
	end

	local txt = f:read("*a") or ""
	f:close()

	return txt:match('BOT_VERSION="([^"]+)"') or "?"
end

-- Semver-ish comparison by numeric parts.
local function ver_parts(v)
	local t = {}
	for n in tostring(v or ""):gmatch("%d+") do
		t[#t + 1] = tonumber(n)
	end
	return t
end

-- ver_gt("1.0.13", "1.0.12") -> true
local function ver_gt(a, b)
	local x, y = ver_parts(a), ver_parts(b)
	local n = #x
	if #y > n then
		n = #y
	end
	for i = 1, n do
		local xi = x[i] or 0
		local yi = y[i] or 0
		if xi > yi then return true end
		if xi < yi then return false end
	end
	return false
end

local LATEST_CACHE = "/tmp/wakemypc.latest"
local LATEST_TTL   = 90

local function read_latest_cache()
	local f = io.open(LATEST_CACHE, "r")
	if not f then
		return nil, nil
	end
	local txt = f:read("*a") or ""
	f:close()
	local v, ts = txt:match("^(%S+)%s+(%d+)")
	return v, tonumber(ts)
end

local function write_latest_cache(v)
	local f = io.open(LATEST_CACHE, "w")
	if f then
		f:write(v, " ", tostring(os.time()), "\n")
		f:close()
	end
end

-- Latest commit SHA on main. raw.githubusercontent.com ignores cache-busting
-- query strings and keeps a 5-minute CDN cache, so the raw main URL can still
-- return the previous release right after a push. Fetching by an immutable
-- commit SHA avoids that window.
local function github_latest_sha()
	local api = "https://api.github.com/repos/griggsdevel/luci-app-wakemypc/git/ref/heads/main"
	local txt = sh("curl -fsSL --max-time 8 " ..
		"-H 'Accept: application/vnd.github+json' " ..
		"-H 'User-Agent: luci-app-wakemypc' " .. shellq(api))
	local sha = txt and txt:match('"sha"%s*:%s*"(%x+)"')
	return sha
end

-- Latest BOT_VERSION from GitHub. The result is cached locally for 90 s (the
-- LuCI page calls status on every load/refresh).
local function fetch_latest()
	local sha = github_latest_sha()
	local url

	if sha then
		url = REPO_RAW .. "/" .. sha .. "/files/usr/bin/wakemypc"
	else
		url = RAW_BASE .. "/files/usr/bin/wakemypc?ts=" .. tostring(os.time())
	end

	local txt = sh("curl -fsSL --max-time 8 -H 'Cache-Control: no-cache' " .. shellq(url))
	if not txt or txt == "" then
		txt = sh("wget -qO- --timeout=8 " .. shellq(url))
	end
	local v = txt and txt:match('BOT_VERSION="([^"]+)"')
	return v or nil
end

local function latest_version()
	local cached, ts = read_latest_cache()
	local now = os.time()

	if cached and ts and (now - ts) >= 0 and (now - ts) < LATEST_TTL then
		return cached, true
	end

	local v = fetch_latest()
	if v then
		write_latest_cache(v)
		return v, true
	end

	if cached then
		return cached, false
	end

	return "", false
end

-- Full status payload (bot + pc + version), optionally with a command output.
local function status_json(output, ok_override)
	local pc = pc_online()
	local state
	local cur      = bot_version()
	local latest, latest_ok = latest_version()
	local upd      = (latest_ok and latest ~= "" and ver_gt(latest, cur)) and "true" or "false"
	local ok       = (ok_override == nil) and true or ok_override

	if pc == true then
		state = "on"
	elseif pc == false then
		state = "off"
	else
		state = "unknown"
	end

	local fields = string.format(
		'"ok":%s,"bot":%s,"pc":"%s","version":"%s","latest":"%s","latest_ok":%s,"update_available":%s',
		ok and "true" or "false", bot_running() and "true" or "false", state,
		jesc(cur), jesc(latest), latest_ok and "true" or "false", upd)

	if output and output ~= "" then
		fields = fields .. ',"output":"' .. jesc(trim(output)) .. '"'
	end

	return "{" .. fields .. "}"
end

local function wait_until(pred, seconds)
	local i

	for i = 1, seconds do
		if pred() then
			return true
		end
		sh("sleep 1")
	end

	return pred()
end

-- Stop must be synchronous: procd may spend a few seconds on SIGTERM/SIGKILL
-- and may even respawn once while stopping. Kill leftovers so the UI never
-- reports a stale "running" state.
local function do_stop()
	set_enabled("0")
	local out = service("stop")
	local i

	for i = 1, 6 do
		if not bot_running() then
			break
		end
		sh("killall wakemypc >/dev/null 2>&1")
		sh("sleep 1")
	end

	return out
end

local function do_start()
	set_enabled("1")
	service("enable")
	local out = service("start")
	wait_until(bot_running, 5)
	return out
end

local function do_restart()
	do_stop()
	return do_start()
end

local function read_logs()
	local out = sh("logread | grep wakemypc | tail -n 50")

	if trim(out) == "" then
		out = sh("logread -e wakemypc | tail -n 50")
	end

	if trim(out) == "" then
		out = "(no log entries yet: logread | grep wakemypc)"
	end

	return out
end

-- Resolve the API base the same way the bot does: proxy=google uses google_url.
local function effective_api_base(c)
	local proxy  = c:get(UCI_CONFIG, "bot", "proxy") or ""
	local base   = c:get(UCI_CONFIG, "bot", "api_base") or ""
	local google = c:get(UCI_CONFIG, "bot", "google_url") or ""

	if proxy == "google" and google ~= "" then
		base = google
	end

	if base == "" then
		base = "https://api.telegram.org"
	end

	return (base:gsub("/+$", ""))
end

local function check_token()
	local c    = uci_cursor()
	local tok  = c:get(UCI_CONFIG, "bot", "token") or ""

	if tok == "" then
		return { ok = false, error = "Token is empty / Токен не задан" }
	end

	local base = effective_api_base(c)
	local url
	if base:find("script.google.com", 1, true) then
		url = base .. "?bot_token=" .. tok .. "&method=getMe&args=%7B%7D"
	else
		url = base .. "/bot" .. tok .. "/getMe"
	end
	local res = sh("curl -fsSL --max-time 20 " .. shellq(url))

	if res == "" then
		return { ok = false, error = "No response from API / API не отвечает" }
	end

	local username = res:match('"username"%s*:%s*"([^"]+)"')
	local ok_field = res:match('"ok"%s*:%s*true')
	local desc     = res:match('"description"%s*:%s*"([^"]+)"')

	if ok_field and username then
		return { ok = true, username = username }
	end

	return { ok = false, error = desc or trim(res):sub(1, 200) }
end

local function scan_lan()
	local out = sh("ip neigh show")
	local list = {}

	for line in out:gmatch("[^\r\n]+") do
		local ip, mac = line:match("^(%d+%.%d+%.%d+%.%d+)%s+dev%s+%S+%s+lladdr%s+([%x][%x]:[%x][%x]:[%x][%x]:[%x][%x]:[%x][%x]:[%x][%x])")
		if ip and mac then
			local state = line:match("%s([A-Z]+)%s*$") or ""
			list[#list + 1] = { ip = ip, mac = mac:lower(), state = state }
		end
	end

	return list
end

-- Pull the latest files from GitHub. update.sh does the version check and the
-- file replacement; when it is not installed yet, fetch it once and run it.
-- The exit code is part of the result: the UI must show ok=false on failure.
local function do_update()
	local cmd
	local sha  = github_latest_sha()
	local base = sha and (REPO_RAW .. "/" .. sha) or RAW_BASE
	local url  = shellq(base .. "/update.sh")
	local run_new = "NONINTERACTIVE=1 sh /tmp/wmp-update.sh </dev/null"
	local run_old = "NONINTERACTIVE=1 sh " .. UPDATER .. " </dev/null"

	-- Pass the already resolved SHA to the updater, so it does not have to
	-- resolve "main" again (and cannot fall back to a stale main CDN copy).
	if sha then
		run_new = "WAKEMYPC_BRANCH=" .. sha .. " " .. run_new
	end

	if fs.access(UPDATER) then
		-- Always run the updater from GitHub: the installed copy may be from an
		-- older release (1.0.12 compared only BOT_VERSION and did not migrate
		-- config/offset). The installed copy is only a fallback.
		local dl = "(curl -fsSL --max-time 30 -o /tmp/wmp-update.sh " .. url ..
			" || wget -qO /tmp/wmp-update.sh " .. url .. ")"

		cmd = "if " .. dl .. "; then " .. run_new .. "; " ..
			"else " .. run_old .. "; fi"
	else
		cmd = "(curl -fsSL --max-time 30 -o /tmp/wmp-update.sh " .. url ..
			" || wget -qO /tmp/wmp-update.sh " .. url ..
			") && " .. run_new
	end

	-- sh() does not expose the exit status, so append a marker and parse it.
	local out = sh("{ " .. cmd .. " ; } 2>&1; echo \"__WMP_RC:$?\"")
	local rc  = tonumber(out:match("__WMP_RC:(%d+)")) or 1
	out = out:gsub("%s*__WMP_RC:%d+%s*$", "")

	-- A successful update must not keep serving the cached "latest" version.
	sh("rm -f " .. LATEST_CACHE)
	sh("rm -f /tmp/luci-indexcache* ; rm -rf /tmp/luci-modulecache")

	return { ok = (rc == 0), rc = rc, output = out }
end

local function do_remove()
	if fs.access(UNINSTALLER) then
		local out = sh("NONINTERACTIVE=1 sh " .. UNINSTALLER)
		sh("rm -f /tmp/luci-indexcache* ; rm -rf /tmp/luci-modulecache")
		return out
	end

	-- Fallback when the installer copy is missing.
	local out = {}
	out[#out + 1] = service("stop")
	out[#out + 1] = service("disable")
	sh("rm -f " .. BOT_INIT .. " " .. BOT_BIN)
	sh("rm -f /usr/lib/lua/luci/controller/wakemypc.lua")
	sh("rm -f /usr/lib/lua/luci/model/cbi/wakemypc.lua")
	sh("rm -rf /usr/lib/lua/luci/view/wakemypc")
	sh("rm -f /etc/config/wakemypc /tmp/wakemypc.*")
	sh("rm -f /etc/wakemypc.offset /etc/wakemypc.bot_id /etc/wakemypc.bootstrap")
	sh("rm -f /tmp/luci-indexcache* ; rm -rf /tmp/luci-modulecache")
	out[#out + 1] = "[WakeMyPc] removed / удалено"
	return table.concat(out, "\n")
end

-- ---------------------------------------------------------------------------
-- Dispatcher
-- ---------------------------------------------------------------------------

function index()
	if not fs.access("/etc/config/wakemypc") then
		return
	end

	entry({"admin", "services", "wakemypc"},
		cbi("wakemypc"),
		_("WakeMyPc"), 60).dependent = true

	entry({"admin", "services", "wakemypc", "control"},
		call("action_control")).dependent = true
end

function action_control()
	local action = http.formvalue("action") or ""
	local body

	if action == "status" then
		body = status_json()

	elseif action == "start" then
		body = status_json(do_start())

	elseif action == "stop" then
		body = status_json(do_stop())

	elseif action == "restart" then
		body = status_json(do_restart())

	elseif action == "update" then
		local r = do_update()
		body = status_json(r.output, r.ok)

	elseif action == "logs" then
		body = string.format('{"ok":true,"logs":"%s"}', jesc(read_logs()))

	elseif action == "checktoken" then
		local r    = check_token()
		local name = r.username and ("@" .. r.username) or ""
		body = string.format('{"ok":%s,"username":"%s","error":"%s"}',
			r.ok and "true" or "false", jesc(name), jesc(r.error or ""))

	elseif action == "scan" then
		local list = scan_lan()
		local items = {}

		for _, d in ipairs(list) do
			items[#items + 1] = string.format(
				'{"ip":"%s","mac":"%s","state":"%s"}',
				jesc(d.ip), jesc(d.mac), jesc(d.state))
		end

		body = string.format('{"ok":true,"devices":[%s]}', table.concat(items, ","))

	elseif action == "remove" then
		if http.formvalue("confirm") ~= "DELETE" then
			body = '{"ok":false,"error":"confirmation required / нужно подтверждение"}'
		else
			body = string.format('{"ok":true,"output":"%s"}', jesc(do_remove()))
		end

	else
		body = '{"ok":false,"error":"unknown action / неизвестное действие"}'
	end

	http.prepare_content("application/json")
	http.write(body)
end

--[[
WakeMyPc - LuCI configuration model (CBI)
Copyright (c) 2026 WakeMyPc contributors
License: MIT
]]--

local fs   = require "nixio.fs"
local i18n = require "luci.i18n"
local uci  = require "luci.model.uci".cursor()

local VIEW    = "/usr/lib/lua/luci/view/wakemypc/status.htm"
local THEME   = "/usr/lib/lua/luci/view/wakemypc/theme.htm"
local BOT_BIN = "/usr/bin/wakemypc"
local CONFIG  = "wakemypc"

local m, s, o

-- ---------------------------------------------------------------------------
-- Language
--
-- "auto" follows the LuCI language, otherwise ru/en. The same option is read
-- by the bot, so one setting drives both the web interface and the messages.
-- ---------------------------------------------------------------------------

local LANG_OPT = uci:get(CONFIG, "bot", "lang")
local UI_LANG  = nil

if i18n and i18n.context and i18n.context.lang and i18n.context.lang ~= "" then
	UI_LANG = i18n.context.lang
else
	UI_LANG = uci:get("luci", "main", "lang")
end

if not UI_LANG or UI_LANG == "" then
	UI_LANG = "en"
end

local LANG = LANG_OPT

if not LANG or LANG == "" or LANG == "auto" then
	LANG = UI_LANG
end

local IS_RU = LANG:sub(1, 2) == "ru"

local RU = {
	["Telegram bot that powers a home PC on via Wake-on-LAN and shuts it down or reboots it over SSH."] = "Telegram-Р В±Р С•РЎвЂљ: Р Р†Р С”Р В»РЎР‹РЎвЂЎР В°Р ВµРЎвЂљ Р Т‘Р С•Р СР В°РЎв‚¬Р Р…Р С‘Р в„– Р СџР С™ РЎвЂЎР ВµРЎР‚Р ВµР В· Wake-on-LAN Р С‘ Р Р†РЎвЂ№Р С”Р В»РЎР‹РЎвЂЎР В°Р ВµРЎвЂљ/Р С—Р ВµРЎР‚Р ВµР В·Р В°Р С–РЎР‚РЎС“Р В¶Р В°Р ВµРЎвЂљ Р ВµР С–Р С• Р С—Р С• SSH.",
	["Bot settings"] = "Р СњР В°РЎРѓРЎвЂљРЎР‚Р С•Р в„–Р С”Р С‘ Р В±Р С•РЎвЂљР В°",
	["Language"] = "Р Р‡Р В·РЎвЂ№Р С”",
	["Auto (LuCI)"] = "Р С’Р Р†РЎвЂљР С• (Р С”Р В°Р С” Р Р† LuCI)",
	["Interface and bot messages. 'Auto' follows the LuCI language."] = "Р Р‡Р В·РЎвЂ№Р С” Р С‘Р Р…РЎвЂљР ВµРЎР‚РЎвЂћР ВµР в„–РЎРѓР В° Р С‘ РЎРѓР С•Р С•Р В±РЎвЂ°Р ВµР Р…Р С‘Р в„– Р В±Р С•РЎвЂљР В°. Р’В«Р С’Р Р†РЎвЂљР С•Р’В» РІР‚вЂќ Р С”Р В°Р С” Р Р† LuCI.",
	["Bot Token"] = "Р СћР С•Р С”Р ВµР Р… Р В±Р С•РЎвЂљР В°",
	["Token from @BotFather. Stored only in /etc/config/wakemypc."] = "Р СћР С•Р С”Р ВµР Р… Р С‘Р В· @BotFather. Р ТђРЎР‚Р В°Р Р…Р С‘РЎвЂљРЎРѓРЎРЏ РЎвЂљР С•Р В»РЎРЉР С”Р С• Р Р† /etc/config/wakemypc.",
	["Allowed Telegram ID"] = "Р В Р В°Р В·РЎР‚Р ВµРЎв‚¬РЎвЂР Р…Р Р…РЎвЂ№Р в„– Telegram ID",
	["Only this user may control the bot. Send /start to @userinfobot to get your numeric ID."] = "Р СћР С•Р В»РЎРЉР С”Р С• РЎРЊРЎвЂљР С•РЎвЂљ Р С—Р С•Р В»РЎРЉР В·Р С•Р Р†Р В°РЎвЂљР ВµР В»РЎРЉ Р СР С•Р В¶Р ВµРЎвЂљ РЎС“Р С—РЎР‚Р В°Р Р†Р В»РЎРЏРЎвЂљРЎРЉ Р В±Р С•РЎвЂљР С•Р С. Р Р€Р В·Р Р…Р В°РЎвЂљРЎРЉ РЎвЂЎР С‘РЎРѓР В»Р С•Р Р†Р С•Р в„– ID: /start РЎС“ @userinfobot.",
	["Notify when the PC comes online"] = "Р Р€Р Р†Р ВµР Т‘Р С•Р СР В»РЎРЏРЎвЂљРЎРЉ Р С• Р Р†Р С”Р В»РЎР‹РЎвЂЎР ВµР Р…Р С‘Р С‘ Р СџР С™",
	["Send an automatic 'PC is up' message after the PC was offline. Off by default: the bot only answers your commands."] = "Р С’Р Р†РЎвЂљР С•Р СР В°РЎвЂљР С‘РЎвЂЎР ВµРЎРѓР С”Р С‘ РЎРѓР С•Р С•Р В±РЎвЂ°Р В°РЎвЂљРЎРЉ, РЎвЂЎРЎвЂљР С• Р СџР С™ Р Р†Р С”Р В»РЎР‹РЎвЂЎР С‘Р В»РЎРѓРЎРЏ, Р С—Р С•РЎРѓР В»Р Вµ Р С—Р ВµРЎР‚Р С‘Р С•Р Т‘Р В° Р Р…Р ВµР Т‘Р С•РЎРѓРЎвЂљРЎС“Р С—Р Р…Р С•РЎРѓРЎвЂљР С‘. Р СџР С• РЎС“Р СР С•Р В»РЎвЂЎР В°Р Р…Р С‘РЎР‹ Р Р†РЎвЂ№Р С”Р В»РЎР‹РЎвЂЎР ВµР Р…Р С•: Р В±Р С•РЎвЂљ Р С•РЎвЂљР Р†Р ВµРЎвЂЎР В°Р ВµРЎвЂљ РЎвЂљР С•Р В»РЎРЉР С”Р С• Р Р…Р В° Р С”Р С•Р СР В°Р Р…Р Т‘РЎвЂ№.",
	["API Base URL"] = "Р вЂР В°Р В·Р С•Р Р†РЎвЂ№Р в„– URL API",
	["Default is https://api.telegram.org. You may put a Cloudflare Worker or any reverse proxy in front of Telegram."] = "Р СџР С• РЎС“Р СР С•Р В»РЎвЂЎР В°Р Р…Р С‘РЎР‹ https://api.telegram.org. Р СљР С•Р В¶Р Р…Р С• РЎС“Р С”Р В°Р В·Р В°РЎвЂљРЎРЉ Cloudflare Worker Р С‘Р В»Р С‘ Р Т‘РЎР‚РЎС“Р С–Р С•Р в„– Р С—РЎР‚Р С•Р С”РЎРѓР С‘ Р С—Р ВµРЎР‚Р ВµР Т‘ Telegram.",
	["Check token"] = "Р СџРЎР‚Р С•Р Р†Р ВµРЎР‚Р С‘РЎвЂљРЎРЉ РЎвЂљР С•Р С”Р ВµР Р…",
	["PC settings"] = "Р СњР В°РЎРѓРЎвЂљРЎР‚Р С•Р в„–Р С”Р С‘ Р СџР С™",
	["PC name"] = "Р ВР СРЎРЏ Р СџР С™",
	["Display name used in bot messages."] = "Р С›РЎвЂљР С•Р В±РЎР‚Р В°Р В¶Р В°Р ВµР СР С•Р Вµ Р С‘Р СРЎРЏ Р Р† РЎРѓР С•Р С•Р В±РЎвЂ°Р ВµР Р…Р С‘РЎРЏРЎвЂ¦ Р В±Р С•РЎвЂљР В°.",
	["MAC address"] = "MAC-Р В°Р Т‘РЎР‚Р ВµРЎРѓ",
	["MAC address of the PC network card. Required for Wake-on-LAN."] = "MAC-Р В°Р Т‘РЎР‚Р ВµРЎРѓ РЎРѓР ВµРЎвЂљР ВµР Р†Р С•Р в„– Р С”Р В°РЎР‚РЎвЂљРЎвЂ№ Р СџР С™. Р СњРЎС“Р В¶Р ВµР Р… Р Т‘Р В»РЎРЏ Wake-on-LAN.",
	["IP address"] = "IP-Р В°Р Т‘РЎР‚Р ВµРЎРѓ",
	["Static IP (or DHCP reservation) of the PC in your LAN."] = "Р РЋРЎвЂљР В°РЎвЂљР С‘РЎвЂЎР ВµРЎРѓР С”Р С‘Р в„– IP (Р С‘Р В»Р С‘ РЎР‚Р ВµР В·Р ВµРЎР‚Р Р†Р С‘РЎР‚Р С•Р Р†Р В°Р Р…Р С‘Р Вµ DHCP) Р СџР С™ Р Р† Р В»Р С•Р С”Р В°Р В»РЎРЉР Р…Р С•Р в„– РЎРѓР ВµРЎвЂљР С‘.",
	["LAN interface"] = "LAN-Р С‘Р Р…РЎвЂљР ВµРЎР‚РЎвЂћР ВµР в„–РЎРѓ",
	["Interface used to send the magic packet (etherwake -i)."] = "Р ВР Р…РЎвЂљР ВµРЎР‚РЎвЂћР ВµР в„–РЎРѓ Р Т‘Р В»РЎРЏ Р С•РЎвЂљР С—РЎР‚Р В°Р Р†Р С”Р С‘ magic-Р С—Р В°Р С”Р ВµРЎвЂљР В° (etherwake -i).",
	["SSH user"] = "SSH-Р С—Р С•Р В»РЎРЉР В·Р С•Р Р†Р В°РЎвЂљР ВµР В»РЎРЉ",
	["Account name used for SSH login on the PC (for example: user)."] = "Р ВР СРЎРЏ РЎС“РЎвЂЎРЎвЂРЎвЂљР Р…Р С•Р в„– Р В·Р В°Р С—Р С‘РЎРѓР С‘ Р Т‘Р В»РЎРЏ Р Р†РЎвЂ¦Р С•Р Т‘Р В° Р С—Р С• SSH Р Р…Р В° Р СџР С™ (Р Р…Р В°Р С—РЎР‚Р С‘Р СР ВµРЎР‚: user).",
	["SSH key path"] = "Р СџРЎС“РЎвЂљРЎРЉ Р С” SSH-Р С”Р В»РЎР‹РЎвЂЎРЎС“",
	["Private key on the router used to log into the PC without a password."] = "Р СџРЎР‚Р С‘Р Р†Р В°РЎвЂљР Р…РЎвЂ№Р в„– Р С”Р В»РЎР‹РЎвЂЎ Р Р…Р В° РЎР‚Р С•РЎС“РЎвЂљР ВµРЎР‚Р Вµ Р Т‘Р В»РЎРЏ Р Р†РЎвЂ¦Р С•Р Т‘Р В° Р Р…Р В° Р СџР С™ Р В±Р ВµР В· Р С—Р В°РЎР‚Р С•Р В»РЎРЏ.",
	["Find PC"] = "Р СњР В°Р в„–РЎвЂљР С‘ Р СџР С™",
	["Scans the ARP table (ip neigh) and fills MAC/IP from the selected device."] = "Р РЋР С”Р В°Р Р…Р С‘РЎР‚РЎС“Р ВµРЎвЂљ ARP-РЎвЂљР В°Р В±Р В»Р С‘РЎвЂ РЎС“ (ip neigh) Р С‘ Р С—Р С•Р Т‘РЎРѓРЎвЂљР В°Р Р†Р В»РЎРЏР ВµРЎвЂљ MAC/IP Р Р†РЎвЂ№Р В±РЎР‚Р В°Р Р…Р Р…Р С•Р С–Р С• РЎС“РЎРѓРЎвЂљРЎР‚Р С•Р в„–РЎРѓРЎвЂљР Р†Р В°.",
	["Control"] = "Р Р€Р С—РЎР‚Р В°Р Р†Р В»Р ВµР Р…Р С‘Р Вµ",
	["Buttons talk to the same LuCI session and return JSON."] = "Р С™Р Р…Р С•Р С—Р С”Р С‘ РЎР‚Р В°Р В±Р С•РЎвЂљР В°РЎР‹РЎвЂљ РЎвЂЎР ВµРЎР‚Р ВµР В· РЎвЂљР ВµР С”РЎС“РЎвЂ°РЎС“РЎР‹ РЎРѓР ВµРЎРѓРЎРѓР С‘РЎР‹ LuCI Р С‘ Р Р†Р С•Р В·Р Р†РЎР‚Р В°РЎвЂ°Р В°РЎР‹РЎвЂљ JSON.",
	["Danger zone"] = "Р Р€Р Т‘Р В°Р В»Р ВµР Р…Р С‘Р Вµ",
	["Type DELETE and press the button to remove WakeMyPc from this router completely."] = "Р вЂ™Р Р†Р ВµР Т‘Р С‘ DELETE Р С‘ Р Р…Р В°Р В¶Р СР С‘ Р С”Р Р…Р С•Р С—Р С”РЎС“, РЎвЂЎРЎвЂљР С•Р В±РЎвЂ№ Р С—Р С•Р В»Р Р…Р С•РЎРѓРЎвЂљРЎРЉРЎР‹ РЎС“Р Т‘Р В°Р В»Р С‘РЎвЂљРЎРЉ WakeMyPc РЎРѓ РЎР‚Р С•РЎС“РЎвЂљР ВµРЎР‚Р В°.",
	["Delete completely"] = "Р Р€Р Т‘Р В°Р В»Р С‘РЎвЂљРЎРЉ Р С—Р С•Р В»Р Р…Р С•РЎРѓРЎвЂљРЎРЉРЎР‹",
	["Confirmation word"] = "Р РЋР В»Р С•Р Р†Р С• Р С—Р С•Р Т‘РЎвЂљР Р†Р ВµРЎР‚Р В¶Р Т‘Р ВµР Р…Р С‘РЎРЏ",
	["not found"] = "Р Р…Р Вµ Р Р…Р В°Р в„–Р Т‘Р ВµР Р…",
	["Telegram proxy (Cloudflare Worker)"] = "Р СџРЎР‚Р С•Р С”РЎРѓР С‘ Р Т‘Р В»РЎРЏ Telegram (Cloudflare Worker)",
	["Telegram Bot API may be blocked in your network. Deploy this Worker and put its address into 'API Base URL' above. A WebSocket proxy (tg-ws-proxy) will not work here - it answers 426 Upgrade Required."] =
		"Telegram Bot API Р СР С•Р В¶Р ВµРЎвЂљ Р В±РЎвЂ№РЎвЂљРЎРЉ Р Р…Р ВµР Т‘Р С•РЎРѓРЎвЂљРЎС“Р С—Р ВµР Р… Р С‘Р В· Р Р†Р В°РЎв‚¬Р ВµР в„– РЎРѓР ВµРЎвЂљР С‘. Р В Р В°Р В·Р Р†Р ВµРЎР‚Р Р…Р С‘РЎвЂљР Вµ РЎРЊРЎвЂљР С•РЎвЂљ Worker Р С‘ Р Р†РЎРѓРЎвЂљР В°Р Р†РЎРЉРЎвЂљР Вµ Р ВµР С–Р С• Р В°Р Т‘РЎР‚Р ВµРЎРѓ Р Р† Р’В«Р вЂР В°Р В·Р С•Р Р†РЎвЂ№Р в„– URL APIР’В» Р Р†РЎвЂ№РЎв‚¬Р Вµ. WebSocket-Р С—РЎР‚Р С•Р С”РЎРѓР С‘ (tg-ws-proxy) Р В·Р Т‘Р ВµРЎРѓРЎРЉ Р Р…Р Вµ Р С—Р С•Р Т‘Р С•Р в„–Р Т‘РЎвЂРЎвЂљ РІР‚вЂќ Р С•Р Р… Р С•РЎвЂљР Р†Р ВµРЎвЂЎР В°Р ВµРЎвЂљ 426 Upgrade Required.",
	["1. dash.cloudflare.com -> Workers & Pages -> Create -> Worker."] = "1. dash.cloudflare.com РІвЂ вЂ™ Workers & Pages РІвЂ вЂ™ Create РІвЂ вЂ™ Worker.",
	["2. Paste the code below and press Deploy."] = "2. Р вЂ™РЎРѓРЎвЂљР В°Р Р†РЎРЉРЎвЂљР Вµ Р С”Р С•Р Т‘ Р Р…Р С‘Р В¶Р Вµ Р С‘ Р Р…Р В°Р В¶Р СР С‘РЎвЂљР Вµ Deploy.",
	["3. Copy the Worker address (https://NAME.ACCOUNT.workers.dev)."] = "3. Р РЋР С”Р С•Р С—Р С‘РЎР‚РЎС“Р в„–РЎвЂљР Вµ Р В°Р Т‘РЎР‚Р ВµРЎРѓ Worker'Р В° (https://Р ВР СљР Р‡.Р С’Р С™Р С™Р С’Р Р€Р СњР Сћ.workers.dev).",
	["4. Paste it into 'API Base URL', Save & Apply, then 'Check token'."] = "4. Р вЂ™РЎРѓРЎвЂљР В°Р Р†РЎРЉРЎвЂљР Вµ Р ВµР С–Р С• Р Р† Р’В«Р вЂР В°Р В·Р С•Р Р†РЎвЂ№Р в„– URL APIР’В», РЎРѓР С•РЎвЂ¦РЎР‚Р В°Р Р…Р С‘РЎвЂљР Вµ Р С‘ Р Р…Р В°Р В¶Р СР С‘РЎвЂљР Вµ Р’В«Р СџРЎР‚Р С•Р Р†Р ВµРЎР‚Р С‘РЎвЂљРЎРЉ РЎвЂљР С•Р С”Р ВµР Р…Р’В».",
	["Worker code"] = "Р С™Р С•Р Т‘ Worker'Р В°",
	["Copy"] = "Р С™Р С•Р С—Р С‘РЎР‚Р С•Р Р†Р В°РЎвЂљРЎРЉ",
	["Copied"] = "Р РЋР С”Р С•Р С—Р С‘РЎР‚Р С•Р Р†Р В°Р Р…Р С•",
	["Selected - press Ctrl+C"] = "Р вЂ™РЎвЂ№Р Т‘Р ВµР В»Р ВµР Р…Р С• РІР‚вЂќ Р Р…Р В°Р В¶Р СР С‘ Ctrl+C",
	["The PC side is removed separately: run windows/remove-ssh.ps1 in PowerShell on the PC. It deletes the router key and uninstalls the OpenSSH Server."] =
		"Р СџР С™ РЎС“Р В±Р С‘РЎР‚Р В°Р ВµРЎвЂљРЎРѓРЎРЏ Р С•РЎвЂљР Т‘Р ВµР В»РЎРЉР Р…Р С•: Р В·Р В°Р С—РЎС“РЎРѓРЎвЂљР С‘ windows/remove-ssh.ps1 Р Р† PowerShell Р Р…Р В° Р СџР С™. Р РЋР С”РЎР‚Р С‘Р С—РЎвЂљ РЎС“Р Т‘Р В°Р В»Р С‘РЎвЂљ Р С”Р В»РЎР‹РЎвЂЎ РЎР‚Р С•РЎС“РЎвЂљР ВµРЎР‚Р В° Р С‘ РЎРѓР Р…Р ВµРЎРѓРЎвЂРЎвЂљ OpenSSH Server."
}

local function T(str)
	if IS_RU then
		return RU[str] or str
	end
	return str
end

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

local function sh(cmd)
	local f = io.popen(cmd .. " 2>&1")
	if not f then
		return ""
	end
	local out = f:read("*a") or ""
	f:close()
	return out
end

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

local function pc_state()
	local ip   = uci:get(CONFIG, "pc", "ip") or ""
	local user = uci:get(CONFIG, "pc", "ssh_user") or ""
	local key  = uci:get(CONFIG, "pc", "ssh_key") or "/root/.ssh/id_ed25519"

	if not ip:match("^%d+%.%d+%.%d+%.%d+$") or user == "" or not user:match("^[%w%._%-]+$") then
		return "unknown"
	end

	local cmd = string.format(
		"ssh -o BatchMode=yes -o StrictHostKeyChecking=no " ..
		"-o UserKnownHostsFile=/dev/null -o LogLevel=ERROR " ..
		"-o ConnectTimeout=4 -i '%s' %s@%s 'echo ok'",
		key:gsub("'", ""), user, ip
	)

	if sh(cmd):find("ok", 1, true) then
		return "on"
	end

	return "off"
end

-- Page theme: header + CSS, read from a view file so it stays editable.
local function theme_widget()
	local f = io.open(THEME, "r")
	local txt = ""

	if f then
		txt = f:read("*a") or ""
		f:close()
	end

	return txt
end

-- Render the control panel view and substitute placeholders.
local function control_panel()
	local f = io.open(VIEW, "r")
	local txt = ""

	if f then
		txt = f:read("*a") or ""
		f:close()
	end

	if txt == "" then
		return "<em>view/wakemypc/status.htm " .. T("not found") .. "</em>"
	end

	local url  = luci.dispatcher.build_url("admin", "services", "wakemypc", "control")
	local csrf = ""

	if luci.dispatcher.context then
		csrf = luci.dispatcher.context.authsession
			or luci.dispatcher.context.token
			or ""
	end

	if csrf == "" and luci.http and luci.http.getcookie then
		csrf = luci.http.getcookie("sysauth_https")
			or luci.http.getcookie("sysauth")
			or ""
	end

	local map = {
		__CONTROL_URL__ = url,
		__CSRF_TOKEN__  = csrf,
		__BOT_RUN__     = bot_running() and "1" or "0",
		__PC_STATE__    = pc_state(),
		__LANG__        = IS_RU and "ru" or "en"
	}

	for k, v in pairs(map) do
		txt = txt:gsub(k, function() return v end)
	end

	return txt
end

local function token_widget()
	return string.format([[
<div class="cbi-value">
	<div class="cbi-value-title">&nbsp;</div>
	<div class="cbi-value-field">
		<button type="button" class="cbi-button cbi-button-action" onclick="wmpCheckToken()">СЂСџвЂќвЂ %s</button>
		<span id="wmp-token-result" style="margin-left:10px"></span>
	</div>
</div>]], T("Check token"))
end

local function scan_widget()
	return string.format([[
<div class="cbi-value">
	<div class="cbi-value-title">&nbsp;</div>
	<div class="cbi-value-field">
		<button type="button" class="cbi-button cbi-button-action" onclick="wmpScan()">СЂСџвЂќР‹ %s</button>
		<span id="wmp-scan-info" style="margin-left:10px"></span>
		<div class="cbi-value-description">%s</div>
		<div id="wmp-scan-result"></div>
	</div>
</div>]], T("Find PC"), T("Scans the ARP table (ip neigh) and fills MAC/IP from the selected device."))
end

local function delete_widget()
	return string.format([[
<div class="cbi-value">
	<div class="cbi-value-title">%s</div>
	<div class="cbi-value-field">
		<input type="text" id="wmp-delete-confirm" class="cbi-input-text" style="width:160px" placeholder="DELETE" />
		<button type="button" class="cbi-button cbi-button-remove" onclick="wmpRemove()">СЂСџвЂ”вЂ %s</button>
		<span id="wmp-remove-result" style="margin-left:10px"></span>
		<div class="cbi-value-description" style="margin-top:12px">%s</div>
	</div>
</div>]], T("Confirmation word"), T("Delete completely"),
		T("The PC side is removed separately: run windows/remove-ssh.ps1 in PowerShell on the PC. It deletes the router key and uninstalls the OpenSSH Server."))
end

-- LuCI's DummyValue + rawhtml renders the value twice on ucode-based LuCI
-- (once raw, once HTML-escaped), so the widget is emitted by a custom
-- render() that writes exactly once.
local function raw_option(section_obj, name, builder)
	local opt = section_obj:option(DummyValue, name, " ")
	opt.render = function(self, scope, section)
		local http = require "luci.http"
		http.write(builder())
	end
	return opt
end

-- ---------------------------------------------------------------------------
-- Cloudflare Worker: HTTP proxy for the Telegram Bot API
--
-- The bot speaks plain HTTPS to /bot<token>/<method>. In networks where
-- api.telegram.org is blocked, a Worker can forward those calls. A WebSocket
-- proxy (tg-ws-proxy) is a different thing and answers 426 Upgrade Required.
-- ---------------------------------------------------------------------------

local WORKER_JS = [==[
/*
 * Cloudflare Worker: HTTP proxy for the Telegram Bot API.
 * Worker -> https://api.telegram.org/bot<token>/<method>
 * Deploy, then put https://<name>.<account>.workers.dev into "API Base URL".
 */
const URL_PATH_REGEX = /^\/bot(?<bot_token>[^/]+)\/(?<api_method>[a-z]+)/i;

/* Downloads: /file/bot<token>/<file_path> */
const FILE_PATH_REGEX = /^\/file\/bot(?<bot_token>[^/]+)\/(?<file_path>.+)/i;

async function handleTelegramRequest(request) {
	const url = new URL(request.url);
	url.hostname = 'api.telegram.org';
	const newRequest = new Request(url.toString(), request);
	return await fetch(newRequest);
}

function handleRootRequest() {
	const result = 'Everything looks good! You are ready to use your CloudFlare worker.';
	return new Response(JSON.stringify({ ok: true, result }), {
		status: 200,
		statusText: result,
		headers: { 'content-type': 'application/json' },
	});
}

async function handle404Request() {
	const description = 'No matching route found';
	const error_code = 404;
	return new Response(JSON.stringify({ ok: false, error_code, description }), {
		status: error_code,
		statusText: description,
		headers: { 'content-type': 'application/json' },
	});
}

async function handleRequest(request) {
	const { pathname } = new URL(request.url);

	if (URL_PATH_REGEX.test(pathname) || FILE_PATH_REGEX.test(pathname)) {
		return await handleTelegramRequest(request);
	}

	if (pathname === '/') {
		return handleRootRequest();
	}

	return handle404Request();
}

addEventListener('fetch', (event) => {
	event.respondWith(handleRequest(event.request));
});
]==]

local function worker_widget()
	local esc = WORKER_JS:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")
	local copied = T("Copied"):gsub("'", "\\'")
	local selected = T("Selected - press Ctrl+C"):gsub("'", "\\'")

	return [[
<div class="cbi-value">
	<div class="cbi-value-title">]] .. T("Worker code") .. [[</div>
	<div class="cbi-value-field">
		<ol style="margin:0 0 10px 0;padding-left:22px">
			<li>]] .. T("1. dash.cloudflare.com -> Workers & Pages -> Create -> Worker.") .. [[</li>
			<li>]] .. T("2. Paste the code below and press Deploy.") .. [[</li>
			<li>]] .. T("3. Copy the Worker address (https://NAME.ACCOUNT.workers.dev).") .. [[</li>
			<li>]] .. T("4. Paste it into 'API Base URL', Save & Apply, then 'Check token'.") .. [[</li>
		</ol>
		<textarea id="wmp-worker-code" class="cbi-input-text" readonly spellcheck="false"
			style="width:100%;height:340px;font-family:monospace;font-size:12px">]] .. esc .. [[</textarea>
		<button type="button" class="cbi-button cbi-button-action" style="margin-top:8px"
			onclick="wmpCopyWorker()">СЂСџвЂњвЂ№ ]] .. T("Copy") .. [[</button>
		<span id="wmp-copy-result" style="margin-left:10px"></span>
	</div>
</div>
<script>
function wmpCopyWorker() {
	var t = document.getElementById('wmp-worker-code');
	var r = document.getElementById('wmp-copy-result');
	if (!t) { return; }
	t.focus();
	t.select();
	t.setSelectionRange(0, t.value.length);
	var ok = false;
	try { ok = document.execCommand('copy'); } catch (e) { }
	if (navigator.clipboard && navigator.clipboard.writeText) {
		navigator.clipboard.writeText(t.value);
		ok = true;
	}
	if (r) { r.textContent = ok ? ']] .. copied .. [[' : ']] .. selected .. [['; }
}
</script>]]
end

-- ---------------------------------------------------------------------------
-- Map and sections
-- ---------------------------------------------------------------------------

m = Map(CONFIG, "WakeMyPc",
	T("Telegram bot that powers a home PC on via Wake-on-LAN and shuts it down or reboots it over SSH."))

m.redirect = luci.dispatcher.build_url("admin", "services", "wakemypc")

-- 0. Header -----------------------------------------------------------------

s = m:section(SimpleSection)
raw_option(s, "_theme", theme_widget)

-- 1. Bot settings -----------------------------------------------------------

s = m:section(NamedSection, "bot", "bot", T("Bot settings"))
s.addremove = false
s.anonymous = false

o = s:option(ListValue, "lang", T("Language"))
o:value("auto", T("Auto (LuCI)"))
o:value("ru", "Р В РЎС“РЎРѓРЎРѓР С”Р С‘Р в„–")
o:value("en", "English")
o.default = "auto"
o.rmempty = false
o.description = T("Interface and bot messages. 'Auto' follows the LuCI language.")

o = s:option(Value, "token", T("Bot Token"))
o.password = true
o.rmempty = false
o.datatype = "string"
o.description = T("Token from @BotFather. Stored only in /etc/config/wakemypc.")

o = s:option(Value, "allowed_id", T("Allowed Telegram ID"))
o.rmempty = false
o.datatype = "uinteger"
o.placeholder = "123456789"
o.description = T("Only this user may control the bot. Send /start to @userinfobot to get your numeric ID.")

o = s:option(Flag, "notify", T("Notify when the PC comes online"))
o.default = "0"
o.rmempty = false
o.description = T("Send an automatic 'PC is up' message after the PC was offline. Off by default: the bot only answers your commands.")

o = s:option(ListValue, "proxy", T("Telegram API proxy"))
o:value("cloudflare", T("Cloudflare Worker"))
o:value("google", T("Google Apps Script"))
o:value("custom", T("Custom URL"))
o.default = "cloudflare"
o.description = T("Choose how the bot reaches Telegram.")

o = s:option(Value, "google_url", T("Google Apps Script URL"))
o.default = ""
o.placeholder = "https://script.google.com/macros/s/.../exec"
o.description = T("Web App URL of the Google Apps Script proxy. Used when the proxy is 'Google Apps Script'.")
o = s:option(Value, "api_base", T("API Base URL"))
o.default = "https://api.telegram.org"
o.placeholder = "https://api.telegram.org"
o.description = T("Default is https://api.telegram.org. You may put a Cloudflare Worker or any reverse proxy in front of Telegram.")

raw_option(s, "_token_check", token_widget)

-- 1b. Cloudflare Worker proxy ------------------------------------------------

s = m:section(SimpleSection)
s.title = T("Telegram proxy (Cloudflare Worker)")
s.description = T("Telegram Bot API may be blocked in your network. Deploy this Worker and put its address into 'API Base URL' above. A WebSocket proxy (tg-ws-proxy) will not work here - it answers 426 Upgrade Required.")

raw_option(s, "_worker", worker_widget)

-- 2. PC settings ------------------------------------------------------------

s = m:section(NamedSection, "pc", "pc", T("PC settings"))
s.addremove = false
s.anonymous = false

o = s:option(Value, "name", T("PC name"))
o.default = "MyPC"
o.rmempty = false
o.description = T("Display name used in bot messages.")

o = s:option(Value, "mac", T("MAC address"))
o.datatype = "macaddr"
o.placeholder = "AA:BB:CC:DD:EE:FF"
o.description = T("MAC address of the PC network card. Required for Wake-on-LAN.")

o = s:option(Value, "ip", T("IP address"))
o.datatype = "ip4addr"
o.placeholder = "192.168.1.100"
o.description = T("Static IP (or DHCP reservation) of the PC in your LAN.")

o = s:option(ListValue, "iface", T("LAN interface"))
o.default = "br-lan"
o.rmempty = false
o.description = T("Interface used to send the magic packet (etherwake -i).")

local current_iface = uci:get(CONFIG, "pc", "iface")
local seen = {}
local dir = fs.dir("/sys/class/net")

if dir then
	for dev in dir do
		if dev ~= "lo" then
			o:value(dev, dev)
			seen[dev] = true
		end
	end
end

if current_iface and current_iface ~= "" and not seen[current_iface] then
	o:value(current_iface, current_iface .. " (missing)")
end

o = s:option(Value, "ssh_user", T("SSH user"))
o.placeholder = "user"
o.rmempty = false
o.description = T("Account name used for SSH login on the PC (for example: user).")

o = s:option(Value, "ssh_key", T("SSH key path"))
o.default = "/root/.ssh/id_ed25519"
o.rmempty = false
o.description = T("Private key on the router used to log into the PC without a password.")

raw_option(s, "_scan", scan_widget)

-- 3. Control ----------------------------------------------------------------

s = m:section(SimpleSection)
s.title = T("Control")
s.description = T("Buttons talk to the same LuCI session and return JSON.")

raw_option(s, "_control", control_panel)

-- 4. Removal ----------------------------------------------------------------

s = m:section(SimpleSection)
s.title = T("Danger zone")
s.description = T("Type DELETE and press the button to remove WakeMyPc from this router completely.")

raw_option(s, "_delete", delete_widget)

-- Resolve the selected proxy into api_base, then restart the bot.
function m.on_after_commit(self)
	local proxy  = uci:get(CONFIG, "bot", "proxy") or "cloudflare"
	local google = uci:get(CONFIG, "bot", "google_url") or ""

	if proxy == "google" and google ~= "" then
		uci:set(CONFIG, "bot", "api_base", google)
		uci:commit(CONFIG)
	end

	if bot_running() then
		sh("/etc/init.d/wakemypc reload")
	end
end

return m

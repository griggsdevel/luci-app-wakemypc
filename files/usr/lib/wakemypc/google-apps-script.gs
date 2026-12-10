/**
 * WakeMyPc - Google Apps Script proxy for the Telegram Bot API.
 *
 * Deploy:
 *   1. script.google.com -> New project
 *   2. Paste this file into Code.gs and save
 *   3. Deploy -> New deployment -> Web app
 *      Execute as: Me
 *      Who has access: Anyone
 *   4. Copy the Web app URL (it ends with /exec) and paste it into
 *      LuCI -> WakeMyPc -> "Google Apps Script URL".
 *
 * Request format (GET or POST):
 *   bot_token = Telegram bot token
 *   method    = Telegram method (getMe, getUpdates, sendMessage, ...)
 *   args      = JSON object with the method arguments (preferred)
 *
 * Plain parameters (offset, timeout, chat_id, text, ...) are accepted as a
 * fallback for older clients, but "args" is what WakeMyPc sends.
 *
 * The difference from the common proxy is that getUpdates receives the
 * offset/timeout from "args" and forwards them, so Telegram really
 * acknowledges processed updates instead of returning the same backlog on
 * every poll. reply_markup must be a JSON *string*; that is also forwarded
 * unchanged.
 */
function doGet(e) {
	return handleRequest(e);
}

function doPost(e) {
	return handleRequest(e);
}

function handleRequest(e) {
	var p = (e && e.parameter) || {};
	var token = p.bot_token;

	if (!token) {
		return out({ ok: false, description: 'bot_token is required' });
	}

	var method = p.method || 'getMe';
	var payload = {};

	if (p.args) {
		try {
			payload = JSON.parse(p.args);
		} catch (err) {
			return out({ ok: false, description: 'args must be valid JSON: ' + err });
		}
	}

	// Fallback for clients that send plain query/form parameters.
	for (var key in p) {
		if (key === 'bot_token' || key === 'method' || key === 'args') {
			continue;
		}
		if (payload[key] === undefined) {
			payload[key] = p[key];
		}
	}

	var res = UrlFetchApp.fetch('https://api.telegram.org/bot' + token + '/' + method, {
		method: 'post',
		payload: payload,
		muteHttpExceptions: true,
		followRedirects: true
	});

	return out(res.getContentText());
}

function out(text) {
	return ContentService
		.createTextOutput(text)
		.setMimeType(ContentService.MimeType.JSON);
}

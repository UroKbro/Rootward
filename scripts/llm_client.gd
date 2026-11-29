extends Node
## Local-only LLM client (Ollama). Hard privacy rule: the endpoint must be http://127.0.0.1:<port>/...,
## http://localhost:<port>/... or http://[::1]:<port>/...; anything else is refused in code, so no
## request can ever leave the machine. The reply is display text only, never executed.
##
## Usage: add as a child, `var r = await client.generate(model, endpoint, body)`.
## The HTTP work uses HTTPRequest (async on the main thread), so the loading screen stays responsive.
## Flow: GET /api/tags first (3 s): if that fails we return offline at once; then POST the
## generate request (45 s timeout).

const Bible := preload("res://scripts/world/bible.gd")
const DEFAULT_ENDPOINT := "http://127.0.0.1:11434/api/generate"
const DEFAULT_MODEL := "llama3.2:3b"
const TAGS_TIMEOUT := 3.0
const GENERATE_TIMEOUT := 45.0
const MODEL_MAX := 64
const BODY_LIMIT := 262144

## Emitted once /api/tags answered: ok = a local model server is there.
signal tags_checked(ok: bool)


## True only for plain-http loopback URLs with an explicit port and a path.
static func endpoint_ok(url: String) -> bool:
	return not authority_of(url).is_empty()


## "127.0.0.1:11434" for an allowed URL, else "".
static func authority_of(url: String) -> String:
	if url.length() > 256 or not url.begins_with("http://"):
		return ""
	var rest := url.substr(7)
	var end := rest.length()
	for sep in ["/", "?", "#"]:
		var p := rest.find(sep)
		if p >= 0:
			end = mini(end, p)
	var authority := rest.substr(0, end)
	var tail := rest.substr(end)
	if not (tail.begins_with("/")):
		return ""
	for bad in ["@", "\\", " ", "\t", "\n", "\r", "%"]:
		if authority.contains(bad):
			return ""
	for i in url.length():
		var uc := url.unicode_at(i)
		if uc <= 32 or uc == 127:
			return ""
	var host := ""
	var port := ""
	if authority.begins_with("["):
		var close := authority.find("]")
		if close < 0:
			return ""
		host = authority.substr(0, close + 1)
		var after := authority.substr(close + 1)
		if not after.begins_with(":"):
			return ""
		port = after.substr(1)
	else:
		var c := authority.find(":")
		if c < 0 or authority.find(":", c + 1) >= 0:
			return ""
		host = authority.substr(0, c)
		port = authority.substr(c + 1)
	host = host.to_lower()
	if not (host in ["127.0.0.1", "localhost", "[::1]"]):
		return ""
	if not port.is_valid_int() or port.length() > 5 or port.begins_with("+") or port.begins_with("-"):
		return ""
	var pn := int(port)
	if pn < 1 or pn > 65535:
		return ""
	return host + authority.substr(host.length())


## Same authority, path /api/tags. "" when the endpoint is refused.
static func tags_url(endpoint: String) -> String:
	var a := authority_of(endpoint)
	return "" if a.is_empty() else "http://%s/api/tags" % a


## The URL actually requested: "localhost" becomes 127.0.0.1 so the OS resolver is never consulted.
static func connect_url(url: String) -> String:
	var a := authority_of(url)
	if a.is_empty():
		return ""
	if a.begins_with("localhost:"):
		return "http://127.0.0.1" + url.substr(7 + "localhost".length())
	return url


static func sanitize_model(m: String) -> String:
	var out := ""
	for ch in m.strip_edges():
		var c := ch.unicode_at(0)
		if c > 32 and c < 127:
			out += ch
	return out.substr(0, MODEL_MAX)


## {model, endpoint} from the settings file's [llm] section (Graphics' settings.cfg). A bad endpoint
## in the file is replaced by the default, so a hand-edited file can never point off-machine.
static func load_config(path: String) -> Dictionary:
	var cfg := ConfigFile.new()
	cfg.load(path)
	var model := sanitize_model(str(cfg.get_value("llm", "model", DEFAULT_MODEL)))
	var endpoint := str(cfg.get_value("llm", "endpoint", DEFAULT_ENDPOINT))
	return {
		"model": model if model != "" else DEFAULT_MODEL,
		"endpoint": endpoint if endpoint_ok(endpoint) else DEFAULT_ENDPOINT,
	}


## Writes the [llm] defaults when missing, so players can find and edit them. Keeps other sections.
static func ensure_config(path: String) -> void:
	var cfg := ConfigFile.new()
	cfg.load(path)
	if cfg.has_section_key("llm", "model") and cfg.has_section_key("llm", "endpoint"):
		return
	if not cfg.has_section_key("llm", "model"):
		cfg.set_value("llm", "model", DEFAULT_MODEL)
	if not cfg.has_section_key("llm", "endpoint"):
		cfg.set_value("llm", "endpoint", DEFAULT_ENDPOINT)
	cfg.save(path)


## Returns {"ok": bool, "bible": Variant (parsed dict or null), "reason": String}.
func generate(endpoint: String, body: Dictionary) -> Dictionary:
	var tags := tags_url(endpoint)
	if tags.is_empty():
		tags_checked.emit(false)
		return {"ok": false, "bible": null, "reason": "endpoint refused"}
	var t := await _fetch(tags, HTTPClient.METHOD_GET, "", TAGS_TIMEOUT)
	var up: bool = t["code"] == 200
	tags_checked.emit(up)
	if not up:
		return {"ok": false, "bible": null, "reason": "no local model server"}
	var g := await _fetch(endpoint, HTTPClient.METHOD_POST, JSON.stringify(body), GENERATE_TIMEOUT)
	if g["code"] != 200:
		return {"ok": false, "bible": null, "reason": "generate failed (%s)" % g["code"]}
	var parsed: Variant = _parse(g["body"])
	return {"ok": parsed != null, "bible": parsed, "reason": "" if parsed != null else "invalid JSON"}


func _parse(text: String) -> Variant:
	return Bible.parse_response(text)


## One request. Returns {"code": int (0 on transport failure), "body": String}.
func _fetch(url: String, method: int, payload: String, timeout: float) -> Dictionary:
	if not endpoint_ok(url):
		return {"code": 0, "body": ""}
	var req := HTTPRequest.new()
	req.timeout = timeout
	req.max_redirects = 0 # a redirect must never carry us off the machine
	req.body_size_limit = BODY_LIMIT # an oversized reply counts as a transport failure (offline fallback)
	req.accept_gzip = false
	add_child(req)
	var headers := PackedStringArray(["Content-Type: application/json"])
	var err := req.request(connect_url(url), headers, method, payload)
	if err != OK:
		req.queue_free()
		return {"code": 0, "body": ""}
	var res: Array = await req.request_completed
	req.queue_free()
	if res[0] != HTTPRequest.RESULT_SUCCESS:
		return {"code": 0, "body": ""}
	return {"code": int(res[1]), "body": (res[3] as PackedByteArray).get_string_from_utf8()}

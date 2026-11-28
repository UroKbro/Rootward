extends RefCounted
## Tiny assertion helper. Failures are collected in `failures`.

static var failures: Array = []
static var checks := 0

static func reset() -> void:
	failures = []
	checks = 0

static func eq(a, b, msg := "") -> void:
	checks += 1
	if typeof(a) != typeof(b) or a != b:
		failures.append("%s: expected %s, got %s" % [msg, str(b), str(a)])

static func ok(cond: bool, msg := "") -> void:
	checks += 1
	if not cond:
		failures.append("%s: condition false" % msg)

static func near(a: float, b: float, eps := 0.0001, msg := "") -> void:
	checks += 1
	if absf(a - b) > eps:
		failures.append("%s: expected %s ~ %s (eps %s)" % [msg, str(a), str(b), str(eps)])

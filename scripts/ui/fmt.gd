extends RefCounted
## Text formatting for the screen. No game math.


static func num(n: float) -> String:
	var v := int(floor(n))
	if v >= 10_000_000:
		return "%.1fM" % (v / 1_000_000.0)
	if v >= 100_000:
		return "%dK" % (v / 1000)
	var s := str(v)
	if v >= 1000:
		s = s.substr(0, s.length() - 3) + "," + s.substr(s.length() - 3)
	return s


static func duration(seconds: float) -> String:
	var s := int(ceil(seconds))
	if s < 60:
		return "%ds" % s
	if s < 3600:
		return "%dm %02ds" % [s / 60, s % 60]
	return "%dh %02dm" % [s / 3600, (s % 3600) / 60]

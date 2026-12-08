// Package proxy is a local HTTP proxy (CONNECT + plain HTTP) that fragments the TLS ClientHello
// around the SNI host name so SNI-based censorship cannot read it.
package proxy

// handshakeRecordLength returns the full length (5-byte header + body) of the TLS handshake record at the start of d.
func handshakeRecordLength(d []byte) (int, bool) {
	if len(d) < 5 || d[0] != 0x16 || d[1] != 0x03 {
		return 0, false
	}
	return 5 + (int(d[3])<<8 | int(d[4])), true
}

func u16(d []byte, i int) int { return int(d[i])<<8 | int(d[i+1]) }

// sniRange returns [start,end) of the SNI host name inside a buffer holding a complete ClientHello record.
func sniRange(d []byte) (int, int, bool) {
	total, ok := handshakeRecordLength(d)
	if !ok || len(d) < total {
		return 0, 0, false
	}
	i := 5
	has := func(n int) bool { return i+n <= total }
	if !has(4) || d[i] != 0x01 { // ClientHello
		return 0, 0, false
	}
	i += 4
	if !has(34) { // version + random
		return 0, 0, false
	}
	i += 34
	if !has(1) { // session id
		return 0, 0, false
	}
	i += 1 + int(d[i])
	if !has(2) { // cipher suites
		return 0, 0, false
	}
	i += 2 + u16(d, i)
	if !has(1) { // compression
		return 0, 0, false
	}
	i += 1 + int(d[i])
	if !has(2) { // extensions
		return 0, 0, false
	}
	extEnd := i + 2 + u16(d, i)
	if extEnd > total {
		extEnd = total
	}
	i += 2
	for i+4 <= extEnd {
		typ, ln, body := u16(d, i), u16(d, i+2), i+4
		if body+ln > extEnd {
			return 0, 0, false
		}
		if typ == 0x0000 { // server_name
			if ln < 5 || d[body+2] != 0x00 {
				return 0, 0, false
			}
			nameLen, start := u16(d, body+3), body+5
			if nameLen == 0 || start+nameLen > body+ln {
				return 0, 0, false
			}
			return start, start + nameLen, true
		}
		i = body + ln
	}
	return 0, 0, false
}

// Fragment splits a buffer starting with a ClientHello into two TLS records cut inside the SNI host name.
// Each chunk should be written as a separate TCP send. Returns [d] when there is nothing to split.
func Fragment(d []byte) [][]byte {
	total, ok := handshakeRecordLength(d)
	if !ok {
		return [][]byte{d}
	}
	start, end, ok := sniRange(d)
	if !ok {
		return [][]byte{d}
	}
	half := (end - start) / 2
	if half < 1 {
		half = 1
	}
	cut := 5 + (start - 5) + half // absolute offset of the cut
	record := func(part []byte) []byte {
		r := make([]byte, 0, 5+len(part))
		r = append(r, 0x16, d[1], d[2], byte(len(part)>>8), byte(len(part)))
		return append(r, part...)
	}
	first := record(d[5:cut])
	second := append(record(d[cut:total]), d[total:]...)
	return [][]byte{first, second}
}

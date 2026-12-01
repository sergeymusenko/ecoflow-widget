"""Pure-Python crypto primitives needed by the EcoFlow BLE protocol.

* AES-128-CBC (PKCS#7) — session encryption
* ECDH on secp160r1 — initial key exchange
* CRC8 / CRC16 — frame checksums

Throughput needs are tiny (a few hundred bytes per second), so no native library
is required.
"""

import secrets

# --------------------------------------------------------------------------- CRC


def _crc8_table():
    table = []
    for i in range(256):
        c = i
        for _ in range(8):
            c = ((c << 1) ^ 0x07) & 0xFF if c & 0x80 else (c << 1) & 0xFF
        table.append(c)
    return table


def _crc16_table():
    table = []
    for i in range(256):
        c = i
        for _ in range(8):
            c = (c >> 1) ^ 0xA001 if c & 1 else c >> 1
        table.append(c)
    return table


_CRC8 = _crc8_table()
_CRC16 = _crc16_table()


def crc8(data: bytes) -> int:
    """CRC-8/CCITT: poly 0x07, init 0."""
    c = 0
    for b in data:
        c = _CRC8[c ^ b]
    return c


def crc16(data: bytes) -> int:
    """CRC-16/ARC: poly 0x8005 reflected, init 0."""
    c = 0
    for b in data:
        c = _CRC16[(c ^ b) & 0xFF] ^ (c >> 8)
    return c


# --------------------------------------------------------------------------- AES


def _xtime(a):
    a <<= 1
    return (a ^ 0x1B) & 0xFF if a & 0x100 else a


def _gmul(a, b):
    r = 0
    while b:
        if b & 1:
            r ^= a
        a = _xtime(a)
        b >>= 1
    return r


def _build_sbox():
    sbox = [0] * 256
    p = q = 1
    while True:
        # p := p * 3, q := q / 3 in GF(2^8)
        p = p ^ _xtime(p)
        q ^= q << 1
        q ^= q << 2
        q ^= q << 4
        q &= 0xFF
        if q & 0x80:
            q ^= 0x09
        x = q
        for shift in (1, 2, 3, 4):
            x ^= ((q << shift) | (q >> (8 - shift))) & 0xFF
        sbox[p] = x ^ 0x63
        if p == 1:
            break
    sbox[0] = 0x63
    return sbox


_SBOX = _build_sbox()
_INV_SBOX = [0] * 256
for _i, _v in enumerate(_SBOX):
    _INV_SBOX[_v] = _i
_M = {k: [_gmul(i, k) for i in range(256)] for k in (2, 3, 9, 11, 13, 14)}

# state index = row + 4 * column
_SHIFT = [(r + 4 * ((c + r) % 4)) for c in range(4) for r in range(4)]
_INV_SHIFT = [(r + 4 * ((c - r) % 4)) for c in range(4) for r in range(4)]


def _expand_key(key: bytes):
    if len(key) != 16:
        raise ValueError("AES-128 key must be 16 bytes")
    w = [list(key[i:i + 4]) for i in range(0, 16, 4)]
    rcon = 1
    for i in range(4, 44):
        t = list(w[i - 1])
        if i % 4 == 0:
            t = t[1:] + t[:1]
            t = [_SBOX[b] for b in t]
            t[0] ^= rcon
            rcon = _xtime(rcon)
        w.append([a ^ b for a, b in zip(w[i - 4], t)])
    return [sum(w[4 * r:4 * r + 4], []) for r in range(11)]


def _encrypt_block(rk, block):
    m2, m3 = _M[2], _M[3]
    s = [a ^ b for a, b in zip(block, rk[0])]
    for rnd in range(1, 11):
        s = [_SBOX[s[i]] for i in _SHIFT]
        if rnd != 10:
            t = []
            for c in range(0, 16, 4):
                a0, a1, a2, a3 = s[c:c + 4]
                t += [
                    m2[a0] ^ m3[a1] ^ a2 ^ a3,
                    a0 ^ m2[a1] ^ m3[a2] ^ a3,
                    a0 ^ a1 ^ m2[a2] ^ m3[a3],
                    m3[a0] ^ a1 ^ a2 ^ m2[a3],
                ]
            s = t
        s = [a ^ b for a, b in zip(s, rk[rnd])]
    return bytes(s)


def _decrypt_block(rk, block):
    m9, m11, m13, m14 = _M[9], _M[11], _M[13], _M[14]
    s = [a ^ b for a, b in zip(block, rk[10])]
    for rnd in range(9, -1, -1):
        s = [_INV_SBOX[s[i]] for i in _INV_SHIFT]
        s = [a ^ b for a, b in zip(s, rk[rnd])]
        if rnd != 0:
            t = []
            for c in range(0, 16, 4):
                a0, a1, a2, a3 = s[c:c + 4]
                t += [
                    m14[a0] ^ m11[a1] ^ m13[a2] ^ m9[a3],
                    m9[a0] ^ m14[a1] ^ m11[a2] ^ m13[a3],
                    m13[a0] ^ m9[a1] ^ m14[a2] ^ m11[a3],
                    m11[a0] ^ m13[a1] ^ m9[a2] ^ m14[a3],
                ]
            s = t
    return bytes(s)


def aes_cbc_encrypt(key: bytes, iv: bytes, data: bytes) -> bytes:
    """AES-128-CBC with PKCS#7 padding."""
    rk = _expand_key(key)
    pad = 16 - len(data) % 16
    data += bytes([pad]) * pad
    out, prev = [], iv
    for i in range(0, len(data), 16):
        prev = _encrypt_block(rk, bytes(a ^ b for a, b in zip(data[i:i + 16], prev)))
        out.append(prev)
    return b"".join(out)


def aes_cbc_decrypt(key: bytes, iv: bytes, data: bytes) -> bytes:
    """AES-128-CBC; strips PKCS#7 padding when it is valid, like the firmware.

    Trailing bytes that do not fill a block are ignored.
    """
    rk = _expand_key(key)
    data = data[:len(data) - len(data) % 16]
    out, prev = [], iv
    for i in range(0, len(data), 16):
        block = data[i:i + 16]
        out.append(bytes(a ^ b for a, b in zip(_decrypt_block(rk, block), prev)))
        prev = block
    plain = b"".join(out)
    if plain:
        pad = plain[-1]
        if 1 <= pad <= 16 and plain.endswith(bytes([pad]) * pad):
            return plain[:-pad]
    return plain


# ------------------------------------------------------------- ECDH secp160r1

_P = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF7FFFFFFF
_A = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF7FFFFFFC
_B = 0x1C97BEFC54BD7A8B65ACF89F81D4D4ADC565FA45
_G = (0x4A96B5688EF573284664698968C38BB913CBFC82,
      0x23A628553168947D59DCC912042351377AC5FB32)
_N = 0x0100000000000000000001F4C8F927AED3CA752257
_COORD_LEN = 20


def _on_curve(pt) -> bool:
    x, y = pt
    return (y * y - (x * x * x + _A * x + _B)) % _P == 0


def _add(p1, p2):
    if p1 is None:
        return p2
    if p2 is None:
        return p1
    x1, y1 = p1
    x2, y2 = p2
    if x1 == x2:
        if (y1 + y2) % _P == 0:
            return None
        lam = (3 * x1 * x1 + _A) * pow(2 * y1, _P - 2, _P) % _P
    else:
        lam = (y2 - y1) * pow(x2 - x1, _P - 2, _P) % _P
    x3 = (lam * lam - x1 - x2) % _P
    return x3, (lam * (x1 - x3) - y1) % _P


def _mul(k, pt):
    result = None
    while k:
        if k & 1:
            result = _add(result, pt)
        pt = _add(pt, pt)
        k >>= 1
    return result


class EcdhKey:
    """Ephemeral secp160r1 key pair."""

    def __init__(self, private: int = 0) -> None:
        self.private = private or (secrets.randbelow(_N - 1) + 1)
        self.public = _mul(self.private, _G)

    def public_bytes(self) -> bytes:
        """Raw X||Y, 20 bytes each (the encoding the device expects)."""
        x, y = self.public
        return x.to_bytes(_COORD_LEN, "big") + y.to_bytes(_COORD_LEN, "big")

    def shared_secret(self, peer: bytes) -> bytes:
        """X coordinate of private * peer_public, 20 bytes big-endian."""
        if len(peer) != 2 * _COORD_LEN:
            raise ValueError(f"peer public key must be 40 bytes, got {len(peer)}")
        pt = (int.from_bytes(peer[:_COORD_LEN], "big"),
              int.from_bytes(peer[_COORD_LEN:], "big"))
        if not _on_curve(pt):
            raise ValueError("peer public key is not on secp160r1")
        shared = _mul(self.private, pt)
        if shared is None:
            raise ValueError("degenerate shared point")
        return shared[0].to_bytes(_COORD_LEN, "big")

"""EcoFlow BLE wire protocol (encrypt type 7, packet v2), transport independent.

The protocol knowledge here is ported from rabits/ha-ef-ble `eflib`
(Apache License 2.0, see NOTICE): frame layout, packet layout, the session key
derivation and the authentication sequence.

Layers, outermost first:

    EncFrame   5A 5A | type<<4 | 01 | len16 | payload | crc16
    payload    AES-128-CBC(session) of a Packet  (or plain bytes for commands)
    Packet     AA | ver | len16 | crc8 | 0D | seq32 | 00 00 | src | dst |
               [dsrc ddst] | cmd_set | cmd_id | payload | crc16
"""

import hashlib
import struct
from dataclasses import dataclass
from typing import Iterator, List, Optional, Tuple

from . import keydata
from .crypto import EcdhKey, aes_cbc_decrypt, aes_cbc_encrypt, crc8, crc16

FRAME_PREFIX = b"\x5a\x5a"
FRAME_COMMAND = 0x00
FRAME_PROTOCOL = 0x01

PACKET_PREFIX = 0xAA
APP_ADDR = 0x21
AUTH_ADDR = 0x35

AUTH_ERRORS = {
    0x01: "need refresh token",
    0x02: "device internal error",
    0x03: "device already bound to another account",
    0x04: "device must be bound in the EcoFlow app first",
    0x05: "app send data error",
    0x06: "wrong user_id",
    0x07: "maximum number of devices reached",
}


class ProtocolError(Exception):
    pass


class AuthError(ProtocolError):
    pass


# --------------------------------------------------------------------- frames


def encode_frame(payload: bytes, frame_type: int) -> bytes:
    data = FRAME_PREFIX + bytes([frame_type << 4, 0x01]) + struct.pack("<H", len(payload) + 2)
    data += payload
    return data + struct.pack("<H", crc16(data))


class FrameReader:
    """Reassembles EncFrames from BLE notifications (frames may be split/merged)."""

    def __init__(self) -> None:
        self._buf = b""

    def feed(self, chunk: bytes) -> Iterator[Tuple[int, bytes]]:
        data = self._buf + chunk
        while True:
            start = data.find(FRAME_PREFIX)
            if start < 0:
                data = b""
                break
            data = data[start:]
            if len(data) < 8:
                break
            length = struct.unpack_from("<H", data, 4)[0]
            if length > 10000:
                data = data[2:]
                continue
            end = 6 + length
            if end > len(data):
                nxt = data.find(FRAME_PREFIX, 2)
                if nxt >= 0:
                    data = data[nxt:]
                    continue
                break
            body, crc = data[6:end - 2], struct.unpack_from("<H", data, end - 2)[0]
            if crc16(data[:6] + body) != crc:
                data = data[2:]
                continue
            frame_type = data[2] >> 4
            data = data[end:]
            yield frame_type, body
        self._buf = data


# -------------------------------------------------------------------- packets


@dataclass
class Packet:
    src: int
    dst: int
    cmd_set: int
    cmd_id: int
    payload: bytes = b""
    version: int = 2

    def to_bytes(self) -> bytes:
        head = bytes([PACKET_PREFIX, self.version]) + struct.pack("<H", len(self.payload))
        data = head + bytes([crc8(head), 0x0D]) + b"\x00" * 4 + b"\x00\x00"
        data += bytes([self.src, self.dst])
        if self.version >= 3:
            data += b"\x01\x01"
        data += bytes([self.cmd_set, self.cmd_id]) + self.payload
        return data + struct.pack("<H", crc16(data))

    @classmethod
    def from_bytes(cls, data: bytes) -> "Packet":
        if len(data) < 18 or data[0] != PACKET_PREFIX:
            raise ProtocolError("bad packet prefix/size")
        version = data[1] & 0x0F
        if version not in (2, 3):
            raise ProtocolError(f"unsupported packet version {data[1]:#x}")
        if crc8(data[:4]) != data[4]:
            raise ProtocolError("bad header crc8")
        length = struct.unpack_from("<H", data, 2)[0]
        start = 16 if version == 2 else 18
        sentinel = bool(data[1] & 0x10)
        if not sentinel and not data.endswith(b"\xbb\xbb"):
            if crc16(data[:-2]) != struct.unpack_from("<H", data, len(data) - 2)[0]:
                raise ProtocolError("bad packet crc16")
        payload = data[start:start + length]
        if sentinel and payload.endswith(b"\xbb\xbb"):
            payload = payload[:-2]
        return cls(data[12], data[13], data[start - 2], data[start - 1], payload, data[1])


# -------------------------------------------------------------------- session


class Session:
    """Handshake state and encryption for one BLE connection.

    The transport calls `hello()` / `key_request()` / `auth_*()` to get bytes to
    write, and feeds every notification to the matching `on_*` / `packets()`.
    """

    def __init__(self, serial: str, user_id: str) -> None:
        self.serial = serial
        self.user_id = user_id
        self._ecdh = EcdhKey()
        self._key: Optional[bytes] = None
        self._iv: Optional[bytes] = None
        self._reader = FrameReader()

    # step 1: ECDH public key exchange
    def hello(self) -> bytes:
        return encode_frame(b"\x01\x00" + self._ecdh.public_bytes(), FRAME_COMMAND)

    def on_hello_reply(self, chunk: bytes) -> bool:
        for _, body in self._reader.feed(chunk):
            if body[:1] == b"\x01" and len(body) >= 43:
                size = {1: 52, 2: 56, 3: 64, 4: 64}.get(body[2], 40)
                if size != 40:
                    raise ProtocolError(f"unsupported ECDH curve type {body[2]}")
                shared = self._ecdh.shared_secret(body[3:43])
                self._key = shared[:16]
                self._iv = hashlib.md5(shared).digest()
                return True
        return False

    # step 2: session key (seed + random from the device, mixed with a static table)
    def key_request(self) -> bytes:
        return encode_frame(b"\x02", FRAME_COMMAND)

    def on_key_reply(self, chunk: bytes) -> bool:
        for _, body in self._reader.feed(chunk):
            if body[:1] == b"\x02" and len(body) >= 33:
                plain = aes_cbc_decrypt(self._key, self._iv, body[1:])
                srand, seed = plain[:16], plain[16:18]
                pos = seed[0] * 0x10 + ((seed[1] - 1) & 0xFF) * 0x100
                self._key = hashlib.md5(keydata.DATA[pos:pos + 16] + srand).digest()
                self._reader = FrameReader()
                return True
        return False

    # step 3/4: auth status probe, then md5(user_id + serial)
    def auth_status(self) -> bytes:
        return self.encode(Packet(APP_ADDR, AUTH_ADDR, 0x35, 0x89))

    def auth_login(self) -> bytes:
        token = hashlib.md5((self.user_id + self.serial).encode("ascii")).hexdigest().upper()
        return self.encode(Packet(APP_ADDR, AUTH_ADDR, 0x35, 0x86, token.encode("ascii")))

    @staticmethod
    def check_auth_reply(packet: Packet) -> Optional[bool]:
        """True = accepted, None = not an auth reply; raises AuthError on rejection."""
        if not (packet.src == AUTH_ADDR and packet.cmd_set == 0x35 and packet.cmd_id == 0x86):
            return None
        if packet.payload == b"\x00":
            return True
        code = packet.payload[0] if packet.payload else -1
        raise AuthError(AUTH_ERRORS.get(code, f"unknown auth error {packet.payload.hex()}"))

    # encrypted traffic
    def encode(self, packet: Packet) -> bytes:
        return encode_frame(aes_cbc_encrypt(self._key, self._iv, packet.to_bytes()), FRAME_PROTOCOL)

    def packets(self, chunk: bytes) -> List[Packet]:
        out = []
        for frame_type, body in self._reader.feed(chunk):
            if frame_type == FRAME_COMMAND:
                continue
            try:
                out.append(Packet.from_bytes(aes_cbc_decrypt(self._key, self._iv, body)))
            except ProtocolError:
                continue
        return out

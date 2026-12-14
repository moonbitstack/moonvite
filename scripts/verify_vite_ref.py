import gzip
import json
import struct
import zlib

payload = b"export const app = 'moonvite';\n"
crc = zlib.crc32(payload) & 0xFFFFFFFF
crc_hex = f"{crc:08x}"

gz = gzip.compress(payload, mtime=0)
# RFC 6455 unmasked text frame for '{"type":"full-reload","version":1}'
msg = b'{"type":"full-reload","version":1}'
header = bytes([0x81, len(msg)])
ws_frame = header + msg

print(json.dumps({
    "crc32": crc,
    "crc32_hex": crc_hex,
    "gz_len": len(gz),
    "gz_hex": gz.hex(),
    "ws_frame_hex": ws_frame.hex(),
}, indent=2))

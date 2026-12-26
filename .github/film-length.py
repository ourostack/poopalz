"""film-length.py <film> <seconds>: where the film's last seconds begin."""
import struct, sys
data = open(sys.argv[1], "rb").read()
at = data.rindex(b"mvhd") + 4
scale, length = struct.unpack(">II", data[at + 12:at + 20]) if data[at] == 0 else struct.unpack(">IQ", data[at + 20:at + 32])
print(max(0, int(length / scale - float(sys.argv[2]))))

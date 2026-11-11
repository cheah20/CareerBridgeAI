import argparse
import ctypes
import ctypes.util
import os
from pathlib import Path
from urllib.parse import urlsplit


class _Code(ctypes.Structure):
    _fields_ = [("version", ctypes.c_int), ("width", ctypes.c_int),
                ("data", ctypes.POINTER(ctypes.c_ubyte))]


def write_poster(app_url: str, output: Path) -> None:
    url = urlsplit(app_url)
    if url.scheme not in {"http", "https"} or not url.netloc or url.username or url.password or url.query or url.fragment:
        raise ValueError("APP_URL must be an HTTP app address without credentials, query or fragment.")
    target = app_url.rstrip("/") + "/#/seeker/scan"
    library = ctypes.util.find_library("qrencode")
    if not library:
        raise RuntimeError("Install libqrencode to create the poster offline.")
    qr = ctypes.CDLL(library)
    qr.QRcode_encodeString8bit.argtypes = [ctypes.c_char_p, ctypes.c_int, ctypes.c_int]
    qr.QRcode_encodeString8bit.restype = ctypes.POINTER(_Code)
    qr.QRcode_free.argtypes = [ctypes.POINTER(_Code)]
    code = qr.QRcode_encodeString8bit(target.encode("utf-8"), 0, 1)
    if not code:
        raise ValueError("APP_URL is too long for a QR code.")
    try:
        width = code.contents.width
        blocks = [f'<rect x="{x + 4}" y="{y + 4}" width="1" height="1"/>'
                  for y in range(width) for x in range(width)
                  if code.contents.data[y * width + x] & 1]
        output.write_text(
            f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width + 8} {width + 8}" '
            'width="600" height="600" shape-rendering="crispEdges">'
            '<title>Scan to upload your resume</title><rect width="100%" height="100%" fill="white"/>'
            '<g fill="black">' + "".join(blocks) + "</g></svg>", encoding="utf-8")
    finally:
        qr.QRcode_free(code)


def main() -> None:
    parser = argparse.ArgumentParser(description="Create an offline scan and snap poster QR image.")
    parser.add_argument("output", type=Path, nargs="?", default=Path("scan-poster.svg"))
    args = parser.parse_args()
    write_poster(os.environ["APP_URL"], args.output)


if __name__ == "__main__":
    main()

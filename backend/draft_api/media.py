from pathlib import Path


MAX_FILE_BYTES = 15 * 1024 * 1024
MAX_TEXT_CHARS = 5000


class UnsupportedMedia(ValueError):
    pass


def detect_media(filename: str | None, data: bytes) -> str:
    """Require an allowed extension and a matching content signature."""
    suffix = Path(filename or "").suffix.lower()
    image = {
        ".jpg": ("image/jpeg", data.startswith(b"\xff\xd8\xff")),
        ".jpeg": ("image/jpeg", data.startswith(b"\xff\xd8\xff")),
        ".png": ("image/png", data.startswith(b"\x89PNG\r\n\x1a\n")),
        ".webp": ("image/webp", data.startswith(b"RIFF") and data[8:12] == b"WEBP"),
    }
    if suffix in image:
        mime, valid = image[suffix]
        if valid:
            return mime
        raise UnsupportedMedia

    ogg = data.startswith(b"OggS")
    opus = ogg and b"OpusHead" in data[:256]
    mp3 = data.startswith(b"ID3") or (len(data) > 2 and data[0] == 0xFF and data[1] & 0xE0 == 0xE0)
    m4a = len(data) >= 12 and data[4:8] == b"ftyp" and data[8:12] in (b"M4A ", b"M4B ", b"isom", b"mp42")
    audio = {
        ".ogg": ("audio/ogg", ogg),
        ".opus": ("audio/opus", opus),
        ".m4a": ("audio/m4a", m4a),
        ".mp3": ("audio/mp3", mp3),
        ".wav": ("audio/wav", data.startswith(b"RIFF") and data[8:12] == b"WAVE"),
        ".aac": ("audio/aac", len(data) > 2 and data[0] == 0xFF and data[1] & 0xF6 == 0xF0),
    }
    if suffix in audio and audio[suffix][1]:
        return audio[suffix][0]
    raise UnsupportedMedia

import xml.etree.ElementTree as ET

import pytest

from app.cli.qr_poster import write_poster


def test_poster_writes_real_qr_modules_and_rejects_unsafe_addresses(tmp_path):
    output = tmp_path / "poster.svg"
    write_poster("https://example.test", output)
    root = ET.parse(output).getroot()
    assert root.attrib["viewBox"].startswith("0 0 ")
    assert len(root.findall(".//{http://www.w3.org/2000/svg}rect")) > 100
    first = output.read_text()
    write_poster("https://other.example.test", output)
    assert output.read_text() != first
    for address in ["", "javascript:alert(1)", "https://example.test?private=data", "https://user@example.test"]:
        with pytest.raises(ValueError):
            write_poster(address, output)

import http.client, io, sys, unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import kern  # noqa: E402


def kopf(*zeilen):
    return http.client.parse_headers(io.BytesIO(("\r\n".join(zeilen) + "\r\n\r\n").encode()))


class Kopfzeilen(unittest.TestCase):
    def test_verdorbene_werden_abgelehnt(self):
        self.assertTrue(kern.kopf_unklar(kopf("Host: a", "Content-Length: 2", "Content-Length: 40")))
        self.assertTrue(kern.kopf_unklar(kopf("Host: a", "Bad Name : 1", "X-Forwarded-For: b")))
        self.assertTrue(kern.kopf_unklar(kopf("Host: a", "X-A: 1", " X-Forwarded-For: b")))

    def test_normale_bleiben(self):
        self.assertFalse(kern.kopf_unklar(kopf("Host: a", "Content-Length: 2", "Content-Type: application/json")))
        self.assertFalse(kern.kopf_unklar(kopf("Host: a", "Content-Type: multipart/form-data; boundary=x", "Content-Length: 90")))


if __name__ == "__main__":
    unittest.main()

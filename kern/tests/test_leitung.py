"""Eine abgelehnte Anfrage darf nie dazu führen, dass ihr Körper als zweite Anfrage ausgeführt wird."""
import http.server, json, socket, sys, threading, unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import kern  # noqa: E402

GESCHMUGGELT = (b"POST /kern/schalten HTTP/1.1\r\nHost: 127.0.0.1\r\nX-Nova: 1\r\nContent-Type: application/json\r\n"
                b"Content-Length: 34\r\n\r\n" + b'{"id":"light.test","aktion":"aus"}')


class Leitung(unittest.TestCase):
    def setUp(self):
        self.geschaltet = []
        self.alt_schalte, self.alt_test = kern.ZUHAUSE.schalte, kern.OHNE_PRUEFUNG
        kern.ZUHAUSE.schalte = lambda *a, **k: self.geschaltet.append(a) or {"ok": True}
        kern.OHNE_PRUEFUNG = True                       # Zugangsprüfung ist hier nicht das Thema
        self.server = kern.Server(("127.0.0.1", 0), kern.Behandler)
        threading.Thread(target=self.server.serve_forever, daemon=True).start()

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()
        kern.ZUHAUSE.schalte, kern.OHNE_PRUEFUNG = self.alt_schalte, self.alt_test

    def sprich(self, roh: bytes) -> bytes:
        s = socket.create_connection(self.server.server_address, timeout=5)
        s.sendall(roh)
        antwort = b""
        try:
            while True:
                teil = s.recv(65536)
                if not teil:
                    break
                antwort += teil
        except socket.timeout:
            self.fail("Die Verbindung blieb nach der Ablehnung offen")
        finally:
            s.close()
        return antwort

    def pruefe(self, erste: bytes, erwartet: bytes):
        antwort = self.sprich(erste + GESCHMUGGELT)
        self.assertTrue(antwort.startswith(erwartet), antwort[:60])
        self.assertEqual(antwort.count(b"HTTP/1.1 "), 1, "Es darf nur eine Antwort geben")
        self.assertIn(b"Connection: close", antwort)
        self.assertEqual(self.geschaltet, [], "Die eingeschmuggelte Anfrage wurde ausgeführt")

    def test_ohne_app_kopf(self):
        self.pruefe(b"POST /kern/schalten HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: %d\r\n\r\n" % len(GESCHMUGGELT), b"HTTP/1.1 403")

    def test_fremde_herkunft(self):
        self.pruefe(b"POST /kern/schalten HTTP/1.1\r\nHost: 127.0.0.1\r\nX-Nova: 1\r\nOrigin: https://fremd.example\r\n"
                    b"Content-Length: %d\r\n\r\n" % len(GESCHMUGGELT), b"HTTP/1.1 403")

    def test_zu_grosser_koerper(self):
        self.pruefe(b"POST /kern/schalten HTTP/1.1\r\nHost: 127.0.0.1\r\nX-Nova: 1\r\nContent-Length: 99999999\r\n\r\n", b"HTTP/1.1 400")

    def test_transfer_encoding(self):
        self.pruefe(b"POST /kern/schalten HTTP/1.1\r\nHost: 127.0.0.1\r\nX-Nova: 1\r\nTransfer-Encoding: chunked\r\n\r\n", b"HTTP/1.1 400")
        self.pruefe(b"GET /kern/wartung HTTP/1.1\r\nHost: 127.0.0.1\r\nTransfer-Encoding: chunked\r\n\r\n", b"HTTP/1.1 400")

    def test_get_mit_koerper(self):
        antwort = self.sprich(b"GET /kern/wartung HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: %d\r\n\r\n" % len(GESCHMUGGELT) + GESCHMUGGELT)
        self.assertTrue(antwort.startswith(b"HTTP/1.1 200"))
        self.assertEqual(antwort.count(b"HTTP/1.1 "), 1)
        self.assertEqual(self.geschaltet, [])

    def test_unbekannter_weg(self):
        self.pruefe(b"POST /kern/gibt-es-nicht HTTP/1.1\r\nHost: 127.0.0.1\r\nX-Nova: 1\r\nContent-Type: application/json\r\n"
                    b"Content-Length: 2\r\n\r\n{}", b"HTTP/1.1 404")

    def test_gute_anfrage_geht_weiter(self):
        antwort = self.sprich(GESCHMUGGELT.replace(b"X-Nova: 1", b"X-Nova: 1\r\nConnection: close"))
        self.assertTrue(antwort.startswith(b"HTTP/1.1 200"))
        self.assertEqual(len(self.geschaltet), 1)


if __name__ == "__main__":
    unittest.main()

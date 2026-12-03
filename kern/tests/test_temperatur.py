import sys, unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from temperatur import antwort  # noqa: E402

RAEUME = [{"name": "Schlafen", "temperatur": 18.4}, {"name": "Küche", "temperatur": None}]


class Temperatur(unittest.TestCase):
    def test_raum_mit_fuehler(self):
        self.assertEqual(antwort("Wie warm ist es im Schlafzimmer", RAEUME), "Im Raum Schlafen sind es 18,4 °C.")

    def test_wert_als_text(self):
        self.assertEqual(antwort("Wie warm ist es im Schlafzimmer", [{"name": "Schlafen", "temperatur": "20,8 °C"}]), "Im Raum Schlafen sind es 20,8 °C.")

    def test_raum_ohne_fuehler(self):
        self.assertIn("keinen Temperaturfühler", antwort("Wie kalt ist es in der Küche?", RAEUME))

    def test_drinnen(self):
        self.assertEqual(antwort("Wie warm ist es daheim?", RAEUME), "Drinnen: Schlafen 18,4 °C.")

    def test_anderes_geht_an_nova(self):
        for satz in ("Wie warm war es gestern im Schlafzimmer", "Wie warm soll es im Schlafzimmer sein", "Wie warm wird es morgen", "Wie warm ist es draußen", "Wie warm ist es in Hamburg", "Wie warm muss der Backofen sein", "Was gibt es zu essen"):
            self.assertIsNone(antwort(satz, RAEUME), satz)


if __name__ == "__main__":
    unittest.main()

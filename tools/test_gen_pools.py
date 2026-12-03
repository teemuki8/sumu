"""Run: python3 -I -m unittest discover -s tools -p 'test_*.py'  (from the repo root)"""
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_pools  # noqa: E402

ELWYNN = {"UiMapID": "37", "MapID": "0", "Region_0": "-10254.166015625", "Region_1": "-1935.4166259766",
          "Region_3": "-7939.5830078125", "Region_4": "1535.4166259766",
          "UiMin_0": "0", "UiMin_1": "0", "UiMax_0": "1", "UiMax_1": "1"}


class SqlTuples(unittest.TestCase):
    def test_reads_every_row_of_every_insert(self):
        sql = ("INSERT INTO `t` VALUES (1,'a',2.5),(2,'b',3);\n"
               "INSERT INTO `other` VALUES (9,'x');\n"
               "INSERT INTO `t` (`a`,`b`,`c`) VALUES\n(3,'c',NULL);\n")
        self.assertEqual(list(gen_pools.sql_tuples(sql, "t")),
                         [["1", "a", "2.5"], ["2", "b", "3"], ["3", "c", "NULL"]])

    def test_quotes_commas_and_escapes_inside_strings(self):
        sql = "INSERT INTO `t` VALUES (1,'Oil, Spill (big)','it\\'s'),(2,'',0);"
        self.assertEqual(list(gen_pools.sql_tuples(sql, "t")), [["1", "Oil, Spill (big)", "it's"], ["2", "", "0"]])


class Merge(unittest.TestCase):
    def test_spawns_close_together_become_one_spot_with_every_name(self):
        spots = gen_pools.merge_spawns([
            (0, 100.0, 200.0, "Floating Debris"),
            (0, 104.0, 203.0, "Sagefish School"),
            (0, 100.0, 260.0, "Sagefish School"),
        ], radius=10)
        self.assertEqual(len(spots), 2)
        near = next(s for s in spots if s["y"] < 230)
        self.assertEqual(near["names"], ["Floating Debris", "Sagefish School"])
        self.assertAlmostEqual(near["x"], 102.0)

    def test_other_continent_is_never_merged(self):
        spots = gen_pools.merge_spawns([(0, 1.0, 1.0, "A"), (1, 1.0, 1.0, "A")], radius=10)
        self.assertEqual(len(spots), 2)


class OnMaps(unittest.TestCase):
    def test_spot_goes_on_each_zone_map_whose_rectangle_holds_it(self):
        other = dict(ELWYNN, UiMapID="52", Region_0="-12000", Region_3="-9000", Region_1="-2000", Region_4="1000")
        spot = {"map": 0, "x": -9459.0, "y": 42.0, "names": ["Sagefish School"]}
        placed = gen_pools.place_on_maps([spot], [ELWYNN, other])
        self.assertEqual(sorted(placed), [37, 52])
        u, v, names = placed[37][0]
        self.assertAlmostEqual(u, 0.430, delta=0.001)
        self.assertAlmostEqual(v, 0.6565, delta=0.001)
        self.assertEqual(names, ["Sagefish School"])

    def test_spot_outside_or_on_another_continent_is_left_off(self):
        far = {"map": 0, "x": 0.0, "y": 0.0, "names": ["A"]}
        kalimdor = {"map": 1, "x": -9459.0, "y": 42.0, "names": ["A"]}
        self.assertEqual(gen_pools.place_on_maps([far, kalimdor], [ELWYNN]), {})

    def test_zone_size_in_yards(self):
        w, h = gen_pools.zone_yards(ELWYNN)
        self.assertAlmostEqual(w, 1535.4166 + 1935.4166, delta=0.01)
        self.assertAlmostEqual(h, -7939.583 + 10254.166, delta=0.01)


class Assignments(unittest.TestCase):
    def test_only_old_world_zone_maps_and_not_the_city_below_ground(self):
        cols = "UiMin_0,UiMin_1,UiMax_0,UiMax_1,Region_0,Region_1,Region_2,Region_3,Region_4,Region_5,ID,UiMapID,OrderIndex,MapID,AreaID,WMODoodadPlacementID,WMOGroupID"
        with tempfile.TemporaryDirectory() as d:
            with open(os.path.join(d, "UiMap.csv"), "w", encoding="utf-8") as f:
                f.write("Name_lang,ID,Type\nWestfall,1436,3\nUndercity,1458,3\nKalimdor,1414,2\nOutland Zone,1944,3\n")
            with open(os.path.join(d, "UiMapAssignment.csv"), "w", encoding="utf-8") as f:
                f.write(cols + "\n")
                for ui, m in (("1436", "0"), ("1458", "0"), ("1414", "1"), ("1944", "530")):
                    f.write(f"0,0,1,1,0,0,0,1,1,0,1,{ui},0,{m},0,0,0\n")
            self.assertEqual([a["UiMapID"] for a in gen_pools.zone_assignments(d)], ["1436"])


if __name__ == "__main__":
    unittest.main()

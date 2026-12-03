"""Run: python3 -I -m unittest discover -s tools -p 'test_*.py'  (from the repo root)"""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_data  # noqa: E402

ELWYNN = {"Region_0": "-10254.166015625", "Region_1": "-1935.4166259766", "Region_3": "-7939.5830078125",
          "Region_4": "1535.4166259766", "UiMin_0": "0", "UiMin_1": "0", "UiMax_0": "1", "UiMax_1": "1"}


class MergeRects(unittest.TestCase):
    def test_row_of_chunks_becomes_one_rect(self):
        self.assertEqual(gen_data.merge_rects({(3, 5), (4, 5), (5, 5)}), [(3, 5, 6, 6)])

    def test_gap_splits_a_row(self):
        self.assertEqual(gen_data.merge_rects({(1, 0), (3, 0)}), [(1, 0, 2, 1), (3, 0, 4, 1)])

    def test_equal_spans_on_consecutive_rows_merge(self):
        cells = {(x, y) for x in range(2, 5) for y in range(7, 10)}
        self.assertEqual(gen_data.merge_rects(cells), [(2, 7, 5, 10)])

    def test_rows_with_a_gap_between_stay_apart(self):
        self.assertEqual(gen_data.merge_rects({(0, 0), (0, 2)}), [(0, 0, 1, 1), (0, 2, 1, 3)])

    def test_l_shape_covers_every_cell_once(self):
        cells = {(0, 0), (1, 0), (0, 1)}
        rects = gen_data.merge_rects(cells)
        covered = [(x, y) for x0, y0, x1, y1 in rects for x in range(x0, x1) for y in range(y0, y1)]
        self.assertEqual(sorted(covered), sorted(cells))


class WorldToMap(unittest.TestCase):
    def test_goldshire_lands_where_the_map_shows_it(self):
        u, v = gen_data.world_to_map(ELWYNN, -9459.0, 42.0)
        self.assertAlmostEqual(u, 0.430, delta=0.001)
        self.assertAlmostEqual(v, 0.6565, delta=0.001)

    def test_chunk_rect_to_map_rect_orders_edges(self):
        # chunk (gx, gy) of Goldshire's tile 31/49, chunk 15/15
        gx, gy = 31 * 16 + 15, 49 * 16 + 15
        l, t, r, b = gen_data.grid_rect_to_map(ELWYNN, (gx, gy, gx + 1, gy + 1))
        self.assertLess(l, r)
        self.assertLess(t, b)
        u, v = gen_data.world_to_map(ELWYNN, -9566.6667 - 16.6667, 33.3333 - 16.6667)
        self.assertTrue(l < u < r and t < v < b)

    def test_rect_outside_the_map_is_clipped_or_dropped(self):
        self.assertIsNone(gen_data.grid_rect_to_map(ELWYNN, (0, 0, 1, 1)))


if __name__ == "__main__":
    unittest.main()

import unittest
from release_policy import check, metadata, route, version


class ReleaseTests(unittest.TestCase):
    def test_checkout(self):
        metadata()

    def test_routes(self):
        self.assertTrue(route("main", "develop", True))
        self.assertFalse(route("develop", "ci/test", True))
        for args in [("main", "develop", False), ("main", "fix/a", True),
                     ("develop", "main", True), ("other", "develop", True)]:
            with self.assertRaises(ValueError):
                route(*args)

    def test_version(self):
        for value in ("01.0.0", "1.0", "v1.0.0", "1.0.0-rc"):
            with self.assertRaises(ValueError):
                version(value)

    def test_release(self):
        previous = ((1, 2, 3), 4)
        check(previous, previous, False)
        for next_version in ("1.2.4", "1.3.0", "2.0.0"):
            check(previous, (version(next_version), 5), True)
        for number, build in [("1.2.3", 4), ("1.2.3", 5), ("1.2.4", 4), ("1.2.4", 3),
                              ("1.2.2", 6), ("1.2.5", 5), ("2.1.0", 5), ("1.3.1", 5)]:
            with self.assertRaises(ValueError):
                check(previous, (version(number), build), True)


if __name__ == "__main__":
    unittest.main()

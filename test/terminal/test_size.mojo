from std.io import RawFileDescriptor
from std.testing import TestSuite, assert_equal, assert_false, assert_true

from termctl.terminal.size import Size, terminal_size


def test_a_file_is_not_a_terminal() raises:
    var path = String("/tmp/termctl_test_size.txt")
    var handle = open(path, "w")
    assert_false(terminal_size(RawFileDescriptor(handle)).__bool__())
    handle^.close()


def test_size_equality_and_rendering() raises:
    assert_equal(Size(80, 24), Size(80, 24))
    assert_true(Size(80, 24) != Size(80, 25))
    assert_equal(String(Size(80, 24)), "80x24")


def main() raises:
    TestSuite.discover_tests[__functions_in_module()]().run()

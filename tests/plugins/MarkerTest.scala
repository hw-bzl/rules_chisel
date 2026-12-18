package plugins

import org.scalatest.funsuite.AnyFunSuite

class MarkerTest extends AnyFunSuite {
  test("the extra plugin runs on chisel_test sources and their deps") {
    assert(pluginMarker == "marker plugin ran")
    assert(MarkerLib.value == "marker plugin ran")
  }
}

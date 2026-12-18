package plugins

object MarkerMain {
  def main(args: Array[String]): Unit = {
    println("library: " + MarkerLib.value)
    println("binary: " + pluginMarker)
  }
}

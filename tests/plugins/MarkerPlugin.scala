package plugins

import scala.tools.nsc.Global
import scala.tools.nsc.plugins.{Plugin, PluginComponent}
import scala.tools.nsc.transform.Transform

/** Replaces the identifier `pluginMarker` with the string literal "marker plugin ran". */
class MarkerPlugin(val global: Global) extends Plugin {
  val name = "marker"
  val description = "replaces the identifier pluginMarker with a string literal"
  val components: List[PluginComponent] = List(Component)

  private object Component extends PluginComponent with Transform {
    val global: MarkerPlugin.this.global.type = MarkerPlugin.this.global
    import global._

    val phaseName = "marker"
    val runsAfter = List("parser")
    override val runsBefore = List("namer")

    def newTransformer(unit: CompilationUnit): Transformer = new Transformer {
      override def transform(tree: Tree): Tree = tree match {
        case Ident(TermName("pluginMarker")) => Literal(Constant("marker plugin ran"))
        case _                               => super.transform(tree)
      }
    }
  }
}

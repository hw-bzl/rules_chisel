"""Prepares a native firtool using Chisel's firtool-resolver, or pinned by sha256."""

def _maven_urls(repositories, group, artifact, version):
    relative_path = "{group_path}/{artifact}/{version}/{artifact}-{version}.jar".format(
        group_path = group.replace(".", "/"),
        artifact = artifact,
        version = version,
    )
    return [repository.rstrip("/") + "/" + relative_path for repository in repositories]

def _download_jar(ctx, group, artifact, version, output):
    ctx.download(
        canonical_id = "{}:{}:{}".format(group, artifact, version),
        output = output,
        url = _maven_urls(ctx.attr.repositories, group, artifact, version),
    )

_ARCHIVE_SUFFIXES = (".jar", ".tar", ".tar.bz2", ".tar.gz", ".tar.xz", ".tar.zst", ".tgz", ".zip")

_BUILD_FILE = """package(default_visibility = ["//visibility:public"])

exports_files(["bin/firtool"])
"""

def _llvm_firtool_platform(ctx):
    """The host's platform directory in the llvm-firtool jar."""
    os = ctx.os.name.lower()
    if os.startswith("linux") and ctx.os.arch in ("amd64", "x86_64"):
        return "linux-x64"
    if os.startswith("mac"):
        # The jar has one macOS build, x86-64; Apple silicon runs it under Rosetta.
        return "macos-x64"
    if os.startswith("windows"):
        return "windows-x64"
    fail("llvm-firtool has no firtool for {} {}; use firtool_url".format(ctx.os.name, ctx.os.arch))

def _find_firtool(ctx, root):
    """bin/firtool at root or one directory down, as release archives lay it out."""
    candidates = [root.get_child("bin").get_child("firtool")]
    candidates.extend([
        child.get_child("bin").get_child("firtool")
        for child in root.readdir()
    ])
    found = [candidate for candidate in candidates if candidate.exists]
    if len(found) != 1:
        fail("expected one bin/firtool in {}, found {}".format(
            ctx.attr.firtool_url,
            [str(f) for f in found],
        ))
    return found[0]

def _pinned_firtool(ctx):
    """firtool by its sha256, from firtool_url or the llvm-firtool jar."""
    if bool(ctx.attr.firtool_url) == bool(ctx.attr.firtool_version):
        fail("firtool_sha256 needs exactly one of firtool_url and firtool_version")
    if ctx.attr.firtool_version:
        ctx.download_and_extract(
            canonical_id = "org.chipsalliance:llvm-firtool:" + ctx.attr.firtool_version,
            output = "_firtool",
            sha256 = ctx.attr.firtool_sha256,
            # stripPrefix, not strip_prefix: Bazel 7 knows only the former.
            stripPrefix = "org.chipsalliance/llvm-firtool/" + _llvm_firtool_platform(ctx),
            type = "zip",
            url = _maven_urls(ctx.attr.repositories, "org.chipsalliance", "llvm-firtool", ctx.attr.firtool_version),
        )
        ctx.symlink(ctx.path("_firtool/bin/firtool"), "bin/firtool")
    elif ctx.attr.firtool_url.endswith(_ARCHIVE_SUFFIXES):
        ctx.download_and_extract(
            output = "_firtool",
            sha256 = ctx.attr.firtool_sha256,
            url = ctx.attr.firtool_url,
        )
        ctx.symlink(_find_firtool(ctx, ctx.path("_firtool")), "bin/firtool")
    else:
        ctx.download(
            executable = True,
            output = "bin/firtool",
            sha256 = ctx.attr.firtool_sha256,
            url = ctx.attr.firtool_url,
        )

def _firtool_repo_impl(ctx):
    if ctx.attr.firtool_sha256:
        _pinned_firtool(ctx)
        ctx.file("BUILD.bazel", _BUILD_FILE)
        return
    if ctx.attr.firtool_url or ctx.attr.firtool_version:
        fail("firtool_url and firtool_version need firtool_sha256")

    scala_short = ".".join(ctx.attr.scala_version.split(".")[:2])
    bootstrap_dir = "_resolver_bootstrap"
    chisel_jar = bootstrap_dir + "/chisel.jar"
    collection_compat_jar = bootstrap_dir + "/scala-collection-compat.jar"
    resolver_jar = bootstrap_dir + "/firtool-resolver.jar"
    scala_jar = bootstrap_dir + "/scala-library.jar"
    scala_xml_jar = bootstrap_dir + "/scala-xml.jar"

    _download_jar(
        ctx,
        "org.chipsalliance",
        "chisel_{}".format(scala_short),
        ctx.attr.chisel_version,
        chisel_jar,
    )
    _download_jar(
        ctx,
        "org.chipsalliance",
        "firtool-resolver_{}".format(scala_short),
        ctx.attr.firtool_resolver_version,
        resolver_jar,
    )
    _download_jar(
        ctx,
        "org.scala-lang",
        "scala-library",
        ctx.attr.scala_version,
        scala_jar,
    )
    _download_jar(
        ctx,
        "org.scala-lang.modules",
        "scala-collection-compat_{}".format(scala_short),
        "2.11.0",
        collection_compat_jar,
    )
    _download_jar(
        ctx,
        "org.scala-lang.modules",
        "scala-xml_{}".format(scala_short),
        "2.2.0",
        scala_xml_jar,
    )

    java = ctx.which("java")
    if java == None:
        fail("Preparing firtool requires Java 11 or newer on PATH")

    path_separator = ";" if "windows" in ctx.os.name.lower() else ":"
    classpath = path_separator.join([
        str(ctx.path(chisel_jar)),
        str(ctx.path(collection_compat_jar)),
        str(ctx.path(resolver_jar)),
        str(ctx.path(scala_jar)),
        str(ctx.path(scala_xml_jar)),
    ])
    cache_dir = ctx.path(bootstrap_dir + "/cache")
    output = ctx.path("bin/firtool")
    result = ctx.execute(
        [
            java,
            "--class-path",
            classpath,
            ctx.path(ctx.attr._resolver_source),
            output,
        ],
        environment = {
            "CHISEL_FIRTOOL_CACHE": str(cache_dir.get_child("firtool")),
            "COURSIER_CACHE": str(cache_dir.get_child("coursier")),
        },
        quiet = False,
        timeout = 600,
    )
    if result.return_code != 0:
        fail("firtool-resolver failed:\nstdout:\n{}\nstderr:\n{}".format(
            result.stdout,
            result.stderr,
        ))

    # Bootstrap dependencies are not part of the generated repository.
    ctx.delete(bootstrap_dir)
    ctx.file("BUILD.bazel", _BUILD_FILE)

firtool_repo = repository_rule(
    implementation = _firtool_repo_impl,
    attrs = {
        "chisel_version": attr.string(mandatory = True),
        "firtool_resolver_version": attr.string(mandatory = True),
        "firtool_sha256": attr.string(),
        "firtool_url": attr.string(),
        "firtool_version": attr.string(),
        "repositories": attr.string_list(mandatory = True),
        "scala_version": attr.string(mandatory = True),
        "_resolver_source": attr.label(
            allow_single_file = [".java"],
            default = Label("//verilog:ResolveFirtool.java"),
        ),
    },
)

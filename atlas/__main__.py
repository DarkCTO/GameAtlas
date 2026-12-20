"""python3 -m atlas fetch [nointro redump retool wikidata] | build | sqlite | all"""

import argparse
import sys

from . import build, platforms, sqlite_out, src_nointro, src_redump, src_retool, src_wikidata, util

SOURCES = ("nointro", "redump", "retool", "wikidata")


def main(argv=None):
    ap = argparse.ArgumentParser(prog="atlas", description=__doc__)
    sub = ap.add_subparsers(dest="cmd", required=True)
    f = sub.add_parser("fetch", help="download sources into the cache")
    f.add_argument("sources", nargs="*", choices=SOURCES, default=list(SOURCES))
    b = sub.add_parser("build", help="rebuild data/ from the cache")
    b.add_argument("--no-wikidata", action="store_true")
    s = sub.add_parser("sqlite", help="pack data/ into one SQLite file")
    s.add_argument("output")
    sub.add_parser("all", help="fetch everything, then build")
    args = ap.parse_args(argv)

    if args.cmd in ("fetch", "all"):
        wanted = SOURCES if args.cmd == "all" else args.sources
        failed = []
        for name in wanted:
            try:
                if name == "nointro":
                    src_nointro.fetch()
                elif name == "redump":
                    src_redump.fetch()
                elif name == "retool":
                    src_retool.fetch()
                elif name == "wikidata":
                    src_wikidata.fetch(platforms.load()[0])
            except Exception as exc:  # keep going: the cache still holds the last copy
                util.log(f"fetch {name} failed: {exc}")
                failed.append(name)
        if failed and args.cmd == "fetch":
            return 1
    if args.cmd in ("build", "all"):
        build.run(use_wikidata=not getattr(args, "no_wikidata", False))
    if args.cmd == "sqlite":
        sqlite_out.write(args.output)
    return 0


if __name__ == "__main__":
    sys.exit(main())

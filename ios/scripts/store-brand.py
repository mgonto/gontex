#!/usr/bin/env python3
"""Makes a checkout of this fork into Gontex, the app that goes to TestFlight and the App Store.

The repository keeps Hex's own name, mark and links, so upstream merges stay clean. A build
that ships writes Gontex's over them in its own checkout, after `personal-signing.py` has
signed it for the fork's team, and commits none of it:

    scripts/personal-signing.py <TEAM_ID> --app-id <bundle identifier> --name Gontex
    scripts/store-brand.py [--version 1.0]
    xcodegen generate

What it writes comes from `ios/store/` (`brand.json`, `mark.svg`, `AppIcon.icon`):

- the name: "Hex" becomes the brand's name wherever the app, the keyboard and the widgets
  say it (Swift sources, the String Catalogs with their translations, the permission
  prompts), except the phrases in `keepHex`, which are about Hex itself, and the
  Acknowledgements, whose notices say what Hex did;
- the mark: Hex's concentric hexagons (`HexMarkView`, `HexMarkPath`) draw `mark.svg`;
- the icon: `store/AppIcon.icon` in place of `app/AppIcon.icon`;
- the links: the privacy policy, Support and the App Store review page (`HexLinks`);
- the credit: Acknowledgements opens with thanks to Hex and Hex's MIT notice (`LICENSE`);
- What's new: Hex's own release lists are not shown;
- the privacy manifest: Hex's declares what Send feedback sends, which this build leaves
  out, so the app's declares nothing collected, and the privacy gate is told its hash;
- with `--version` (or `version` in `brand.json` when `--store` is given), the version.

Every rewrite names what it expects to find and fails when upstream has moved it, so a
build is never half Gontex. `--undo` puts the tracked files back (`git checkout`).
"""

import hashlib
import json
import pathlib
import plistlib
import re
import subprocess
import sys

IOS = pathlib.Path(__file__).resolve().parent.parent
STORE = IOS / "store"
SOURCES = ("HEXMobile", "HEXShared", "HEXKeyboard", "HEXWidgets", "HEXActivity")
CATALOGS = ("HEXMobile/Localizable.xcstrings", "HEXMobile/AppShortcuts.xcstrings", "HEXWidgets/Localizable.xcstrings")
STRINGS = ("HEXMobile/zh-Hans.lproj/InfoPlist.strings",)
# Notices of what Hex did with other people's data: they stay Hex's.
NOT_RENAMED = {"HEXMobile/AcknowledgementsView.swift"}
MANIFEST = "HEXMobile/PrivacyInfo.xcprivacy"
# Not `\b`: a translation can set the name against a letter of its own script ("的Hex").
HEX = re.compile(r"(?<![A-Za-z0-9_])Hex(?![A-Za-z0-9_])")


def fail(message: str) -> None:
    sys.exit(f"store-brand: {message}")


def replace(text: str, pattern: str, replacement, name: str, least: int = 1) -> str:
    out, count = re.subn(pattern, replacement, text)
    if count < least:
        fail(f"{name}: expected {pattern!r}; has upstream moved it, or is the checkout already Gontex? Try --undo first.")
    return out


class Namer:
    """Writes the brand's name over Hex's, leaving the phrases that are about Hex."""

    def __init__(self, name: str, keep: list):
        self.name = name
        self.keep = sorted(keep, key=len, reverse=True)

    def plan(self, text: str) -> list:
        """For each "Hex" in `text`, in order: whether it becomes the brand's name."""
        kept = [(at, at + len(phrase)) for phrase in self.keep
                for at in (found.start() for found in re.finditer(re.escape(phrase), text))]
        return [not any(start <= match.start() < end for start, end in kept) for match in HEX.finditer(text)]

    def apply(self, text: str, plan: list) -> str:
        renames = iter(plan)
        return HEX.sub(lambda match: self.name if next(renames) else match.group(0), text)

    def __call__(self, text: str) -> str:
        return self.apply(text, self.plan(text))

    def translated(self, source: str, text: str, where: str) -> str:
        """`text` is `source` in another language: its "Hex"s are named as the source's are,
        since the phrases to keep are written in English."""
        plan = self.plan(source)
        count = len(HEX.findall(text))
        if not plan or count == 0:
            return self(text)
        if all(plan) or not any(plan):
            return self.apply(text, [plan[0]] * count)
        if count == len(plan):
            return self.apply(text, plan)
        print(f"store-brand: warning: {where}: {source[:60]!r} keeps one Hex and renames another, "
              "and its translation has a different number: every one renamed")
        return self.apply(text, [True] * count)


def swift_files() -> list:
    return sorted(path for folder in SOURCES for path in (IOS / folder).rglob("*.swift")
                  if str(path.relative_to(IOS)) not in NOT_RENAMED)


def rename_sources(namer: Namer) -> int:
    changed = 0
    for path in swift_files():
        text = path.read_text(encoding="utf-8")
        # A comment line is for whoever reads the code, and stays as upstream wrote it.
        out = "\n".join(line if line.lstrip().startswith("//") else namer(line) for line in text.split("\n"))
        if out != text:
            path.write_text(out, encoding="utf-8")
            changed += 1
    return changed


def rename_catalog(path: pathlib.Path, namer: Namer) -> None:
    def rename(value, source, language):
        if isinstance(value, dict):
            return {key: namer.translated(source, item, f"{path.name} ({language})")
                    if key == "value" and isinstance(item, str) else rename(item, source, language)
                    for key, item in value.items()}
        return [rename(item, source, language) for item in value] if isinstance(value, list) else value

    document = json.loads(path.read_text(encoding="utf-8"))
    strings = {}
    for key, entry in document.get("strings", {}).items():
        entry = dict(entry)
        if "localizations" in entry:
            entry["localizations"] = {language: rename(value, key, language) for language, value in entry["localizations"].items()}
        strings[namer(key)] = entry
    document["strings"] = strings
    path.write_text(json.dumps(document, ensure_ascii=False, indent=2, separators=(",", " : ")) + "\n", encoding="utf-8")


def rename_strings(path: pathlib.Path, namer: Namer) -> None:
    """A `.strings` file of one language: `"key" = "value";` lines, the key in English."""
    def line(match):
        return f'"{namer(match.group(1))}" = "{namer.translated(match.group(1), match.group(2), path.name)}";'

    text = path.read_text(encoding="utf-8")
    path.write_text(re.sub(r'(?m)^"((?:[^"\\]|\\.)*)" = "((?:[^"\\]|\\.)*)";$', line, text), encoding="utf-8")


def svg_steps(d: str) -> list:
    """An SVG path's subpaths as absolute moves, lines, cubic curves and closes."""
    tokens = re.findall(r"[MmLlHhVvCcSsZz]|-?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?", d)
    subpaths, steps = [], []
    at = 0
    x = y = start_x = start_y = 0.0
    last = None  # the previous curve's second control point, for S
    command = None

    def number() -> float:
        nonlocal at
        value = float(tokens[at])
        at += 1
        return value

    while at < len(tokens):
        if re.fullmatch(r"[A-Za-z]", tokens[at]):
            command = tokens[at]
            at += 1
        if command is None:
            fail("mark.svg: the path does not start with a command")
        lower = command.islower()
        kind = command.upper()
        if kind == "M":
            nx, ny = number(), number()
            if lower:
                nx, ny = nx + x, ny + y
            if steps:
                subpaths.append(steps)
            steps = [("move", nx, ny)]
            x, y, start_x, start_y, last = nx, ny, nx, ny, None
            command = "l" if lower else "L"
        elif kind in "LHV":
            nx, ny = x, y
            if kind == "L":
                nx, ny = number(), number()
                if lower:
                    nx, ny = nx + x, ny + y
            elif kind == "H":
                nx = number() + (x if lower else 0)
            else:
                ny = number() + (y if lower else 0)
            steps.append(("line", nx, ny))
            x, y, last = nx, ny, None
        elif kind in "CS":
            values = [number() for _ in range(6 if kind == "C" else 4)]
            if lower:
                values = [value + (x if index % 2 == 0 else y) for index, value in enumerate(values)]
            if kind == "S":
                first = (2 * x - last[0], 2 * y - last[1]) if last else (x, y)
                values = [*first, *values]
            steps.append(("curve", *values))
            last = (values[2], values[3])
            x, y = values[4], values[5]
        elif kind == "Z":
            steps.append(("close",))
            x, y, last = start_x, start_y, None
        else:
            fail(f"mark.svg: the path uses {command!r}, which this script does not draw")
    if steps:
        subpaths.append(steps)
    return subpaths


def mark_subpaths() -> list:
    """The mark's subpaths in the 64-point box Hex's own mark is drawn in, 54 points across."""
    svg = (STORE / "mark.svg").read_text(encoding="utf-8")
    found = re.findall(r'\sd="([^"]+)"', svg)
    if len(found) != 1:
        fail("mark.svg: expected one <path> with a d attribute")
    subpaths = svg_steps(found[0])
    if len(subpaths) != 2:
        fail(f"mark.svg: expected two subpaths (the target and its ring), found {len(subpaths)}")
    points = [(step[i], step[i + 1]) for steps in subpaths for step in steps for i in range(1, len(step), 2)]
    left, right = min(p[0] for p in points), max(p[0] for p in points)
    top, bottom = min(p[1] for p in points), max(p[1] for p in points)
    scale = 54 / max(right - left, bottom - top)
    dx = (64 - (right - left) * scale) / 2 - left * scale
    dy = (64 - (bottom - top) * scale) / 2 - top * scale

    def placed(step):
        values = [round(value * scale + (dx if index % 2 == 0 else dy), 2) for index, value in enumerate(step[1:])]
        return (step[0], *values)

    return [[placed(step) for step in steps] for steps in subpaths]


def path_lines(name: str, steps: list, indent: str) -> list:
    lines = []
    for step in steps:
        v = step[1:]
        if step[0] == "move":
            lines.append(f"{indent}{name}.move(to: p({v[0]}, {v[1]}))")
        elif step[0] == "line":
            lines.append(f"{indent}{name}.addLine(to: p({v[0]}, {v[1]}))")
        elif step[0] == "curve":
            lines.append(f"{indent}{name}.addCurve(to: p({v[4]}, {v[5]}), control1: p({v[0]}, {v[1]}), control2: p({v[2]}, {v[3]}))")
        else:
            lines.append(f"{indent}{name}.closeSubpath()")
    return lines


def mark_view(name: str) -> str:
    target, ring = mark_subpaths()
    body = [
        f"/// {name}'s mark (`ios/store/mark.svg`), where Hex draws its hexagons: the ring in `color`,",
        "/// the target and its arrow in `coreColor`. Written by `scripts/store-brand.py`.",
        "struct HexMarkView: View {",
        "    var size: CGFloat = 20",
        "    var color: Color = HexTheme.textBase",
        "    var coreColor: Color? = nil",
        "",
        "    var body: some View {",
        "        Canvas { context, canvasSize in",
        "            let s = min(canvasSize.width, canvasSize.height) / 64.0",
        "            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * s, y: y * s) }",
        "            var target = Path()",
        *path_lines("target", target, " " * 12),
        "            var ring = Path()",
        *path_lines("ring", ring, " " * 12),
        "            context.fill(ring, with: .color(color))",
        "            context.fill(target, with: .color(coreColor ?? color))",
        "        }",
        "        .frame(width: size, height: size)",
        "        .accessibilityHidden(true)",
        "    }",
        "}",
    ]
    return "\n".join(body)


def mark_path(name: str) -> str:
    target, ring = mark_subpaths()
    body = [
        f"/// {name}'s mark on the keys, as `HexMarkView` draws it. Written by `scripts/store-brand.py`.",
        "enum HexMarkPath {",
        "    static func draw(in context: CGContext, rect: CGRect, color: UIColor, coreColor: UIColor?) {",
        "        let side = min(rect.width, rect.height)",
        "        let s = side / 64",
        "        let origin = CGPoint(x: rect.midX - side / 2, y: rect.midY - side / 2)",
        "        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: origin.x + x * s, y: origin.y + y * s) }",
        "        let target = CGMutablePath()",
        *path_lines("target", target, " " * 8),
        "        let ring = CGMutablePath()",
        *path_lines("ring", ring, " " * 8),
        "        context.saveGState()",
        "        context.setFillColor(color.cgColor)",
        "        context.addPath(ring)",
        "        context.fillPath()",
        "        context.setFillColor((coreColor ?? color).cgColor)",
        "        context.addPath(target)",
        "        context.fillPath()",
        "        context.restoreGState()",
        "    }",
        "}",
    ]
    return "\n".join(body)


def replace_declaration(file: str, opening: str, replacement: str) -> None:
    """Puts `replacement` where the declaration that starts with `opening` is, doc comment
    included. The declaration ends at the brace that closes it."""
    path = IOS / file
    lines = path.read_text(encoding="utf-8").split("\n")
    starts = [index for index, line in enumerate(lines) if line.startswith(opening)]
    if len(starts) != 1:
        fail(f"{file}: expected one {opening!r}")
    start = end = starts[0]
    depth = 0
    while True:
        depth += lines[end].count("{") - lines[end].count("}")
        if depth == 0:
            break
        end += 1
        if end == len(lines):
            fail(f"{file}: {opening!r} never closes")
    while start > 0 and lines[start - 1].startswith("///"):
        start -= 1
    lines[start : end + 1] = replacement.split("\n")
    path.write_text("\n".join(lines), encoding="utf-8")


def swift_string(text: str) -> str:
    return text.replace("\\", "\\\\").replace('"', '\\"')


def credit_entry(credit: dict) -> str:
    license_text = (IOS.parent / "LICENSE").read_text(encoding="utf-8").strip()
    if "MIT License" not in license_text:
        fail("LICENSE is no longer the MIT License: the credit in brand.json says it is.")
    body = credit["body"].strip() + "\n\n" + license_text
    lines = ["        Entry(", f'            title: "{swift_string(credit["title"])}",', '            body: """']
    lines += ["            " + line.replace("\\", "\\\\").replace('"""', '\\"\\"\\"') if line else "" for line in body.split("\n")]
    lines += ['            """', "        ),"]
    return "\n".join(lines)


def empty_manifest() -> str:
    """The app's privacy manifest with nothing collected; the reasons for the APIs it uses stay."""
    path = IOS / MANIFEST
    manifest = plistlib.loads(path.read_bytes())
    if "NSPrivacyCollectedDataTypes" not in manifest:
        fail(f"{MANIFEST}: expected NSPrivacyCollectedDataTypes")
    manifest["NSPrivacyCollectedDataTypes"] = []
    data = plistlib.dumps(manifest, sort_keys=False)
    path.write_bytes(data)
    return hashlib.sha256(data).hexdigest()


def touched() -> list:
    listed = subprocess.run(
        ["git", "diff", "--name-only", "--", *SOURCES, "project.yml"],
        cwd=IOS, check=True, capture_output=True, text=True).stdout.split()
    return [str(pathlib.Path(name).relative_to("ios")) if name.startswith("ios/") else name for name in listed]


def undo() -> None:
    files = touched()
    if not files:
        print("Nothing to put back.")
        return
    subprocess.run(["git", "checkout", "--", *files], cwd=IOS, check=True)
    print(f"Put back {len(files)} files (signing included: run personal-signing.py again for a signed build).")


def leftovers(namer: Namer) -> list:
    found = []
    for path in swift_files():
        for number, line in enumerate(path.read_text(encoding="utf-8").split("\n"), 1):
            if line.lstrip().startswith("//"):
                continue
            for text in re.findall(r'"((?:[^"\\]|\\.)*)"', line):
                if HEX.search(text) and not any(phrase in text for phrase in namer.keep):
                    found.append(f"{path.relative_to(IOS)}:{number}: {text}")
    return found


def main() -> None:
    args = sys.argv[1:]
    if args == ["--undo"]:
        undo()
        return
    brand = json.loads((STORE / "brand.json").read_text(encoding="utf-8"))
    version = None
    if "--version" in args:
        at = args.index("--version")
        if at + 1 >= len(args):
            fail("usage: store-brand.py [--version <version> | --store] | --undo")
        version = args[at + 1]
        del args[at : at + 2]
    if "--store" in args:
        args.remove("--store")
        version = version or brand["version"]
    if args:
        fail("usage: store-brand.py [--version <version> | --store] | --undo")
    if version is not None and not re.fullmatch(r"\d+(\.\d+){0,2}", version):
        fail(f"{version!r} is not a version (like 1.0 or 1.0.1)")
    name = brand["name"]
    if not re.fullmatch(r"\w[\w .&+'-]{0,23}", name):
        fail(f"{name!r} is not a name for the Home Screen")
    if not re.fullmatch(r"\d{6,12}", brand["appStoreID"]):
        fail("appStoreID in brand.json is not an App Store Connect Apple ID (digits)")
    for label, link in brand["links"].items():
        if not re.fullmatch(r"https://[^\s\"\\]+", link):
            fail(f"{label} in brand.json is not an https link")
    namer = Namer(name, brand["keepHex"])

    # The mark first: its replacement is written against upstream's declarations.
    replace_declaration("HEXShared/HexTheme.swift", "struct HexMarkView: View {", mark_view(name))
    replace_declaration("HEXShared/FullKeyboard/FullKeyboardPalette.swift", "enum HexMarkPath {", mark_path(name))

    links = IOS / "HEXMobile/HexLinks.swift"
    text = links.read_text(encoding="utf-8")
    text = replace(text, r'(static let privacyPolicy = ).*', rf'\g<1>URL(string: "{brand["links"]["privacyPolicy"]}")!', "HexLinks.swift")
    text = replace(text, r'(static let support = ).*', rf'\g<1>URL(string: "{brand["links"]["support"]}")!', "HexLinks.swift")
    text = replace(text, r'(itms-apps://itunes\.apple\.com/app/id)\d+', rf'\g<1>{brand["appStoreID"]}', "HexLinks.swift")
    links.write_text(text, encoding="utf-8")

    thanks = IOS / "HEXMobile/AcknowledgementsView.swift"
    text = thanks.read_text(encoding="utf-8")
    opening = "    static let entries: [Entry] = [\n"
    if text.count(opening) != 1:
        fail("AcknowledgementsView.swift: expected one `static let entries: [Entry] = [`")
    thanks.write_text(text.replace(opening, opening + credit_entry(brand["credit"]) + "\n"), encoding="utf-8")

    news = IOS / "HEXMobile/WhatsNew/WhatsNew.swift"
    text = news.read_text(encoding="utf-8")
    opening = "    static let releases: [WhatsNewRelease] = [\n"
    if text.count(opening) != 1:
        fail("WhatsNew.swift: expected one `static let releases: [WhatsNewRelease] = [`")
    news.write_text(text.replace(
        opening,
        f"    static let releases: [WhatsNewRelease] = []\n\n    /// Hex's own lists, which {name} does not show.\n    static let hexReleases: [WhatsNewRelease] = [\n"), encoding="utf-8")

    files = rename_sources(namer)
    for catalog in CATALOGS:
        rename_catalog(IOS / catalog, namer)
    for strings in STRINGS:
        rename_strings(IOS / strings, namer)

    project = IOS / "project.yml"
    yml = project.read_text(encoding="utf-8")
    yml = replace(yml, r"(?m)^( +- path: )\.\./app/AppIcon\.icon$", r"\g<1>store/AppIcon.icon", "project.yml")
    yml = replace(yml, r"(?m)^( +NS\w+UsageDescription: .*)$", lambda match: namer(match.group(1)), "project.yml", least=4)
    # Without `personal-signing.py --name`, the names iOS lists are still Hex's.
    yml = re.sub(r"(?m)^( +CFBundleDisplayName: )Hex( Keyboard)?$",
                 lambda match: match.group(1) + json.dumps(name + (match.group(2) or ""), ensure_ascii=False), yml)
    digest = empty_manifest()
    if "HEX_IOS_PRIVACY_MANIFEST_SHA256" in yml:
        fail("project.yml already names a privacy manifest; try --undo first")
    yml = replace(yml, r"(?m)^( +)(DEVELOPMENT_TEAM: \w+)$", rf"\g<1>\g<2>\n\g<1>HEX_IOS_PRIVACY_MANIFEST_SHA256: {digest}", "project.yml")
    if version is not None:
        yml = replace(yml, r"(?m)^( +MARKETING_VERSION: ).*$", rf"\g<1>{version}", "project.yml", least=3)
    project.write_text(yml, encoding="utf-8")

    print(f"{name}: the name in {files} Swift files and {len(CATALOGS)} String Catalogs, its mark, icon, links and credit to Hex"
          + (f", version {version}." if version is not None else "."))
    left = leftovers(namer)
    for line in left:
        print(f"store-brand: warning: still says Hex: {line}")
    print("Next: xcodegen generate, then build the HEXMobile scheme.")


if __name__ == "__main__":
    main()

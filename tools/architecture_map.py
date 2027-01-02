"""Rebuild the local UNBOUND source explorer. Python 3.10+, no plug-ins."""
import ast
import json
import os
import posixpath
import re
import subprocess
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "build/architecture"
GODOT = {".gd", ".tscn", ".tres", ".gdshader", ".gdshaderinc", ".godot"}
CODE = GODOT | {".py", ".ps1", ".cpp"}
MODULES = {
    "shared": "Общие настройки запуска",
    "vehicles/unbound/core": "Физика и ввод машины",
    "vehicles/unbound/rc12": "Сравнение RC12",
    "vehicles/unbound/view": "Визуал машины",
    "vehicles/unbound/audio": "Звук машины",
    "game/player": "Персонаж",
    "game/interaction": "Взаимодействия",
    "game/ui": "Интерфейс",
    "game/world/tomsk": "Томск",
    "game/world/Tomsk": "Томск",
    "game/world": "Окружение и полигон",
    "game/services": "Сервисы",
    "game/sky": "Сервисы",
    "game/audio_fx": "Звук мира",
    "game": "Мир и сценарии",
    "lab": "DrivingLab",
    "native_assets": "Ресурсы персонажа",
}


def sources():
    # Include the private local game files and untracked work. Exclude import caches.
    for folder, dirs, names in os.walk(ROOT / "godot"):
        dirs[:] = [d for d in dirs if not d.startswith(".")]
        for name in names:
            path = Path(folder) / name
            if path.suffix in GODOT:
                yield path.relative_to(ROOT).as_posix()
    files = subprocess.check_output(
        ["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard",
         "--", "tools", "character-lab", ":(top,glob)*.ps1"], cwd=ROOT
    ).decode().split("\0")
    # Local native helper source currently falls under the broad /tools/** ignore.
    for name in set(files) | {"tools/windows/PadFeedback.cpp"}:
        if Path(name).suffix in CODE and (ROOT / name).is_file():
            yield name


def classify(name):
    if not name.startswith("godot/"):
        return "tools", name.split("/")[0] if "/" in name else "Сборка"
    local = name[6:]
    if local.startswith("tests/"):
        return "tests", "/".join(local.split("/")[:2])
    return "game", next((v for k, v in MODULES.items() if local.startswith(k)), "Проект")


# Replace comments and string contents without moving line/column positions.
TOKENS = re.compile(r'''(?s:""".*?"""|\x27{3}.*?\x27{3})|"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|\#[^\n]*''')
METHOD = re.compile(r"(?:static\s+)?func\s+(\w+)\s*\(")
CALL = re.compile(r"(?<![.\w])(?:self\.)?(\w+)\s*\(")


def gd_methods(source):
    clean = TOKENS.sub(lambda m: re.sub(r"[^\n]", " ", m[0]), source).splitlines()
    lines = source.splitlines()
    classes, methods = [], []
    for i, line in enumerate(clean):
        body = line.lstrip()
        if not body:
            continue
        indent = len(line) - len(body)
        while classes and classes[-1][0] >= indent:
            classes.pop()
        inner = re.match(r"class\s+(\w+)", body)
        if inner:
            classes.append((indent, inner[1]))
        match = METHOD.match(body)
        if not match:
            continue
        # A declaration can span several lines, including defaults like Vector3(...).
        depth = 0
        for j in range(i, len(clean)):
            for position, char in enumerate(clean[j]):
                depth += (char == "(") - (char == ")")
                if char == ")" and depth == 0:
                    break
            if depth == 0:
                break
        colon = clean[j].find(":", position + 1)
        if colon < 0:
            raise ValueError(f"Unrecognized signature at {i+1}: {lines[i]}")
        signature = " ".join(x.strip() for x in lines[i:j] + [lines[j][:colon]])
        end = j
        for k in range(j+1, len(clean)):
            if not clean[k].strip():
                continue
            if len(clean[k]) - len(clean[k].lstrip()) <= indent:
                break
            end = k
        scope = "".join(cls + "." for _, cls in classes)
        calls = CALL.findall(clean[j][colon+1:] + "\n" + "\n".join(clean[j+1:end+1]))
        methods.append(dict(name=scope + match[1], line=i+1, end=end+1, signature=signature,
                            calls=sorted({scope + c for c in calls})))
    known = {f["name"] for f in methods}
    for f in methods:
        f["calls"] = [c for c in f["calls"] if c in known]
    return methods


def python_methods(source):
    def visit(node, prefix=""):
        for child in ast.iter_child_nodes(node):
            scope = prefix
            if isinstance(child, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
                scope += child.name + "."
                if not isinstance(child, ast.ClassDef):
                    yield dict(name=scope[:-1], line=child.lineno, end=child.end_lineno,
                               signature=f"{child.name}({ast.unparse(child.args)})")
            yield from visit(child, scope)
    return list(visit(ast.parse(source)))


DECLARATIONS = {
    ".ps1": re.compile(r"^\s*function\s+([\w-]+)", re.I),
    ".cpp": re.compile(r"^\w+\s+(\w+)\s*\("),
    ".gdshader": re.compile(r"^\s*(?:\w+\s+)?(?:void|float|int|bool|[biu]?vec\d|mat\d)\s+(\w+)\s*\("),
}
DECLARATIONS[".gdshaderinc"] = DECLARATIONS[".gdshader"]


def functions(ext, source):
    if ext == ".gd":
        return gd_methods(source)
    if ext == ".py":
        return python_methods(source)
    if ext in DECLARATIONS:
        return [dict(name=m[1], line=i, signature=line.strip().split("{")[0])
                for i, line in enumerate(source.splitlines(), 1)
                if (m := DECLARATIONS[ext].match(line))]
    return []


def references(name, source, paths):
    # Resource literals, including CORE+"Sport.tscn" and Tomsk's ROOT+"t11/...".
    if not name.startswith("godot/"):
        return {}
    if name.endswith(".gd"):
        source = TOKENS.sub(lambda m: m[0] if m[0][0] != "#" and "\n" not in m[0]
                            else "\n" * m[0].count("\n"), source)
    prefixes = dict(re.findall(r"""(?m)^const\s+(\w+)[^=\n]*=\s*["'](res://[^"'\n]*/)["']""", source))
    result = {}
    for i, line in enumerate(source.splitlines(), 1):
        if not any(ext in line for ext in (".gd", ".tscn", ".tres")):
            continue
        for m in re.finditer(r"""(?:\b(\w+)\s*\+\s*)?["']\*?([^"'\n]+?\.(?:gd|tscn|tres|gdshader|gdshaderinc))["']""", line):
            path = prefixes.get(m[1], "") + m[2]
            target = ("godot/" + path[6:] if path.startswith("res://") else
                      posixpath.normpath(posixpath.join(posixpath.dirname(name), path)))
            if target != name and target in paths:
                result.setdefault(target, i)
    return result


def collect():
    paths = sorted(sources())
    known = set(paths)
    data = {}
    for name in paths:
        source = (ROOT / name).read_text(encoding="utf-8-sig")
        kind, module = classify(name)
        try:
            methods = functions(Path(name).suffix, source)
        except (ValueError, SyntaxError) as error:
            raise RuntimeError(name) from error
        data[name] = dict(kind=kind, module=module, lines=len(source.splitlines()),
                          methods=methods, refs=references(name, source, known))
    return data


def main():
    data = collect()
    OUT.mkdir(parents=True, exist_ok=True)
    payload = json.dumps(data, ensure_ascii=False, separators=(",", ":"))
    (OUT / "map.js").write_text("window.UNBOUND = " + payload + ";\n", encoding="utf-8")
    for kind in ("game", "tests", "tools"):
        rows = [v for k, v in data.items() if v["kind"] == kind and k.endswith(".gd")]
        print(kind, len(rows), "GDScript files,", sum(len(v["methods"]) for v in rows),
              "methods,", sum(v["lines"] for v in rows), "lines")
    print(len(data), "files indexed. Open docs/architecture/index.html")


if __name__ == "__main__":
    main()

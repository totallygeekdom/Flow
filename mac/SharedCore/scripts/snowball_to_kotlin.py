#!/usr/bin/env python3
"""Turns the Snowball stemmers the Android app generates (Java, see
scripts/neuro/gen_snowball.sh) into Kotlin for the Mac's shared core.

Snowball has no Kotlin backend, but its Java output is a small, regular subset:
labeled blocks, `while (true)` loops, `switch` on among_var and calls into
SnowballProgram. This rewrites exactly that subset and fails loudly on anything
else. Rerun it whenever gen_snowball.sh moves to a new Snowball release:

    python3 mac/SharedCore/scripts/snowball_to_kotlin.py

The jvmTest SnowballTests checks every stemmer against expected stems that the
Java stemmers produced.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[3]
SRC = ROOT / "app/src/main/java/org/tartarus/snowball/ext"
OUT = ROOT / "mac/SharedCore/src/commonMain/kotlin/twins/snowball/ext"


def translate(java: str, name: str) -> str:
    lines = java.splitlines()
    out = []
    # Each open brace: (kind, label). kind: class, method, if, loop, labblock, bare, switch, case, array.
    stack = []
    loop_counter = 0
    prev = ""  # previous meaningful line, stripped
    pending = None  # what the next lone "{" opens
    i = 0
    skipping_method = 0

    def innermost(kinds):
        for kind, label in reversed(stack):
            if kind in kinds:
                return kind, label
        raise SystemExit(f"{name}: no enclosing {kinds} at line {i + 1}")

    def close_case_if_open(indent):
        if stack and stack[-1][0] == "case":
            stack.pop()
            out.append(indent + "}")

    while i < len(lines):
        raw = lines[i]
        line = raw.strip()
        indent = raw[: len(raw) - len(raw.lstrip())]
        i += 1

        if skipping_method:
            skipping_method += line.count("{") - line.count("}")
            continue
        if not line or line.startswith("//") or line.startswith("/*") or line.startswith("*") or line.startswith("*/"):
            if line.startswith("// Generated"):
                out.append(raw)
            continue
        if line.startswith("package ") or line.startswith("import ") or line.startswith("@SuppressWarnings"):
            continue
        if line == "@Override":
            prev = line
            continue
        if line.startswith("public boolean equals(") or line.startswith("public int hashCode("):
            skipping_method = 1
            # Drop the @Override already skipped above.
            continue

        m = re.fullmatch(r"public class (\w+) extends org\.tartarus\.snowball\.SnowballStemmer \{", line)
        if m:
            out.append(f"@Suppress(\"unused\", \"UNUSED_VARIABLE\", \"NAME_SHADOWING\", \"LocalVariableName\", \"FunctionName\", \"ClassName\", \"PropertyName\", \"CanBeVal\", \"LiftReturnOrAssignment\", \"KotlinConstantConditions\")")
            out.append(f"class {m.group(1)} : SnowballStemmer() {{")
            stack.append(("class", None))
            prev = line
            continue

        m = re.fullmatch(r"private final static Among\[\] (\w+) = \{", line)
        if m:
            out.append(f"{indent}private val {m.group(1)} = arrayOf(")
            stack.append(("array", None))
            continue
        if stack and stack[-1][0] == "array":
            if line == "};":
                stack.pop()
                out.append(indent + ")")
                continue
            m = re.fullmatch(r'new Among\(("(?:[^"\\]|\\.)*"), (-?\d+), (-?\d+)\)(,?)', line)
            if not m:
                raise SystemExit(f"{name}:{i}: unexpected Among {line}")
            out.append(f"{indent}Among({kotlin_string(m.group(1))}, {m.group(2)}, {m.group(3)}){m.group(4)}")
            continue

        m = re.fullmatch(r"private static final char\[\] (\w+) = \{([\d, ]+)\};", line)
        if m:
            values = ", ".join(v.strip() for v in m.group(2).split(",") if v.strip())
            out.append(f"{indent}private val {m.group(1)} = intArrayOf({values})")
            continue

        m = re.fullmatch(r"private (int|boolean) (\w+);", line)
        if m:
            out.append(f"{indent}private var {m.group(2)} = {'0' if m.group(1) == 'int' else 'false'}")
            continue

        m = re.fullmatch(r"(private|public) boolean (\w+)\(\) \{", line)
        if m:
            if m.group(2) == "stem":
                out.append(f"{indent}override fun stem(): Boolean {{")
            else:
                out.append(f"{indent}private fun {m.group(2)}(): Boolean {{")
            stack.append(("method", None))
            prev = line
            continue

        m = re.fullmatch(r"(lab\d+): \{", line)
        if m:
            out.append(f"{indent}{m.group(1)}@ do {{")
            stack.append(("labblock", m.group(1)))
            prev = line
            continue

        m = re.fullmatch(r"(golab\d+): while \(true\)", line)
        if m:
            pending = ("loop", m.group(1))
            out.append(f"{indent}{m.group(1)}@ while (true)")
            prev = line
            continue
        if line == "while (true)":
            loop_counter += 1
            label = f"loop{loop_counter}"
            pending = ("loop", label)
            out.append(f"{indent}{label}@ while (true)")
            prev = line
            continue

        m = re.fullmatch(r"switch \((\w+)\) \{", line)
        if m:
            out.append(f"{indent}when ({m.group(1)}) {{")
            stack.append(("switch", None))
            prev = line
            continue
        m = re.fullmatch(r"case (\d+):", line)
        if m:
            close_case_if_open(indent)
            if not stack or stack[-1][0] != "switch":
                raise SystemExit(f"{name}:{i}: case outside switch")
            out.append(f"{indent}{m.group(1)} -> {{")
            stack.append(("case", None))
            prev = line
            continue

        if re.fullmatch(r"if \(.*\)", line):
            pending = ("if", None)
            out.append(indent + line)
            prev = line
            continue

        if line == "{":
            if pending:
                stack.append(pending)
                pending = None
                out.append(raw)
            else:
                stack.append(("bare", None))
                out.append(f"{indent}do {{")
            prev = line
            continue

        if line == "}" or line == "};":
            if not stack:
                raise SystemExit(f"{name}:{i}: unbalanced }}")
            # A switch's last case closes with the switch.
            if stack[-1][0] == "case":
                stack.pop()
                out.append(indent + "    }")
            kind, label = stack.pop()
            if kind in ("labblock", "bare"):
                out.append(f"{indent}}} while (false)")
            else:
                out.append(indent + "}")
            prev = line
            continue

        m = re.fullmatch(r"break (\w+);", line)
        if m:
            out.append(f"{indent}break@{m.group(1)}")
            prev = line
            continue
        if line == "break;":
            kind, label = innermost(("loop", "switch"))
            if kind == "switch":
                # Ends a case; Kotlin's when doesn't fall through. Must be the case's last statement.
                if stack[-1][0] != "case":
                    raise SystemExit(f"{name}:{i}: break out of a switch from inside a nested block")
                continue
            out.append(f"{indent}break@{label}")
            prev = line
            continue
        if line == "continue;":
            kind, label = innermost(("loop",))
            out.append(f"{indent}continue@{label}")
            prev = line
            continue

        m = re.fullmatch(r"int (\w+)( = .*)?;", line)
        if m:
            out.append(f"{indent}var {m.group(1)}{m.group(2) or ' = 0'}")
            prev = line
            continue

        # Plain statements: assignments, calls, returns. Kotlin takes them as they are once
        # the semicolon goes, as long as nothing Java-only is left.
        if not line.endswith(";"):
            raise SystemExit(f"{name}:{i}: unexpected line {line!r}")
        statement = line[:-1]
        if re.search(r"\bnew\b|\(char\)|\binstanceof\b|\bclass\b", statement):
            raise SystemExit(f"{name}:{i}: Java-only syntax in {line!r}")
        statement = re.sub(r'"(?:[^"\\]|\\.)*"', lambda mm: kotlin_string(mm.group(0)), statement)
        out.append(indent + statement)
        prev = line

    if stack:
        raise SystemExit(f"{name}: unclosed blocks {stack}")
    header = [
        "// Translated from app/src/main/java/org/tartarus/snowball/ext by",
        "// mac/SharedCore/scripts/snowball_to_kotlin.py. Don't edit by hand: rerun the script.",
        "package org.tartarus.snowball.ext",
        "",
        "import org.tartarus.snowball.Among",
        "import org.tartarus.snowball.SnowballStemmer",
        "",
    ]
    return "\n".join(header + out) + "\n"


def kotlin_string(java_literal: str) -> str:
    # Java and Kotlin share \uXXXX, \\, \", \n; only $ needs escaping in Kotlin.
    return java_literal.replace("$", "\\$")


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    files = sorted(SRC.glob("*Stemmer.java"))
    if not files:
        sys.exit(f"no stemmers in {SRC}")
    for java in files:
        kotlin = translate(java.read_text(), java.name)
        (OUT / (java.stem + ".kt")).write_text(kotlin)
        print(f"{java.name} -> {(OUT / (java.stem + '.kt')).relative_to(ROOT)}")


if __name__ == "__main__":
    main()

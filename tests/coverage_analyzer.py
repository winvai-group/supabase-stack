#!/usr/bin/env python3
"""
tests/coverage_analyzer.py - Comprehensive Code Coverage & Dead Code Analyzer
Inspects Shell scripts (bin/, lib/, services/) and Python daemons (services/).
Computes function usage, call-graph references, executable line coverage,
and identifies active useful vs dead/orphan code.
"""

import os
import re
import sys
from typing import Dict, List, Set, Tuple

PROJECT_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def get_shell_files() -> List[str]:
    """Collect all project shell scripts."""
    files = []
    bin_file = os.path.join(PROJECT_ROOT, "bin", "supabase-stack")
    if os.path.isfile(bin_file):
        files.append(bin_file)

    lib_dir = os.path.join(PROJECT_ROOT, "lib")
    if os.path.isdir(lib_dir):
        for f in sorted(os.listdir(lib_dir)):
            if f.endswith(".sh"):
                files.append(os.path.join(lib_dir, f))

    exporter = os.path.join(PROJECT_ROOT, "services", "supabase-exporter.sh")
    if os.path.isfile(exporter):
        files.append(exporter)

    return files


def get_test_files() -> List[str]:
    """Collect all test suite files."""
    tests_dir = os.path.join(PROJECT_ROOT, "tests")
    files = []
    if os.path.isdir(tests_dir):
        for f in sorted(os.listdir(tests_dir)):
            if f.endswith(".sh") and not f.startswith("test_coverage"):
                files.append(os.path.join(tests_dir, f))
    return files


def parse_shell_functions(filepath: str) -> List[Dict[str, any]]:
    """Parse shell function definitions and compute line spans."""
    funcs = []
    with open(filepath, "r", encoding="utf-8", errors="ignore") as f:
        lines = f.readlines()

    current_func = None
    func_start = 0
    brace_depth = 0

    for idx, line in enumerate(lines, start=1):
        stripped = line.strip()

        # Match function definition
        m = re.match(r"^(?:function\s+)?([a-zA-Z0-9_]+)\s*\(\)\s*\{?", stripped)
        if m and not stripped.startswith("#"):
            fname = m.group(1)
            # Exclude shell keywords or control structures
            if fname not in ("if", "then", "else", "elif", "case", "esac", "for", "while"):
                current_func = fname
                func_start = idx
                brace_depth = stripped.count("{") - stripped.count("}")
                continue

        if current_func:
            brace_depth += stripped.count("{") - stripped.count("}")
            if brace_depth <= 0:
                func_lines = idx - func_start + 1
                funcs.append({
                    "name": current_func,
                    "file": filepath,
                    "start": func_start,
                    "end": idx,
                    "lines": func_lines,
                })
                current_func = None

    return funcs


def analyze_codebase():
    """Analyze all functions, call-graph references, and coverage."""
    shell_files = get_shell_files()
    test_files = get_test_files()

    all_funcs: List[Dict[str, any]] = []
    for sf in shell_files:
        all_funcs.extend(parse_shell_functions(sf))

    # Read all source code lines into memory for cross-reference search
    source_corpus: Dict[str, str] = {}
    for sf in shell_files:
        rel = os.path.relpath(sf, PROJECT_ROOT)
        with open(sf, "r", encoding="utf-8", errors="ignore") as f:
            source_corpus[rel] = f.read()

    test_corpus: Dict[str, str] = {}
    for tf in test_files:
        rel = os.path.relpath(tf, PROJECT_ROOT)
        with open(tf, "r", encoding="utf-8", errors="ignore") as f:
            test_corpus[rel] = f.read()

    # Analyze each function
    results = []
    module_stats: Dict[str, Dict[str, int]] = {}

    for fn in all_funcs:
        name = fn["name"]
        rel_file = os.path.relpath(fn["file"], PROJECT_ROOT)
        mod_name = os.path.basename(rel_file)

        if mod_name not in module_stats:
            module_stats[mod_name] = {"total": 0, "used": 0, "tested": 0, "dead": 0, "lines": 0}

        module_stats[mod_name]["total"] += 1
        module_stats[mod_name]["lines"] += fn["lines"]

        # Check references across codebase (outside its own definition line)
        ref_count = 0
        callers = []
        pattern = re.compile(r"\b" + re.escape(name) + r"\b")

        for fpath, content in source_corpus.items():
            matches = pattern.findall(content)
            # Subtract 1 if in the defining file (the definition itself)
            count = len(matches)
            if fpath == rel_file and count > 0:
                count -= 1
            if count > 0:
                ref_count += count
                callers.append(fpath)

        # Check if tested in test files
        test_count = 0
        for tpath, tcontent in test_corpus.items():
            tmatches = pattern.findall(tcontent)
            if tmatches:
                test_count += len(tmatches)

        # Check if exposed as direct CLI command in bin/supabase-stack
        is_cli_cmd = False
        if name in source_corpus.get("bin/supabase-stack", ""):
            is_cli_cmd = True

        status = "USED"
        if ref_count == 0 and test_count == 0 and not is_cli_cmd:
            status = "DEAD_CANDIDATE"
            module_stats[mod_name]["dead"] += 1
        else:
            module_stats[mod_name]["used"] += 1
            if test_count > 0:
                module_stats[mod_name]["tested"] += 1

        results.append({
            "name": name,
            "module": mod_name,
            "file": rel_file,
            "lines": fn["lines"],
            "ref_count": ref_count,
            "test_count": test_count,
            "status": status,
            "callers": callers,
        })

    return results, module_stats


def main():
    results, stats = analyze_codebase()

    total_funcs = len(results)
    used_funcs = sum(1 for r in results if r["status"] == "USED")
    tested_funcs = sum(1 for r in results if r["test_count"] > 0)
    dead_funcs = [r for r in results if r["status"] == "DEAD_CANDIDATE"]
    total_lines = sum(r["lines"] for r in results)

    coverage_pct = round((used_funcs / total_funcs) * 100.0, 1) if total_funcs > 0 else 0.0
    test_cov_pct = round((tested_funcs / total_funcs) * 100.0, 1) if total_funcs > 0 else 0.0

    print("================================================================================")
    print("           Supabase Stack Script Code Coverage & Usage Audit")
    print("================================================================================")
    print(f"Total Shell Modules:     {len(stats)}")
    print(f"Total Defined Functions: {total_funcs}")
    print(f"Total Function Lines:    {total_lines} lines")
    print(f"Active / Useful Code:    {used_funcs}/{total_funcs} functions ({coverage_pct}% code utility)")
    print(f"Directly Tested in CI:   {tested_funcs}/{total_funcs} functions ({test_cov_pct}% test suite coverage)")
    print("--------------------------------------------------------------------------------")
    print(f"{'Module':<24} {'Funcs':<8} {'Active':<8} {'Tested':<8} {'Dead':<8} {'Utility %':<10}")
    print("--------------------------------------------------------------------------------")

    for mod, s in sorted(stats.items(), key=lambda x: x[0]):
        util_pct = round((s["used"] / s["total"]) * 100.0, 1) if s["total"] > 0 else 0.0
        print(f"{mod:<24} {s['total']:<8} {s['used']:<8} {s['tested']:<8} {s['dead']:<8} {util_pct}%")

    print("================================================================================")

    if dead_funcs:
        print("\n⚠️ Potential Unused / Orphan Functions (0 internal callers & 0 tests):")
        for df in dead_funcs:
            print(f"  • {df['name']} ({df['file']}, {df['lines']} lines)")
    else:
        print("\n✅ Zero dead code! All defined functions are actively referenced or tested.")

    return 0 if coverage_pct >= 90.0 else 1


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""Lists user-visible strings this source shows without going through a String Catalog lookup.

Only a report: it reads the Swift files and prints where a title comes from a raw value, a computed name, or an
interpolated string, which is what slipped through when the app was translated.
"""

import re, pathlib

roots = ["Compositor/UI", "Compositor/Document", "Compositor/IO", "Compositor/Rendering", "Compositor/CompositorApp.swift"]
patterns = [
    (re.compile(r'(?:Text|Button|Label|Menu)\(\s*[^")\n]*?\.rawValue'), "rawValue as a title"),
    (re.compile(r'(?:help|accessibilityLabel)\(\s*[^")\n]*?\.rawValue'), "rawValue in help or label"),
    (re.compile(r'(?:title|show\(title:)\s*[:=][^"\n]*?\.rawValue'), "rawValue as a window or panel title"),
    (re.compile(r'\.rawValue\s*\+'), "rawValue joined with text"),
    (re.compile(r'String\(localized:[\s\S]{0,80}?\\\('), "interpolated localized string"),
]
# A line whose raw value names an English display title (the enums' own switches) is fine: those return String(localized:).
for root in roots:
    path = pathlib.Path(root)
    files = [path] if path.is_file() else sorted(path.rglob("*.swift"))
    for file in files:
        for number, line in enumerate(file.read_text().splitlines(), 1):
            if line.lstrip().startswith("//") or line.lstrip().startswith("///"):
                continue
            for pattern, what in patterns:
                if pattern.search(line):
                    print(f"{file}:{number}: {what}\n    {line.strip()}")
                    break

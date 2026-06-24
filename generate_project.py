#!/usr/bin/env python3
"""Regenerate LiquidVisionClassifier from the current checked-in project files.

The previous generator embedded large Swift sources directly in Python strings.
That is brittle now that the Swift files contain multiline Swift literals and
additional source files. This wrapper keeps the current source tree and project
file as the source of truth and validates the required files are present.
"""
from pathlib import Path

ROOT = Path(__file__).resolve().parent
SRC_DIR = ROOT / "LiquidVisionClassifier"
PROJ_BUNDLE = ROOT / "LiquidVisionClassifier.xcodeproj"

SOURCE_FILES = [
    "Info.plist",
    "LiquidVisionClassifierApp.swift",
    "Theme.swift",
    "LiquidAPIClient.swift",
    "DatasetManager.swift",
    "LeapClassifier.swift",
    "InferenceMetrics.swift",
    "MLXClassifier.swift",
    "ImageBenchmarkModeView.swift",
    "SettingsView.swift",
    "QuickScanView.swift",
    "TestcaseRunnerView.swift",
    "MainView.swift",
]

WORKSPACE_XML = """<?xml version="1.0" encoding="UTF-8"?>
<Workspace version="1.0">
   <FileRef location="self:"></FileRef>
</Workspace>
"""


def make_project() -> None:
    print("Initializing LiquidVisionClassifier iOS Xcode Project Generation...")

    SRC_DIR.mkdir(exist_ok=True)
    PROJ_BUNDLE.mkdir(exist_ok=True)

    for filename in SOURCE_FILES:
        path = SRC_DIR / filename
        if not path.exists():
            raise FileNotFoundError(f"Required source file missing: {path}")
        print(f"  Present: {path.relative_to(ROOT)}")

    project_file = PROJ_BUNDLE / "project.pbxproj"
    if not project_file.exists():
        raise FileNotFoundError(f"Required project file missing: {project_file}")
    print(f"  Present: {project_file.relative_to(ROOT)}")

    workspace_dir = PROJ_BUNDLE / "project.xcworkspace"
    workspace_dir.mkdir(exist_ok=True)
    workspace_file = workspace_dir / "contents.xcworkspacedata"
    if not workspace_file.exists():
        workspace_file.write_text(WORKSPACE_XML, encoding="utf-8")
        print(f"  Generated: {workspace_file.relative_to(ROOT)}")

    print("\n[SUCCESS] LiquidVisionClassifier source/project files are present.\n")


if __name__ == "__main__":
    make_project()

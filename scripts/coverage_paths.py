"""Exact SwiftPM source paths for file-level coverage gates."""
from pathlib import Path

APP_FILES = {
    'ScrollEngine.swift': 'Sources/SmoothWheelAppCore/Engine/ScrollEngine.swift',
    'SavedScrollPreset.swift': 'Sources/SmoothWheelAppCore/Presets/SavedScrollPreset.swift',
    'SavedPresetStore.swift': 'Sources/SmoothWheelAppCore/Presets/SavedPresetStore.swift',
}


def file_coverage(files, name):
    expected = APP_FILES[name]
    matches = [path for path in files if Path(path).name == name]
    if matches != [expected]:
        raise ValueError(f'Expected coverage for exactly {expected}, found {matches}')
    return files[expected]

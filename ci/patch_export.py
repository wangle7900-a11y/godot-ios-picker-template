"""Attach the iOS import controller to the stock Godot 4.7.1 Xcode project."""
import plistlib
from pathlib import Path
root = Path(__file__).resolve().parents[1]
export = root / 'export'
app = export / 'GameShell'
template = app / 'dummy.cpp'
source = template.read_text(encoding='utf-8')
hook = (root / 'ci' / 'FileImport.mm').read_text(encoding='utf-8')
# Keep Godot's own generated linker hooks in the same translation unit.
(app / 'dummy.mm').write_text(source + '\n' + hook, encoding='utf-8')
pbx = export / 'GameShell.xcodeproj' / 'project.pbxproj'
project = pbx.read_text(encoding='utf-8')
needle = 'lastKnownFileType = sourcecode.cpp.cpp; path = dummy.cpp;'
if project.count(needle) != 1:
    raise SystemExit('Unexpected Godot export. Check Objective-C++ source reference.')
project = project.replace(needle, 'lastKnownFileType = sourcecode.cpp.objcpp; path = dummy.mm;')
project = project.replace('dummy.cpp', 'dummy.mm')
pbx.write_text(project, encoding='utf-8')
info = app / 'GameShell-Info.plist'
plist = plistlib.loads(info.read_bytes())
plist.update({
    'UIFileSharingEnabled': False,
    'LSSupportsOpeningDocumentsInPlace': True,
    'UIRequiresFullScreen': True,
    'PackImportVersion': 1,
})
for key in ('NSPhotoLibraryUsageDescription', 'NSCameraUsageDescription', 'NSMicrophoneUsageDescription'):
    if not plist.get(key):
        plist.pop(key, None)
for key in ('UISupportedInterfaceOrientations','UISupportedInterfaceOrientations~ipad'):
    plist[key] = ['UIInterfaceOrientationLandscapeLeft', 'UIInterfaceOrientationLandscapeRight']
info.write_bytes(plistlib.dumps(plist, sort_keys=False))

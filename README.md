# Godot iOS document picker template

This repository builds a generic unsigned arm64 iOS shell with the Godot 4.7.1 editor, an iOS export template and a native document picker. It contains no game content. Use the manual GitHub Actions workflow to export the Xcode project, compile it and retrieve the unsigned IPA and checksum. The included sample displays a placeholder screen.

For a local project, replace the placeholder Godot pack before signing and set the bundle metadata. The document picker reads PackFilename (a simple .pck basename), PackSize (integer bytes) and PackSHA256 (lowercase hex) from Info.plist. Write pick to .pack-import.request in Documents to request the native picker. Read .pack-import.state for status, and write start to stop polling. A selected file is copied in chunks and validated before replacing a previous import. Provide any app-specific usage descriptions in your own project.

Use a valid development team and signing profile for device installation. Do not commit private signing keys, app content or provisioning profiles.

# Contributing to FTP Beam

Thanks for your interest in contributing to **FTP Beam**!

## Development Requirements
- macOS 14.0 (Sonoma) or newer (Apple Silicon `arm64`)
- Xcode 26+ (for `icon.icon` / Icon Composer and `FTPBeam.xcodeproj`)

## Local Setup & Tests
```bash
git clone https://github.com/onbdru/ftpBeam.git
cd ftpBeam
swift test
xcodebuild -project FTPBeam.xcodeproj -scheme FTPBeam -configuration Debug -destination 'platform=macOS,arch=arm64' build
```

## Guidelines
- Keep UI native to macOS using system colors/materials (`Color.primary`, `Color.secondary`, `Color.accentColor`, `.ultraThinMaterial`) and SF Symbols.
- Add new user-facing strings to `FTPBeam/Resources/Localizable.xcstrings` for both `en` and `ru`.
- Never commit credentials, passwords, or private keys.
- Run `swift test` before opening a Pull Request.


// Re-exports VLCKit so `import VLCKitSPM` keeps working (same module name as vlckit-spm).
#if os(macOS)
@_exported import VLCKit
#endif

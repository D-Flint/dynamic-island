// Test stub replacing Quickshell.Quickshell singleton env() lookup with "/tmp" for isolated persistence paths.
pragma Singleton
import QtQuick
QtObject { function env(name) { return "/tmp" } }

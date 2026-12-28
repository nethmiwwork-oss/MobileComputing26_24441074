#!/bin/sh
# Adds the Android project files and downloads the packages.
# Existing files are not changed.
set -e
cd "$(dirname "$0")"
flutter create . --project-name smart_attendance --org com.example --platforms android
flutter pub get
echo "Done. Continue with step 3 in README.md."

@echo off
rem Adds the Android project files and downloads the packages.
rem Existing files are not changed.
cd /d "%~dp0"
call flutter create . --project-name smart_attendance --org com.example --platforms android || exit /b 1
call flutter pub get || exit /b 1
echo Done. Continue with step 3 in README.md.

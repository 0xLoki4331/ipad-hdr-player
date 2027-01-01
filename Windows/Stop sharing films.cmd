@echo off
rem Undoes everything "Share films" did, except that the Wi-Fi stays a private network. No film is touched.
powershell -NoProfile -Command "Start-Process powershell -Verb RunAs -ArgumentList '-NoProfile -ExecutionPolicy Bypass -File \"%~dp0share-films.ps1\" -Undo'"

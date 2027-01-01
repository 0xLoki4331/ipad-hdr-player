@echo off
rem Double-click to let the iPad play films from a folder on this PC. Windows asks for permission first.
powershell -NoProfile -Command "Start-Process powershell -Verb RunAs -ArgumentList '-NoProfile -ExecutionPolicy Bypass -File \"%~dp0share-films.ps1\"'"

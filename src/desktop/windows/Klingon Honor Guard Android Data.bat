@echo off
rem The data folder for the Klingon Honor Guard Android app, made from your own install with this release:
rem Android\KlingonHonorGuard here. Copy it to the device as /sdcard/KlingonHonorGuard (a USB cable and the device's file
rem transfer, or --push: adb with USB debugging on). Options: --game-dir=DIR, --out=DIR, --push.
cd /d "%~dp0"
"Kit\python\python.exe" -I "Kit\games\khg\tools\android_data.py" %*
pause

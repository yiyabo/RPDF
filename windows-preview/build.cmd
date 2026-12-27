@echo off
setlocal
cd /d "%~dp0"
for /f "usebackq tokens=*" %%v in (`"%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath`) do set "vs=%%v"
if not defined vs exit /b 2
call "%vs%\Common7\Tools\VsDevCmd.bat" -arch=x64 -host_arch=x64 || exit /b 1
if not exist build\assets mkdir build\assets
rc /nologo /fo build\icon.res icon.rc || exit /b 1
cl /nologo /std:c++20 /O2 /MT /EHsc /utf-8 /W4 /permissive- /bigobj /Fobuild\main.obj /Febuild\RPDF.Native.exe main.cpp build\icon.res user32.lib gdi32.lib gdiplus.lib shell32.lib shlwapi.lib crypt32.lib comctl32.lib comdlg32.lib ole32.lib windowsapp.lib /link /SUBSYSTEM:WINDOWS || exit /b 1
for %%i in (Hills Space Sea) do (
  copy /y "..\Resources\%%i.pdf" "build\assets\" >nul || exit /b 1
  copy /y "..\desktop\samples\%%i.jpg" "build\assets\" >nul || exit /b 1
)
copy /y "..\desktop\samples\index.json" "build\assets\" >nul || exit /b 1
copy /y "..\desktop\native\icons\icon.png" "build\assets\" >nul || exit /b 1
copy /y ..\LICENSE build\ >nul || exit /b 1
exit /b 0

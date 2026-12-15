Unicode true
Name "RPDF"
OutFile "..\out\RPDF-2.6.0-preview.1-Windows-x64-Setup.exe"
RequestExecutionLevel user
InstallDir "$LOCALAPPDATA\Programs\RPDF"
Icon "..\native\icons\icon.ico"
UninstallIcon "..\native\icons\icon.ico"
SetCompressor /SOLID lzma
!include "MUI2.nsh"
!include "x64.nsh"
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!define MUI_FINISHPAGE_RUN "$INSTDIR\RPDF.exe"
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"
!insertmacro MUI_LANGUAGE "SimpChinese"
Section "RPDF" SEC01
    SetOutPath "$INSTDIR"
    File /oname=RPDF.exe "..\native\target\release\rpdf.exe"
    File /oname=NOTICES.txt "..\dist\notices.txt"
    File "..\..\LICENSE"
    WriteUninstaller "$INSTDIR\Uninstall.exe"
    CreateShortcut "$SMPROGRAMS\RPDF.lnk" "$INSTDIR\RPDF.exe"
    WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\RPDF" "DisplayName" "RPDF"
    WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\RPDF" "DisplayVersion" "2.6.0-preview.1"
    WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\RPDF" "UninstallString" '"$INSTDIR\Uninstall.exe"'
    WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\RPDF" "DisplayIcon" "$INSTDIR\RPDF.exe"
SectionEnd
Section "Uninstall"
    Delete "$SMPROGRAMS\RPDF.lnk"
    Delete "$INSTDIR\RPDF.exe"
    Delete "$INSTDIR\NOTICES.txt"
    Delete "$INSTDIR\LICENSE"
    Delete "$INSTDIR\Uninstall.exe"
    RMDir "$INSTDIR"
    DeleteRegKey HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\RPDF"
SectionEnd

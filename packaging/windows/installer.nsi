; =============================================================================
; Installer Byone Arena Admin (Flutter Windows)
; Dibangun dari Linux setelah artifact Windows hasil GitHub Actions tersedia.
;
;   makensis -DAPP_DIR=... -DREDIST=... -DICON=... -DOUTFILE=... installer.nsi
; =============================================================================

Unicode true
SetCompressor /SOLID lzma

!ifndef VERSION
  !define VERSION "1.1.0"
!endif
!ifndef APP_DIR
  !error "APP_DIR belum di-set"
!endif
!ifndef OUTFILE
  !define OUTFILE "byone-arena-admin-setup.exe"
!endif
!ifndef ICON
  !define ICON "app.ico"
!endif
!ifndef REDIST
  !define REDIST ""
!endif

!define APPNAME   "Byone Arena Admin"
!define APPDESC   "Aplikasi admin Byone Arena"
!define COMPANY   "Byone Arena"
!define APPEXE    "kiosk_front.exe"
!define REGKEY    "Software\Microsoft\Windows\CurrentVersion\Uninstall\ByoneArenaAdmin"

Name "${APPNAME} ${VERSION}"
OutFile "${OUTFILE}"
InstallDir "$PROGRAMFILES64\${APPNAME}"
RequestExecutionLevel admin
BrandingText "${APPNAME} ${VERSION}"

Icon "${ICON}"
UninstallIcon "${ICON}"

VIProductVersion "${VERSION}.0"
VIAddVersionKey /LANG=1033 "ProductName"      "${APPNAME}"
VIAddVersionKey /LANG=1033 "CompanyName"      "${COMPANY}"
VIAddVersionKey /LANG=1033 "FileDescription"  "${APPDESC}"
VIAddVersionKey /LANG=1033 "FileVersion"      "${VERSION}"
VIAddVersionKey /LANG=1033 "ProductVersion"   "${VERSION}"
VIAddVersionKey /LANG=1033 "LegalCopyright"   "Copyright (c) 2026 ${COMPANY}"
VIAddVersionKey /LANG=1033 "OriginalFilename" "byone-arena-admin-setup-${VERSION}.exe"

!include "MUI2.nsh"
!include "LogicLib.nsh"
!define MUI_ABORTWARNING

!define MUI_WELCOMEPAGE_TITLE "Instalasi ${APPNAME}"
!define MUI_WELCOMEPAGE_TEXT "Installer ini memasang aplikasi admin Byone Arena.$\r$\n$\r$\n\
Aplikasi terhubung ke backend Byone Arena di PC server. Jika admin berada di \
PC yang sama dengan server, tidak perlu konfigurasi tambahan."

!define MUI_FINISHPAGE_TITLE "Instalasi selesai"
!define MUI_FINISHPAGE_TEXT "Byone Arena Admin sudah terpasang.$\r$\n$\r$\n\
Buka dari Start Menu atau shortcut Desktop.$\r$\n$\r$\n\
Jika backend berada di PC lain, isi alamat server di halaman login:$\r$\n\
http://IP-PC-SERVER:8080/api/v1"
!define MUI_FINISHPAGE_SHOWREADME ""
!define MUI_FINISHPAGE_SHOWREADME_NOTCHECKED

!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_COMPONENTS
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH

!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES

!insertmacro MUI_LANGUAGE "Indonesian"

Section "Aplikasi Admin (wajib)" SecCore
  SectionIn RO
  SetShellVarContext all
  SetOutPath "$INSTDIR"

  File /r "${APP_DIR}\*"

  ; Visual C++ Runtime diperlukan oleh Flutter Windows.
  !if "${REDIST}" != ""
    File /oname=VC_redist.x64.exe "${REDIST}"
    IfFileExists "$WINDIR\System32\vcruntime140.dll" vc_done
      DetailPrint "Memasang Visual C++ Runtime..."
      nsExec::ExecToLog '"$INSTDIR\VC_redist.x64.exe" /install /quiet /norestart'
      Pop $0
      IfFileExists "$WINDIR\System32\vcruntime140.dll" vc_done
        MessageBox MB_ICONEXCLAMATION|MB_OK \
          "Visual C++ Runtime belum terpasang.$\r$\n$\r$\n\
           Jalankan VC_redist.x64.exe dari folder instalasi, lalu buka aplikasi."
    vc_done:
  !endif

  WriteRegStr HKLM "${REGKEY}" "DisplayName" "${APPNAME}"
  WriteRegStr HKLM "${REGKEY}" "DisplayVersion" "${VERSION}"
  WriteRegStr HKLM "${REGKEY}" "Publisher" "${COMPANY}"
  WriteRegStr HKLM "${REGKEY}" "DisplayIcon" "$INSTDIR\${APPEXE}"
  WriteRegStr HKLM "${REGKEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKLM "${REGKEY}" "UninstallString" "$INSTDIR\uninstall.exe"
  WriteRegDWORD HKLM "${REGKEY}" "NoModify" 1
  WriteRegDWORD HKLM "${REGKEY}" "NoRepair" 1
  WriteUninstaller "$INSTDIR\uninstall.exe"

  CreateDirectory "$SMPROGRAMS\${APPNAME}"
  CreateShortCut "$SMPROGRAMS\${APPNAME}\Byone Arena Admin.lnk" "$INSTDIR\${APPEXE}" "" "$INSTDIR\${APPEXE}" 0
  CreateShortCut "$SMPROGRAMS\${APPNAME}\Uninstall.lnk" "$INSTDIR\uninstall.exe"
SectionEnd

Section "Shortcut di Desktop" SecDesktop
  SetShellVarContext all
  CreateShortCut "$DESKTOP\Byone Arena Admin.lnk" "$INSTDIR\${APPEXE}" "" "$INSTDIR\${APPEXE}" 0
SectionEnd

Section "Jalankan otomatis saat Windows menyala" SecStartup
  SetShellVarContext all
  CreateShortCut "$SMSTARTUP\Byone Arena Admin.lnk" "$INSTDIR\${APPEXE}" "" "$INSTDIR\${APPEXE}" 0
SectionEnd

!insertmacro MUI_FUNCTION_DESCRIPTION_BEGIN
  !insertmacro MUI_DESCRIPTION_TEXT ${SecCore} "Memasang aplikasi admin dan Visual C++ Runtime bila diperlukan."
  !insertmacro MUI_DESCRIPTION_TEXT ${SecDesktop} "Membuat shortcut di Desktop."
  !insertmacro MUI_DESCRIPTION_TEXT ${SecStartup} "Membuka aplikasi admin otomatis setelah login Windows."
!insertmacro MUI_FUNCTION_DESCRIPTION_END

Section "Uninstall"
  SetShellVarContext all

  nsExec::ExecToLog 'taskkill /F /IM ${APPEXE}'
  Delete "$SMPROGRAMS\${APPNAME}\Byone Arena Admin.lnk"
  Delete "$SMPROGRAMS\${APPNAME}\Uninstall.lnk"
  RMDir "$SMPROGRAMS\${APPNAME}"
  Delete "$DESKTOP\Byone Arena Admin.lnk"
  Delete "$SMSTARTUP\Byone Arena Admin.lnk"

  DeleteRegKey HKLM "${REGKEY}"

  Delete "$INSTDIR\VC_redist.x64.exe"
  Delete "$INSTDIR\*.exe"
  Delete "$INSTDIR\*.dll"
  RMDir /r "$INSTDIR\data"
  Delete "$INSTDIR\uninstall.exe"
  RMDir "$INSTDIR"
SectionEnd
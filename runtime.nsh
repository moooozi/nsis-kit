; Small shared checks and presentation helpers. Installation stays in NSIS.
!macro HandoffForeground
  ${If} $UIActivate == 1
    nsiskit_ui::HandoffForeground /NOUNLOAD "$UIWindow"
    StrCpy $UIActivate 0
  ${EndIf}
!macroend

!macro Progress PERCENT TEXT
  ; Keep the existing hook signature. The NSIS engine supplies the percentage.
  DetailPrint "${TEXT}"
!macroend

!macro CheckResult
  ${If} $Failure != ""
    Call Fail
  ${EndIf}
!macroend

Function Fail
  !insertmacro HandoffForeground
  DetailPrint "$Failure"
  ${If} $UIWindow != 0
    nsiskit_ui::Report /NOUNLOAD "$UIWindow" "1000" "Error: $Failure"
  ${Else}
    MessageBox MB_OK|MB_ICONSTOP "$Failure" /SD IDOK
  ${EndIf}
  SetErrorLevel 2
  Quit
FunctionEnd

Function CheckPluginInterface
  nsiskit_ui::InterfaceVersion /NOUNLOAD
  Pop $0
  ${If} $0 != 2
    StrCpy $Failure "The installer scripts and native plugin have incompatible interfaces. Rebuild them together."
    Call Fail
  ${EndIf}
FunctionEnd

Function ConfigureUI
  InitPluginsDir
  !ifdef APP_LOGO
    File /oname=$PLUGINSDIR\brand.svg "${APP_LOGO}"
    StrCpy $0 "$PLUGINSDIR\brand.svg"
  !else
    StrCpy $0 ""
  !endif
  nsiskit_ui::Configure /NOUNLOAD "${APP_NAME}" "${APP_DESCRIPTION}" "${APP_EXE}" "${APP_SUCCESS}" "$0"
  Pop $Failure
  !insertmacro CheckResult
  ; Use NSIS's section size directly, in KiB.
  SectionGetSize 0 $1
  nsiskit_ui::RequiredSpace /NOUNLOAD "$1"
  Pop $Failure
  !insertmacro CheckResult
FunctionEnd

Function Launch
  ; The worker needs the executable name for restart, without loading the logo.
  nsiskit_ui::Configure /NOUNLOAD "${APP_NAME}" "" "${APP_EXE}" "${APP_SUCCESS}" ""
  Pop $Failure
  !insertmacro CheckResult
  nsiskit_ui::Launch /NOUNLOAD "$INSTDIR"
  Pop $Failure
  !insertmacro CheckResult
FunctionEnd

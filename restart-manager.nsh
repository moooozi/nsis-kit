!macro DefineCloseRunningApplication PREFIX
Function ${PREFIX}CloseRunningApplication
  IfFileExists "$INSTDIR\${APP_EXE}" 0 done
  ; Register only the executable at the validated installation location.
  System::Call 'rstrtmgr::RmStartSession(*i .r0, i 0, w .r1) i.r4'
  ${If} $4 != 0
    Goto failed
  ${EndIf}
  System::Call '*(w "$INSTDIR\${APP_EXE}") p.r1'
  System::Call 'rstrtmgr::RmRegisterResources(i r0, i 1, p r1, i 0, p 0, i 0, p 0) i.r4'
  System::Free $1
  ${If} $4 == 0
    ; With a zero-length list, ERROR_MORE_DATA indicates that files are in use.
    System::Call 'rstrtmgr::RmGetList(i r0, *i 0, *i 0, p 0, *i 0) i.r4'
  ${EndIf}
  ${If} $4 == 234
    !if "${PREFIX}" == ""
      ${If} $UIWindow != 0
        MessageBox MB_OKCANCEL|MB_ICONINFORMATION|MB_SETFOREGROUND "${APP_NAME} files are in use. Windows will try to close the apps using them before Setup continues." IDCANCEL canceled
      ${EndIf}
    !else
      IfSilent request_close
      MessageBox MB_OKCANCEL|MB_ICONINFORMATION "${APP_NAME} files are in use. Windows will try to close the apps using them before removal continues." IDCANCEL canceled
request_close:
    !endif
    ; A zero option mask requests a normal shutdown without forcing termination.
    DetailPrint "Closing applications using ${APP_NAME} files..."
    System::Call 'rstrtmgr::RmShutdown(i r0, i 0, p 0) i.r4'
  ${EndIf}
  System::Call 'rstrtmgr::RmEndSession(i r0)'
  ${If} $4 != 0
    Goto failed
  ${EndIf}
  ; Check that neither write nor delete access is still blocked.
  System::Call 'kernel32::CreateFileW(w "$INSTDIR\${APP_EXE}", i 0x40010000, i 7, p 0, i 3, i 0x80, p 0) p.r1'
  ${If} $1 == -1
    Goto failed
  ${EndIf}
  System::Call 'kernel32::CloseHandle(p r1)'
done:
  Return
canceled:
  System::Call 'rstrtmgr::RmEndSession(i r0)'
  SetErrorLevel 1
  Quit
failed:
  StrCpy $Failure "Windows could not release ${APP_NAME} files. Close any apps using them, then try again."
  Call ${PREFIX}Fail
FunctionEnd
!macroend

!insertmacro DefineCloseRunningApplication ""
!insertmacro DefineCloseRunningApplication "un."

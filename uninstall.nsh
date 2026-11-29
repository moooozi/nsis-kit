; Each generated uninstaller owns its version's ordinary NSIS removal steps.
Function un.Fail
  MessageBox MB_OK|MB_ICONSTOP "$Failure" /SD IDOK
  SetErrorLevel 2
  Quit
FunctionEnd

Function un.ReadElevation
  StrCpy $0 0
  System::Call 'advapi32::OpenProcessToken(p -1, i 8, *p .r1) i.r2'
  ${If} $2 != 0
    ; TokenElevation is a single DWORD.
    System::Call 'advapi32::GetTokenInformation(p r1, i 20, *i .r0, i 4, *i .r3) i.r2'
    System::Call 'kernel32::CloseHandle(p r1)'
  ${EndIf}
  ${If} $2 == 0
    StrCpy $Failure "Unable to verify administrator permission."
    Call un.Fail
  ${EndIf}
FunctionEnd

Function un.ValidateDirectory
  ; Require a canonical path to a non-root directory on a local fixed drive.
  StrCpy $0 $INSTDIR 3
  StrCpy $1 $0 2 1
  ${If} $1 != ":\"
  ${OrIf} $INSTDIR == $0
    Goto invalid_directory
  ${EndIf}
  System::Call 'kernel32::GetDriveTypeW(w r0) i.r1'
  ${If} $1 != 3
    Goto invalid_directory
  ${EndIf}
  System::Call 'kernel32::GetFullPathNameW(w "$INSTDIR", i ${NSIS_MAX_STRLEN}, w .r1, p 0) i.r2'
  ${If} $2 == 0
  ${OrIf} $2 >= ${NSIS_MAX_STRLEN}
  ${OrIf} $1 != $INSTDIR
    Goto invalid_directory
  ${EndIf}
  !ifdef APP_USER_DIRECTORY
    ${If} $UserMode != "-user"
      ${un.GetParent} "${APP_DIRECTORY}" $1
      ${un.GetParent} "$INSTDIR" $2
      ${If} $1 != $2
        Goto invalid_directory
      ${EndIf}
    ${EndIf}
  !endif
  ; Walk back to the drive root. Any reparse point could redirect deletion.
  StrCpy $1 $INSTDIR
  ${Do}
    StrLen $2 $1
    ${If} $2 <= 3
      ${ExitDo}
    ${EndIf}
    System::Call 'kernel32::GetFileAttributesW(w r1) i.r2'
    IntOp $3 $2 & 0x410
    ${If} $3 != 16
      Goto invalid_directory
    ${EndIf}
    ${un.GetParent} "$1" $1
  ${Loop}
  Return
invalid_directory:
  StrCpy $Failure "The registered installation folder is invalid or cannot be verified."
  Call un.Fail
FunctionEnd

Function un.RelaunchElevated
  StrCpy $0 "_?=$INSTDIR"
  IfSilent 0 +2
    StrCpy $0 "/S $0"
  ; Keep the relocated NSIS image alive and propagate the worker's exit code.
  ; SHELLEXECUTEINFOW contains 15 four-byte fields in the x86 NSIS stub.
  System::Call '*(i 60, i 0x140, p 0, w "runas", w "$EXEPATH", w r0, p 0, i 1, p 0, p 0, p 0, p 0, i 0, p 0, p 0) p.r1'
  System::Call 'shell32::ShellExecuteExW(p r1) i.r2'
  System::Call '*$1(i, i, p, p, p, p, p, i, p, p, p, p, i, p, p.r3)'
  System::Free $1
  ${If} $2 == 0
  ${OrIf} $3 == 0
    StrCpy $Failure "Unable to start the uninstaller with administrator permission."
    Call un.Fail
  ${EndIf}
  System::Call 'kernel32::WaitForSingleObject(p r3, i -1) i.r2'
  System::Call 'kernel32::GetExitCodeProcess(p r3, *i .r0) i.r2'
  System::Call 'kernel32::CloseHandle(p r3)'
  ${If} $2 == 0
    StrCpy $Failure "Unable to read the uninstaller result."
    Call un.Fail
  ${EndIf}
  SetErrorLevel $0
  Quit
FunctionEnd

Function un.Initialize
  SetRegView 64
  !ifdef APP_USER_DIRECTORY
    SetShellVarContext all
    ReadRegStr $0 HKLM "${APP_KEY}" "InstallLocation"
    ${If} $0 != $INSTDIR
      SetShellVarContext current
      StrCpy $UserMode "-user"
    ${EndIf}
  !else
    SetShellVarContext all
  !endif
  ReadRegStr $0 ${SCOPE_REGISTRY} "${APP_KEY}" "InstallLocation"
  ReadRegStr $1 ${SCOPE_REGISTRY} "${APP_KEY}" "${APP_MARKER}"
  ${If} $0 != $INSTDIR
  ${OrIf} $1 != "${APP_MARKER_VALUE}"
    StrCpy $Failure "This uninstaller does not match the registered ${APP_NAME} installation."
    Call un.Fail
  ${EndIf}
  Call un.ValidateDirectory
  Call un.ReadElevation
  !ifdef APP_USER_DIRECTORY
    ${If} $UserMode == "-user"
      ${If} $0 == 1
        StrCpy $Failure "Start the uninstaller normally to remove a current-user installation."
        Call un.Fail
      ${EndIf}
      Return
    ${EndIf}
  !endif
  ${If} $0 != 1
    Call un.RelaunchElevated
  ${EndIf}
FunctionEnd

Function un.LockOperation
  ; An installer can delegate removal to its private copy while it holds the lock.
  IfSilent 0 acquire
  ${un.GetFileName} "$EXEPATH" $0
  ${If} $0 == "previous-uninstall.exe"
    ${un.GetParameters} $0
    ${un.GetOptionsS} "$0" "/KIT-PARENT-LOCK" $1
    ${IfNot} ${Errors}
      !insertmacro OperationLockName un.WordReplace
      System::Call 'kernel32::OpenMutexW(i 0x100000, i 0, w r0) p.r1'
      ${If} $1 != 0
        System::Call 'kernel32::CloseHandle(p r1)'
        Return
      ${EndIf}
    ${EndIf}
  ${EndIf}
acquire:
  !insertmacro AcquireOperationLock un.WordReplace un.Fail
FunctionEnd

!macro DefineNativeRemoval PREFIX
Function ${PREFIX}RemoveNativeInstallation
  SetOutPath "$TEMP"
  !insertmacro BeforeUninstall "${PREFIX}"
  ClearErrors
  !insertmacro DeleteFiles
  !insertmacro OwnedFiles DeleteOwnedFile
  Delete "$SMPROGRAMS\${APP_NAME}.lnk"
  ${If} ${Errors}
    StrCpy $Failure "Some ${APP_NAME} files could not be removed."
    Call ${PREFIX}Fail
  ${EndIf}
  ; Retain the uninstaller if payload deletion failed, so removal can be retried.
  ; An explicitly in-place _?= caller removes the mapped image after it exits.
  ${If} $EXEPATH != "$INSTDIR\uninstall.exe"
    Delete "$INSTDIR\uninstall.exe"
    ${If} ${Errors}
      StrCpy $Failure "The ${APP_NAME} uninstaller could not be removed."
      Call ${PREFIX}Fail
    ${EndIf}
  ${EndIf}
  ClearErrors
  DeleteRegKey ${SCOPE_REGISTRY} "${APP_KEY}"
  ${If} ${Errors}
    StrCpy $Failure "${APP_NAME} registration could not be removed. Retry with administrator permission."
    Call ${PREFIX}Fail
  ${EndIf}
  ; Non-recursive removal preserves files that do not belong to this installer.
  !insertmacro RemoveDirectories
  RMDir "$INSTDIR"
FunctionEnd
!macroend
!insertmacro DefineNativeRemoval "un."

Section "Uninstall"
  Call un.LockOperation
  ; The registration may have changed while confirmation or UAC was open.
  ReadRegStr $0 ${SCOPE_REGISTRY} "${APP_KEY}" "InstallLocation"
  ReadRegStr $1 ${SCOPE_REGISTRY} "${APP_KEY}" "${APP_MARKER}"
  ${If} $0 != $INSTDIR
  ${OrIf} $1 != "${APP_MARKER_VALUE}"
    StrCpy $Failure "This uninstaller does not match the registered ${APP_NAME} installation."
    Call un.Fail
  ${EndIf}
  Call un.ValidateDirectory
  Call un.CloseRunningApplication
  Call un.RemoveNativeInstallation
  SetAutoClose true
  SetErrorLevel 0
SectionEnd

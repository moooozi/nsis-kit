; Registration discovery and unelevated/elevated routing. No payload extraction.
Function ReadInstallation
  StrCpy $ExistingKey ""
  StrCpy $ExistingKind ""
  StrCpy $OldUninstaller ""
  StrCpy $ExistingVersion ""
  ClearErrors
  ReadRegStr $0 ${SCOPE_REGISTRY} "${APP_KEY}" "InstallLocation"
  ${IfNot} ${Errors}
    StrCpy $ExistingKey "${APP_KEY}"
    StrCpy $INSTDIR $0
    StrCpy $ExistingKind "legacy"
    ReadRegStr $1 ${SCOPE_REGISTRY} "${APP_KEY}" "${APP_MARKER}"
    ${If} $1 == "${APP_MARKER_VALUE}"
      StrCpy $ExistingKind "native"
    ${EndIf}
  ${EndIf}
  !insertmacro DiscoverPrevious
  ${If} $ExistingKey != ""
    ReadRegStr $OldUninstaller ${SCOPE_REGISTRY} "$ExistingKey" "UninstallString"
    ReadRegStr $ExistingVersion ${SCOPE_REGISTRY} "$ExistingKey" "DisplayVersion"
  ${EndIf}
FunctionEnd

Function InitializeSetup
  SetRegView 64
  StrCpy $RegistryRoot "HKLM:64"
  Call CheckPluginInterface
  SetShellVarContext all
  ${IfNot} ${RunningX64}
  ${OrIfNot} ${AtLeastWin10}
    StrCpy $Failure "${APP_NAME} requires 64-bit Windows 10 or later."
    Call Fail
  ${EndIf}
  Call ReadOptions
  ${If} $Worker == 1
  ${OrIf} $Automatic == 1
    SetSilent silent
  ${EndIf}
  IfSilent +2
    Call ConfigureUI
  !ifdef APP_EDITABLE_DIRECTORY
    StrCpy $RequestedDirectory $INSTDIR
  !endif
  !ifdef APP_USER_DIRECTORY
    Call SelectInstallScope
  !endif
  ${If} $Action == ""
    StrCpy $Action "install"
  ${EndIf}
  ${If} $Worker == 1
    !ifdef APP_USER_DIRECTORY
      ${If} $InstallScope == "/CURRENTUSER"
        StrCpy $0 1
      ${Else}
    !endif
    nsiskit_ui::IsElevated /NOUNLOAD
    Pop $0
    !ifdef APP_USER_DIRECTORY
      ${EndIf}
    !endif
    ${If} $0 != 1
      StrCpy $Failure "The installation worker requires Windows administrator permission."
      Call Fail
    ${EndIf}
    !insertmacro AcquireOperationLock WordReplace Fail
  ${EndIf}
  Call ReadInstallation
  !ifdef APP_USER_DIRECTORY
    !ifdef APP_EDITABLE_DIRECTORY
      ${If} $ExistingKey == ""
      ${AndIf} $Worker == 1
        StrCpy $INSTDIR $RequestedDirectory
      ${EndIf}
    !endif
    ${If} $Worker == 1
      Call ValidateScopedDirectory
    ${EndIf}
    StrCpy $WorkerArguments "$InstallScope $WorkerArguments"
  !endif
  ${If} $ExistingKey != ""
    ${If} $ExistingKind == "native"
      IfFileExists "$INSTDIR\uninstall.exe" +3
        StrCpy $Failure "The previous uninstaller is missing. Restore it before reinstalling or removing this installation."
        Call Fail
    ${Else}
      IfFileExists "$INSTDIR\${APP_EXE}" +3
        StrCpy $Failure "The registered ${APP_NAME} executable is missing. Repair the previous installation first."
        Call Fail
      ${If} $OldUninstaller == ""
        StrCpy $Failure "The registered previous uninstaller is missing."
        Call Fail
      ${EndIf}
    ${EndIf}
    ${VersionCompare} "$ExistingVersion" "${VERSION}" $0
    ${If} $0 == 1
    ${AndIf} $Automatic == 1
      StrCpy $Failure "A newer ${APP_NAME} version ($ExistingVersion) is installed. Automatic updates cannot downgrade. Run Setup interactively and choose Downgrade."
      Call Fail
    ${EndIf}
    ${If} $Automatic != 1
    ${AndIf} $Worker != 1
      IfSilent 0 +3
        StrCpy $Failure "${APP_NAME} is already installed. Run Setup interactively to choose an action."
        Call Fail

      ${If} $0 == 2
        StrCpy $1 "upgrade"
      ${ElseIf} $0 == 1
        StrCpy $1 "downgrade"
      ${Else}
        StrCpy $1 "reinstall"
      ${EndIf}
      nsiskit_ui::ConfigureMaintenance /NOUNLOAD "$1" "$ExistingVersion" "${VERSION}"
      Pop $Failure
      !insertmacro CheckResult
      !ifdef APP_USER_DIRECTORY
        nsiskit_ui::Run /NOUNLOAD "maintenance$UserMode" "$INSTDIR" "$RestartApp" "$WorkerArguments"
      !else
        nsiskit_ui::Run /NOUNLOAD "maintenance" "$INSTDIR" "$RestartApp" "$WorkerArguments"
      !endif
      Pop $0
      SetErrorLevel $0
      Quit
    ${EndIf}
  ${ElseIf} $Automatic == 1
    StrCpy $Failure "Update requires an existing registered installation."
    Call Fail
  ${Else}
    ${If} $Action != "install"
      StrCpy $Failure "Reinstall and uninstall require an existing registered installation."
      Call Fail
    ${EndIf}
    ${If} $Worker != 1
      IfSilent selection_done
      !ifdef APP_USER_DIRECTORY
        !ifdef APP_EDITABLE_DIRECTORY
          nsiskit_ui::Run /NOUNLOAD "install-editable$UserMode" "$INSTDIR" "$RestartApp" "$WorkerArguments"
        !else
          nsiskit_ui::Run /NOUNLOAD "install$UserMode" "$INSTDIR" "$RestartApp" "$WorkerArguments"
        !endif
      !else
        nsiskit_ui::Run /NOUNLOAD "install" "$INSTDIR" "$RestartApp" "$WorkerArguments"
      !endif
      Pop $0
      SetErrorLevel $0
      Quit
    ${EndIf}
  ${EndIf}
selection_done:
  ${If} $Worker != 1
    StrCpy $0 "$WorkerArguments"
    ${If} $Automatic == 1
      StrCpy $0 "$0 /AUTOMATIC"
    ${EndIf}
    ${If} $RestartApp == 1
      StrCpy $0 "$0 /RESTARTAPP"
    ${EndIf}
    !ifdef APP_USER_DIRECTORY
      ${If} $InstallScope == "/CURRENTUSER"
        ClearErrors
        ExecWait '"$EXEPATH" /S /WORKER /ACTION=$Action $0 /D=$INSTDIR' $0
        ${If} ${Errors}
          StrCpy $Failure "Unable to start the current-user installation."
          Call Fail
        ${EndIf}
        SetErrorLevel $0
        Quit
      ${EndIf}
    !endif
    nsiskit_ui::Execute /NOUNLOAD "$EXEPATH" "/S /WORKER /ACTION=$Action $0 /D=$INSTDIR"
    Pop $Failure
    Pop $0
    !insertmacro CheckResult
    SetErrorLevel $0
    Quit
  ${EndIf}
FunctionEnd

; Auto-detect both scopes before opening the frontend. The worker always
; re-discovers and validates the installation in the explicit selected scope.
Function SelectInstallScope
  ${If} $InstallScope == ""
    ${If} $Worker == 1
      StrCpy $Failure "The installer worker requires an explicit installation scope."
      Call Fail
    ${EndIf}

    SetShellVarContext current
    StrCpy $RegistryRoot "HKCU:64"
    ; NSIS resolves shell-folder variables using the active shell context.
    StrCpy $CurrentUserDirectory "${APP_USER_DIRECTORY}"
    StrCpy $INSTDIR $CurrentUserDirectory
    Call ReadInstallation
    StrCpy $CurrentUserInstallation $ExistingKey
    StrCpy $CurrentUserDirectory $INSTDIR
    SetShellVarContext all
    StrCpy $RegistryRoot "HKLM:64"
    StrCpy $INSTDIR "${APP_DIRECTORY}"
    Call ReadInstallation

    StrCpy $InstallScope "/CURRENTUSER"
    ${If} $CurrentUserInstallation == ""
    ${AndIf} $ExistingKey != ""
      StrCpy $InstallScope "/ALLUSERS"
    ${EndIf}

    ${If} $Automatic != 1
      IfSilent scope_selected
      ${If} $CurrentUserInstallation == ""
      ${AndIf} $ExistingKey == ""
        !ifdef APP_EDITABLE_DIRECTORY
          native_nsis_ui::RunScoped /NOUNLOAD "install-editable" "$CurrentUserDirectory" "${APP_DIRECTORY}" "$RestartApp" "$WorkerArguments"
        !else
          native_nsis_ui::RunScoped /NOUNLOAD "install" "$CurrentUserDirectory" "${APP_DIRECTORY}" "$RestartApp" "$WorkerArguments"
        !endif
        Pop $0
        SetErrorLevel $0
        Quit
      ${ElseIf} $CurrentUserInstallation != ""
      ${AndIf} $ExistingKey != ""
        native_nsis_ui::RunScoped /NOUNLOAD "select" "$CurrentUserDirectory" "$INSTDIR" "$RestartApp" "$WorkerArguments"
        Pop $InstallScope
        ${If} $InstallScope == "error"
          StrCpy $Failure "Unable to open Setup."
          Call Fail
        ${ElseIf} $InstallScope == ""
          SetErrorLevel 1
          Quit
        ${EndIf}
      ${EndIf}
    ${EndIf}
  ${EndIf}

scope_selected:
  ${If} $InstallScope == "/CURRENTUSER"
    SetShellVarContext current
    StrCpy $RegistryRoot "HKCU:64"
    StrCpy $UserMode "-user"
    StrCpy $DefaultDirectory "${APP_USER_DIRECTORY}"
  ${Else}
    StrCpy $DefaultDirectory "${APP_DIRECTORY}"
  ${EndIf}
  ; Scope defines the destination. Never use a caller-supplied directory.
  StrCpy $INSTDIR $DefaultDirectory
FunctionEnd

Function ValidateScopedDirectory
  StrCpy $0 ""
  ${If} $InstallScope == "/ALLUSERS"
    ${GetParent} "${APP_DIRECTORY}" $0
  ${Else}
    native_nsis_ui::IsElevated /NOUNLOAD
    Pop $1
    ${If} $1 == 1
      StrCpy $Failure "Start Setup normally to install for the current user."
      Call Fail
    ${EndIf}
  ${EndIf}
  native_nsis_ui::ValidateDirectory /NOUNLOAD "$INSTDIR" "$0" "$ExistingKey"
  Pop $Failure
  !insertmacro CheckResult
  ${If} $ExistingKey == ""
    ${If} ${FileExists} "$INSTDIR\${APP_EXE}"
    ${OrIf} ${FileExists} "$INSTDIR\uninstall.exe"
      StrCpy $Failure "Choose a folder without an existing application executable or uninstaller."
      Call Fail
    ${EndIf}
  ${EndIf}
FunctionEnd
